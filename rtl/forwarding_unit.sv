// forwarding_unit.sv
// Chooses where each EX-stage operand comes from. A result that has been
// computed but not yet written to the register file is taken straight from
// the EX/MEM or MEM/WB pipeline register instead.
//
// Priority: EX/MEM (the newest value) first, then MEM/WB.
// Three operands: rs1, rs2, and rs3 = rd for the accumulate instructions
// (x0 when the instruction doesn't read rd, so nothing is forwarded).
// Select encoding:  FWD_NONE = value read in ID,
//                   FWD_MEM  = from EX/MEM,  FWD_WB = from MEM/WB.

module forwarding_unit #(
  parameter bit ENABLE = 1'b1        // 0 = no forwarding (hazard unit stalls instead)
) (
  input  logic [4:0] rs1_e,
  input  logic [4:0] rs2_e,
  input  logic [4:0] rs3_e,
  input  logic [4:0] rd_m,
  input  logic       reg_we_m,
  input  logic [4:0] rd_w,
  input  logic       reg_we_w,
  output logic [1:0] fwd_a,
  output logic [1:0] fwd_b,
  output logic [1:0] fwd_c
);

  `include "rv32i_defs.svh"

  // Every input is an argument on purpose: a continuous assignment only
  // re-evaluates when its arguments change, so a function that read module
  // signals directly would miss updates in simulation.
  function automatic logic [1:0] pick(input logic [4:0] rs,
                                      input logic [4:0] rdm, input logic wem,
                                      input logic [4:0] rdw, input logic wew);
    if (!ENABLE || rs == 5'd0) pick = FWD_NONE;
    else if (wem && rdm == rs) pick = FWD_MEM;    // newest value wins
    else if (wew && rdw == rs) pick = FWD_WB;
    else                       pick = FWD_NONE;
  endfunction

  assign fwd_a = pick(rs1_e, rd_m, reg_we_m, rd_w, reg_we_w);
  assign fwd_b = pick(rs2_e, rd_m, reg_we_m, rd_w, reg_we_w);
  assign fwd_c = pick(rs3_e, rd_m, reg_we_m, rd_w, reg_we_w);

endmodule
