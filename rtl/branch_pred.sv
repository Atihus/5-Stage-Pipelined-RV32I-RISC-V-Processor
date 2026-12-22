// branch_pred.sv
// Dynamic branch predictor used in the fetch stage.
//
//   BHT: table of 2-bit saturating counters, indexed by PC.
//        00 strongly not taken, 01 weakly not taken,
//        10 weakly taken,       11 strongly taken.
//   BTB: small direct-mapped table of {valid, tag, target}. The BHT only says
//        *whether* to branch; the BTB supplies *where to*, which IF needs
//        before the instruction has even been decoded.
//
// Fetch predicts taken only on a BTB hit with a counter of 10 or 11.
// Branches and JALs are trained when they resolve in EX. JALR is not
// predicted, because its target changes (e.g. function returns).
//
// ENABLE = 0 gives static "predict not taken" (always fetch PC + 4).

module branch_pred #(
  parameter bit ENABLE      = 1'b1,
  parameter int BHT_ENTRIES = 64,
  parameter int BTB_ENTRIES = 16
) (
  input  logic        clk,
  input  logic        rst_n,

  // prediction (IF stage)
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [31:0] pc_f,                // bits [1:0] are always 0
  /* verilator lint_on UNUSEDSIGNAL */
  output logic        pred_taken,
  output logic [31:0] pred_target,

  // training (EX stage)
  input  logic        upd_en,              // a branch or JAL resolved this cycle
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [31:0] upd_pc,
  /* verilator lint_on UNUSEDSIGNAL */
  input  logic        upd_taken,
  input  logic [31:0] upd_target
);

  localparam int BHT_IW  = $clog2(BHT_ENTRIES);
  localparam int BTB_IW  = $clog2(BTB_ENTRIES);
  localparam int TAG_W   = 30 - BTB_IW;      // PC[31:2] minus the index bits

  logic [1:0]        bht     [0:BHT_ENTRIES-1];
  logic              btb_v   [0:BTB_ENTRIES-1];
  logic [TAG_W-1:0]  btb_tag [0:BTB_ENTRIES-1];
  logic [31:0]       btb_tgt [0:BTB_ENTRIES-1];

  // ---------------- lookup ----------------
  logic [BHT_IW-1:0] bht_i;
  logic [BTB_IW-1:0] btb_i;
  logic              btb_hit;

  assign bht_i   = pc_f[BHT_IW+1:2];
  assign btb_i   = pc_f[BTB_IW+1:2];
  assign btb_hit = btb_v[btb_i] && btb_tag[btb_i] == pc_f[31:BTB_IW+2];

  assign pred_taken  = ENABLE && btb_hit && bht[bht_i][1];
  assign pred_target = btb_tgt[btb_i];

  // ---------------- training ----------------
  logic [BHT_IW-1:0] u_bht_i;
  logic [BTB_IW-1:0] u_btb_i;

  assign u_bht_i = upd_pc[BHT_IW+1:2];
  assign u_btb_i = upd_pc[BTB_IW+1:2];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < BHT_ENTRIES; i++) bht[i]   <= 2'b01;   // weakly not taken
      for (int i = 0; i < BTB_ENTRIES; i++) btb_v[i] <= 1'b0;
    end else if (ENABLE && upd_en) begin
      // saturating counter
      if (upd_taken && bht[u_bht_i] != 2'b11)       bht[u_bht_i] <= bht[u_bht_i] + 2'd1;
      else if (!upd_taken && bht[u_bht_i] != 2'b00) bht[u_bht_i] <= bht[u_bht_i] - 2'd1;
      if (upd_taken) btb_v[u_btb_i] <= 1'b1;
    end
  end

  // BTB tag and target storage needs no reset: btb_v guards it.
  always_ff @(posedge clk) begin
    if (ENABLE && upd_en && upd_taken) begin   // remember where taken branches go
      btb_tag[u_btb_i] <= upd_pc[31:BTB_IW+2];
      btb_tgt[u_btb_i] <= upd_target;
    end
  end

endmodule
