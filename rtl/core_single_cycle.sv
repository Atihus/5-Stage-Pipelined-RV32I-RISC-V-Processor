// core_single_cycle.sv
// Phase 1: single-cycle RV32I core. Every instruction finishes in one
// clock, so CPI = 1 and the clock period is set by the longest path
// (fetch -> decode -> register read -> ALU -> data memory -> write-back).
// Memories are external and must read combinationally.
// Phase 4 adds the DOT4 / TMAC custom instructions (custom_ext.sv).

module core_single_cycle
#(
  parameter logic [31:0] RESET_PC = 32'h0000_0000,
  parameter bit          DOT4_EN  = 1'b1,
  parameter bit          TMAC_EN  = 1'b1
) (
  input  logic        clk,
  input  logic        rst_n,

  // instruction memory
  output logic [31:0] imem_addr,
  input  logic [31:0] imem_rdata,

  // data memory
  output logic [31:0] dmem_addr,
  output logic        dmem_re,
  output logic        dmem_we,
  output logic [3:0]  dmem_wstrb,
  output logic [31:0] dmem_wdata,
  input  logic [31:0] dmem_rdata,

  // debug / status
  output logic        illegal_instr,
  output logic [31:0] instret          // instructions retired
);

  `include "rv32i_defs.svh"

  // ---------------- fetch ----------------
  logic [31:0] pc, pc_next, pc_plus4;
  logic [31:0] instr;

  assign imem_addr = pc;
  assign instr     = imem_rdata;
  assign pc_plus4  = pc + 32'd4;

  // ---------------- decode ----------------
  logic [3:0] alu_op;
  logic [1:0] a_sel, wb_sel;
  logic       b_sel, reg_we, mem_re, mem_we;
  logic       is_branch, is_jal, is_jalr;
  logic       is_custom;
  /* verilator lint_off UNUSEDSIGNAL */
  logic       reads_rd;      // no hazards in a single-cycle core: rd is just read
  /* verilator lint_on UNUSEDSIGNAL */
  logic [2:0] imm_type;

  decoder #(.DOT4_EN(DOT4_EN), .TMAC_EN(TMAC_EN)) u_dec (
    .instr     (instr),
    .alu_op    (alu_op),
    .a_sel     (a_sel),
    .b_sel     (b_sel),
    .imm_type  (imm_type),
    .reg_we    (reg_we),
    .wb_sel    (wb_sel),
    .mem_re    (mem_re),
    .mem_we    (mem_we),
    .is_branch (is_branch),
    .is_jal    (is_jal),
    .is_jalr   (is_jalr),
    .is_custom (is_custom),
    .reads_rd  (reads_rd),
    .illegal   (illegal_instr)
  );

  logic [31:0] imm;
  imm_gen u_imm (
    .instr    (instr),
    .imm_type (imm_type),
    .imm      (imm)
  );

  // ---------------- register file ----------------
  logic [31:0] rs1_data, rs2_data, rs3_data, rd_data;

  regfile u_rf (
    .clk      (clk),
    .rst_n    (rst_n),
    .rs1_addr (instr[19:15]),
    .rs2_addr (instr[24:20]),
    .rs3_addr (instr[11:7]),     // rd, read by the accumulate instructions
    .rs1_data (rs1_data),
    .rs2_data (rs2_data),
    .rs3_data (rs3_data),
    .we       (reg_we),
    .rd_addr  (instr[11:7]),
    .rd_data  (rd_data)
  );

  // ---------------- execute ----------------
  logic [31:0] alu_a, alu_b, alu_y;

  always_comb begin
    case (a_sel)
      A_PC:    alu_a = pc;
      A_ZERO:  alu_a = 32'b0;
      default: alu_a = rs1_data;
    endcase
  end
  assign alu_b = (b_sel == B_IMM) ? imm : rs2_data;

  alu u_alu (
    .a  (alu_a),
    .b  (alu_b),
    .op (alu_op),
    .y  (alu_y)
  );

  // custom instructions: rd = rd + f(rs1, rs2)
  logic [31:0] cust_y;
  custom_ext #(.DOT4_EN(DOT4_EN), .TMAC_EN(TMAC_EN)) u_cust (
    .funct3 (instr[14:12]),
    .wsel   (instr[26:25]),       // funct7[1:0]
    .a      (rs1_data),
    .b      (rs2_data),
    .acc    (rs3_data),
    .y      (cust_y)
  );

  logic branch_taken;
  branch_comp u_bc (
    .rs1    (rs1_data),
    .rs2    (rs2_data),
    .funct3 (instr[14:12]),
    .taken  (branch_taken)
  );

  // Next PC
  logic [31:0] pc_target;
  assign pc_target = pc + imm;     // branch and JAL targets

  always_comb begin
    if (is_jalr)                          pc_next = {alu_y[31:1], 1'b0};
    else if (is_jal)                      pc_next = pc_target;
    else if (is_branch && branch_taken)   pc_next = pc_target;
    else                                  pc_next = pc_plus4;
  end

  // ---------------- memory ----------------
  logic [31:0] load_data;

  assign dmem_addr = alu_y;
  assign dmem_re   = mem_re;
  assign dmem_we   = mem_we;

  lsu u_lsu (
    .funct3     (instr[14:12]),
    .addr_lo    (alu_y[1:0]),
    .store_data (rs2_data),
    .mem_we     (mem_we),
    .wdata      (dmem_wdata),
    .wstrb      (dmem_wstrb),
    .rdata_word (dmem_rdata),
    .load_data  (load_data)
  );

  // ---------------- write-back ----------------
  always_comb begin
    case (wb_sel)
      WB_MEM:  rd_data = load_data;
      WB_PC4:  rd_data = pc_plus4;
      default: rd_data = is_custom ? cust_y : alu_y;
    endcase
  end

  // ---------------- state ----------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pc      <= RESET_PC;
      instret <= 32'd0;
    end else begin
      pc      <= pc_next;
      instret <= instret + 32'd1;
    end
  end

endmodule
