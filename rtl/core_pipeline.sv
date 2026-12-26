// core_pipeline.sv
// Phase 2: 5-stage in-order RV32I pipeline   IF -> ID -> EX -> MEM -> WB
//
//   IF   fetch; the branch predictor chooses the next PC
//   ID   decode, register read (with a bypass from WB), immediate
//   EX   ALU, branch/jump resolution, forwarding muxes
//   MEM  data memory access, load alignment
//   WB   register write
//
// Hazards
//   * data:    forwarding EX/MEM -> EX and MEM/WB -> EX; 1-cycle stall on
//              load-use. With FORWARDING = 0 the hazard unit stalls instead.
//   * control: branches and jumps resolve in EX. If the actual next PC differs
//              from the predicted one, IF/ID and ID/EX are flushed
//              (2-cycle penalty) and fetch restarts at the right address.
//
// Parameters
//   FORWARDING  1 = full forwarding, 0 = stall on every RAW hazard
//   BPRED       1 = 2-bit BHT + BTB, 0 = static predict-not-taken
//   DOT4_EN     custom DOT4 instruction (custom_ext.sv); 0 = illegal
//   TMAC_EN     custom TMAC instruction; 0 = illegal
//
// Phase 4: DOT4 and TMAC accumulate into rd, so rd is a third source
// operand. It is read through a third register-file port in ID, bypassed
// from WB, forwarded into EX like rs1/rs2, and checked by the hazard unit.
//
// Memory: instruction reads are combinational. Data reads are combinational
// on a cache hit. dmem_stall (from the data cache, or tied to 0 with ideal
// memory) freezes every stage while a miss is serviced: no register moves,
// no predictor update, no register-file write.

module core_pipeline #(
  parameter logic [31:0] RESET_PC   = 32'h0000_0000,
  parameter bit          FORWARDING = 1'b1,
  parameter bit          BPRED      = 1'b1,
  parameter bit          DOT4_EN    = 1'b1,
  parameter bit          TMAC_EN    = 1'b1
) (
  input  logic        clk,
  input  logic        rst_n,

  output logic [31:0] imem_addr,
  input  logic [31:0] imem_rdata,

  output logic [31:0] dmem_addr,
  output logic        dmem_re,
  output logic        dmem_we,
  output logic [3:0]  dmem_wstrb,
  output logic [31:0] dmem_wdata,
  input  logic [31:0] dmem_rdata,
  input  logic        dmem_stall,      // freeze the whole pipeline

  output logic        illegal_instr,   // an illegal instruction reached WB
  output logic [31:0] instret          // instructions retired
);

  `include "rv32i_defs.svh"

  logic freeze;
  assign freeze = dmem_stall;

  // Hazard-control signals (driven further down)
  logic        stall_fd, bubble_e, flush_fd, load_use, raw_stall;
  logic        mispredict_e;
  logic [31:0] actual_npc_e;

  // =================================================================
  // IF
  // =================================================================
  logic [31:0] pc_f, pc_plus4_f, pred_npc_f;
  logic        pred_taken_f;
  logic [31:0] pred_target_f;

  // training signals from EX
  logic        bp_upd_en, bp_upd_taken;
  logic [31:0] bp_upd_pc, bp_upd_target;

  branch_pred #(.ENABLE(BPRED)) u_bp (
    .clk         (clk),
    .rst_n       (rst_n),
    .pc_f        (pc_f),
    .pred_taken  (pred_taken_f),
    .pred_target (pred_target_f),
    .upd_en      (bp_upd_en),
    .upd_pc      (bp_upd_pc),
    .upd_taken   (bp_upd_taken),
    .upd_target  (bp_upd_target)
  );

  assign imem_addr  = pc_f;
  assign pc_plus4_f = pc_f + 32'd4;
  assign pred_npc_f = pred_taken_f ? pred_target_f : pc_plus4_f;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)            pc_f <= RESET_PC;
    else if (freeze)       pc_f <= pc_f;
    else if (mispredict_e) pc_f <= actual_npc_e;     // redirect
    else if (!stall_fd)    pc_f <= pred_npc_f;
  end

  // ---------------- IF/ID ----------------
  logic        valid_d;
  logic [31:0] pc_d, instr_d, pred_npc_d;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_d    <= 1'b0;
      instr_d    <= NOP;
      pc_d       <= 32'b0;
      pred_npc_d <= 32'b0;
    end else if (freeze) begin
      // hold
    end else if (flush_fd) begin          // squash the wrong-path instruction
      valid_d    <= 1'b0;
      instr_d    <= NOP;
      pc_d       <= 32'b0;
      pred_npc_d <= 32'b0;
    end else if (!stall_fd) begin
      valid_d    <= 1'b1;
      instr_d    <= imem_rdata;
      pc_d       <= pc_f;
      pred_npc_d <= pred_npc_f;
    end
  end

  // =================================================================
  // ID
  // =================================================================
  logic [3:0] alu_op_d;
  logic [1:0] a_sel_d, wb_sel_d;
  logic       b_sel_d, reg_we_d, mem_re_d, mem_we_d;
  logic       is_branch_d, is_jal_d, is_jalr_d, illegal_d;
  logic       is_custom_d, reads_rd_d;
  logic [2:0] imm_type_d;
  logic [31:0] imm_d;

  decoder #(.DOT4_EN(DOT4_EN), .TMAC_EN(TMAC_EN)) u_dec (
    .instr     (instr_d),
    .alu_op    (alu_op_d),
    .a_sel     (a_sel_d),
    .b_sel     (b_sel_d),
    .imm_type  (imm_type_d),
    .reg_we    (reg_we_d),
    .wb_sel    (wb_sel_d),
    .mem_re    (mem_re_d),
    .mem_we    (mem_we_d),
    .is_branch (is_branch_d),
    .is_jal    (is_jal_d),
    .is_jalr   (is_jalr_d),
    .is_custom (is_custom_d),
    .reads_rd  (reads_rd_d),
    .illegal   (illegal_d)
  );

  imm_gen u_imm (
    .instr    (instr_d),
    .imm_type (imm_type_d),
    .imm      (imm_d)
  );

  logic [4:0]  rs1_d, rs2_d, rd_d;
  logic [31:0] rf_rs1, rf_rs2, rf_rs3, rs1_val_d, rs2_val_d, rs3_val_d;

  assign rs1_d = instr_d[19:15];
  assign rs2_d = instr_d[24:20];
  assign rd_d  = instr_d[11:7];

  // WB-stage signals (driven in WB)
  logic        valid_w, reg_we_w, illegal_w;
  logic [4:0]  rd_w;
  logic [31:0] rd_data_w;

  regfile u_rf (
    .clk      (clk),
    .rst_n    (rst_n),
    .rs1_addr (rs1_d),
    .rs2_addr (rs2_d),
    .rs3_addr (rd_d),          // accumulator for DOT4 / TMAC
    .rs1_data (rf_rs1),
    .rs2_data (rf_rs2),
    .rs3_data (rf_rs3),
    .we       (reg_we_w && !freeze),   // write once, when WB advances
    .rd_addr  (rd_w),
    .rd_data  (rd_data_w)
  );

  // Bypass: an instruction in WB writes the register file at the end of this
  // cycle, but ID needs the value now. (Textbook version: write in the first
  // half of the cycle, read in the second.)
  assign rs1_val_d = (reg_we_w && rd_w != 5'd0 && rd_w == rs1_d) ? rd_data_w : rf_rs1;
  assign rs2_val_d = (reg_we_w && rd_w != 5'd0 && rd_w == rs2_d) ? rd_data_w : rf_rs2;
  assign rs3_val_d = (reg_we_w && rd_w != 5'd0 && rd_w == rd_d)  ? rd_data_w : rf_rs3;

  // ---------------- ID/EX ----------------
  logic        valid_e;
  logic [31:0] pc_e, pred_npc_e, rs1_val_e, rs2_val_e, rs3_val_e, imm_e;
  logic [4:0]  rs1_e, rs2_e, rs3_e, rd_e;   // rs3_e: rd if it is read, else x0
  logic [1:0]  wsel_e;                      // TMAC weight byte (funct7[1:0])
  logic        is_custom_e;
  logic [2:0]  funct3_e;
  logic [3:0]  alu_op_e;
  logic [1:0]  a_sel_e, wb_sel_e;
  logic        b_sel_e, reg_we_e, mem_re_e, mem_we_e;
  logic        is_branch_e, is_jal_e, is_jalr_e, illegal_e;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_e   <= 1'b0;
      reg_we_e  <= 1'b0;  mem_re_e <= 1'b0;  mem_we_e  <= 1'b0;
      is_branch_e <= 1'b0; is_jal_e <= 1'b0; is_jalr_e <= 1'b0;
      illegal_e <= 1'b0; is_custom_e <= 1'b0;
      rd_e <= 5'b0; rs1_e <= 5'b0; rs2_e <= 5'b0; rs3_e <= 5'b0;
    end else if (freeze) begin
      // hold
    end else if (bubble_e) begin
      // bubble: same as a NOP, nothing is written anywhere
      valid_e   <= 1'b0;
      reg_we_e  <= 1'b0;  mem_re_e <= 1'b0;  mem_we_e  <= 1'b0;
      is_branch_e <= 1'b0; is_jal_e <= 1'b0; is_jalr_e <= 1'b0;
      illegal_e <= 1'b0; is_custom_e <= 1'b0;
      rd_e <= 5'b0; rs1_e <= 5'b0; rs2_e <= 5'b0; rs3_e <= 5'b0;
    end else begin
      valid_e     <= valid_d;
      reg_we_e    <= valid_d && reg_we_d;
      mem_re_e    <= valid_d && mem_re_d;
      mem_we_e    <= valid_d && mem_we_d;
      is_branch_e <= valid_d && is_branch_d;
      is_jal_e    <= valid_d && is_jal_d;
      is_jalr_e   <= valid_d && is_jalr_d;
      illegal_e   <= valid_d && illegal_d;
      is_custom_e <= valid_d && is_custom_d;
      rs3_e       <= reads_rd_d ? rd_d : 5'd0;
      rd_e        <= rd_d;
      rs1_e       <= rs1_d;
      rs2_e       <= rs2_d;
    end
  end

  // Datapath fields need no reset or bubble: the control bits above make
  // a bubble harmless whatever these hold.
  always_ff @(posedge clk) begin
    if (!freeze && !bubble_e) begin
      pc_e       <= pc_d;
      pred_npc_e <= pred_npc_d;
      rs1_val_e  <= rs1_val_d;
      rs2_val_e  <= rs2_val_d;
      rs3_val_e  <= rs3_val_d;
      wsel_e     <= instr_d[26:25];
      imm_e      <= imm_d;
      funct3_e   <= instr_d[14:12];
      alu_op_e   <= alu_op_d;
      a_sel_e    <= a_sel_d;
      b_sel_e    <= b_sel_d;
      wb_sel_e   <= wb_sel_d;
    end
  end

  // =================================================================
  // EX
  // =================================================================
  // MEM-stage signals (driven in MEM) needed for forwarding
  logic        valid_m, reg_we_m, mem_re_m, mem_we_m, illegal_m;
  logic [4:0]  rd_m;
  logic [31:0] alu_y_m, pc4_m, store_data_m;
  logic [1:0]  wb_sel_m;
  logic [2:0]  funct3_m;
  logic [31:0] ex_result_m;        // the value an EX/MEM instruction will write

  assign ex_result_m = (wb_sel_m == WB_PC4) ? pc4_m : alu_y_m;

  logic [1:0] fwd_a, fwd_b, fwd_c;
  forwarding_unit #(.ENABLE(FORWARDING)) u_fwd (
    .rs1_e    (rs1_e),
    .rs2_e    (rs2_e),
    .rs3_e    (rs3_e),
    .rd_m     (rd_m),
    .reg_we_m (reg_we_m),
    .rd_w     (rd_w),
    .reg_we_w (reg_we_w),
    .fwd_a    (fwd_a),
    .fwd_b    (fwd_b),
    .fwd_c    (fwd_c)
  );

  logic [31:0] rs1_fwd, rs2_fwd, rs3_fwd;
  always_comb begin
    case (fwd_a)
      FWD_MEM: rs1_fwd = ex_result_m;
      FWD_WB:  rs1_fwd = rd_data_w;
      default: rs1_fwd = rs1_val_e;
    endcase
    case (fwd_b)
      FWD_MEM: rs2_fwd = ex_result_m;
      FWD_WB:  rs2_fwd = rd_data_w;
      default: rs2_fwd = rs2_val_e;
    endcase
    case (fwd_c)
      FWD_MEM: rs3_fwd = ex_result_m;
      FWD_WB:  rs3_fwd = rd_data_w;
      default: rs3_fwd = rs3_val_e;
    endcase
  end

  logic [31:0] alu_a, alu_b, alu_y_e;
  always_comb begin
    case (a_sel_e)
      A_PC:    alu_a = pc_e;
      A_ZERO:  alu_a = 32'b0;
      default: alu_a = rs1_fwd;
    endcase
  end
  assign alu_b = (b_sel_e == B_IMM) ? imm_e : rs2_fwd;

  alu u_alu (
    .a  (alu_a),
    .b  (alu_b),
    .op (alu_op_e),
    .y  (alu_y_e)
  );

  // custom instructions: rd = rd + f(rs1, rs2), all three operands forwarded
  logic [31:0] cust_y_e, exe_y_e;
  custom_ext #(.DOT4_EN(DOT4_EN), .TMAC_EN(TMAC_EN)) u_cust (
    .funct3 (funct3_e),
    .wsel   (wsel_e),
    .a      (rs1_fwd),
    .b      (rs2_fwd),
    .acc    (rs3_fwd),
    .y      (cust_y_e)
  );
  // EX-stage result carried to MEM (and forwarded from there)
  assign exe_y_e = is_custom_e ? cust_y_e : alu_y_e;

  logic branch_taken_e;
  branch_comp u_bc (
    .rs1    (rs1_fwd),
    .rs2    (rs2_fwd),
    .funct3 (funct3_e),
    .taken  (branch_taken_e)
  );

  // Where this instruction really goes next
  logic [31:0] pc4_e, target_e;
  logic        taken_e;

  assign pc4_e    = pc_e + 32'd4;
  assign target_e = pc_e + imm_e;
  assign taken_e  = is_jal_e || (is_branch_e && branch_taken_e);

  always_comb begin
    if (is_jalr_e)    actual_npc_e = {alu_y_e[31:1], 1'b0};
    else if (taken_e) actual_npc_e = target_e;
    else              actual_npc_e = pc4_e;
  end

  // Any valid instruction whose real next PC differs from the one fetch
  // guessed. This covers wrong branch direction, a JAL/JALR not predicted,
  // and a BTB hit on the wrong target.
  assign mispredict_e = valid_e && (actual_npc_e != pred_npc_e);

  // Train the predictor with every branch and JAL that resolves
  assign bp_upd_en     = (is_branch_e || is_jal_e) && !freeze;
  assign bp_upd_pc     = pc_e;
  assign bp_upd_taken  = taken_e;
  assign bp_upd_target = target_e;

  hazard_unit #(.FORWARDING(FORWARDING)) u_hz (
    .instr_d      (instr_d),
    .valid_d      (valid_d),
    .rd_e         (rd_e),
    .reg_we_e     (reg_we_e),
    .mem_re_e     (mem_re_e),
    .rd_m         (rd_m),
    .reg_we_m     (reg_we_m),
    .mispredict_e (mispredict_e),
    .stall_fd     (stall_fd),
    .bubble_e     (bubble_e),
    .flush_fd     (flush_fd),
    .load_use     (load_use),
    .raw_stall    (raw_stall)
  );

  // ---------------- EX/MEM ----------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_m <= 1'b0; reg_we_m <= 1'b0; mem_re_m <= 1'b0; mem_we_m <= 1'b0;
      illegal_m <= 1'b0; rd_m <= 5'b0;
    end else if (!freeze) begin
      valid_m   <= valid_e;
      reg_we_m  <= reg_we_e;
      mem_re_m  <= mem_re_e;
      mem_we_m  <= mem_we_e;
      illegal_m <= illegal_e;
      rd_m      <= rd_e;
    end
  end

  always_ff @(posedge clk) begin
    if (!freeze) begin
      alu_y_m      <= exe_y_e;        // ALU or custom result
      pc4_m        <= pc4_e;
      store_data_m <= rs2_fwd;        // forwarded store data
      wb_sel_m     <= wb_sel_e;
      funct3_m     <= funct3_e;
    end
  end

  // =================================================================
  // MEM
  // =================================================================
  logic [31:0] load_data_m;

  assign dmem_addr = alu_y_m;
  assign dmem_re   = mem_re_m;
  assign dmem_we   = mem_we_m;

  lsu u_lsu (
    .funct3     (funct3_m),
    .addr_lo    (alu_y_m[1:0]),
    .store_data (store_data_m),
    .mem_we     (mem_we_m),
    .wdata      (dmem_wdata),
    .wstrb      (dmem_wstrb),
    .rdata_word (dmem_rdata),
    .load_data  (load_data_m)
  );

  logic [31:0] result_m;
  assign result_m = (wb_sel_m == WB_MEM) ? load_data_m : ex_result_m;

  // ---------------- MEM/WB ----------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_w <= 1'b0; reg_we_w <= 1'b0; illegal_w <= 1'b0; rd_w <= 5'b0;
    end else if (!freeze) begin
      valid_w   <= valid_m;
      reg_we_w  <= reg_we_m;
      illegal_w <= illegal_m;
      rd_w      <= rd_m;
    end
  end

  always_ff @(posedge clk) if (!freeze) rd_data_w <= result_m;

  // =================================================================
  // WB  (the register write happens inside u_rf)
  // =================================================================
  assign illegal_instr = valid_w && illegal_w;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)       instret <= 32'd0;
    else if (valid_w && !freeze) instret <= instret + 32'd1;
  end

  // ---------------- performance counters (read by the test bench) ----------------
  // Synthesis removes these, since nothing outside the core reads them.
  logic [31:0] cnt_load_use, cnt_raw_stall, cnt_mispredict, cnt_branches;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cnt_load_use <= 0; cnt_raw_stall <= 0; cnt_mispredict <= 0; cnt_branches <= 0;
    end else if (!freeze) begin
      if (load_use)                 cnt_load_use   <= cnt_load_use + 1;
      if (raw_stall)                cnt_raw_stall  <= cnt_raw_stall + 1;
      if (mispredict_e)             cnt_mispredict <= cnt_mispredict + 1;
      if (is_branch_e || is_jal_e || is_jalr_e) cnt_branches <= cnt_branches + 1;
    end
  end

endmodule
