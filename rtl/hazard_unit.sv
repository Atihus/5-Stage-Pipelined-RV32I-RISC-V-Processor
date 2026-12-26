// hazard_unit.sv
// Decides when the front of the pipeline must stall and when it must be
// flushed.
//
// Stall (hold PC and IF/ID, put a bubble into EX):
//   * load-use: the instruction in EX is a load whose result the instruction
//     in ID needs. The data only exists after MEM, so one bubble is needed
//     even with forwarding.
//   * with FORWARDING = 0: any instruction in EX or MEM that will write a
//     register the instruction in ID reads. (WB needs no stall because ID
//     reads the value being written in the same cycle.)
//
// Flush (turn IF/ID and ID/EX into bubbles):
//   * the branch/jump in EX went somewhere other than where the predictor
//     sent the fetch.

module hazard_unit #(
  parameter bit FORWARDING = 1'b1
) (
  // instruction in ID
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [31:0] instr_d,     // only opcode, rs and rd fields are needed
  /* verilator lint_on UNUSEDSIGNAL */
  input  logic        valid_d,
  // instruction in EX
  input  logic [4:0]  rd_e,
  input  logic        reg_we_e,
  input  logic        mem_re_e,
  // instruction in MEM
  input  logic [4:0]  rd_m,
  input  logic        reg_we_m,
  // branch resolution
  input  logic        mispredict_e,

  output logic        stall_fd,      // hold PC and IF/ID
  output logic        bubble_e,      // insert a bubble into ID/EX
  output logic        flush_fd,      // squash IF/ID
  output logic        load_use,      // for performance counters
  output logic        raw_stall      // for performance counters
);

  `include "rv32i_defs.svh"

  logic [6:0] opcode;
  logic [4:0] rs1, rs2, rs3;
  logic       uses_rs1, uses_rs2, uses_rs3;

  assign opcode = instr_d[6:0];
  assign rs1    = instr_d[19:15];
  assign rs2    = instr_d[24:20];
  assign rs3    = instr_d[11:7];      // rd, read by DOT4 / TMAC (accumulate)

  // Only count a register as read if the instruction really reads it,
  // otherwise random bits in the rs fields cause needless stalls.
  always_comb begin
    uses_rs3 = 1'b0;
    case (opcode)
      OP_JALR, OP_LOAD, OP_IMM:    begin uses_rs1 = 1'b1; uses_rs2 = 1'b0; end
      OP_BRANCH, OP_STORE, OP_REG: begin uses_rs1 = 1'b1; uses_rs2 = 1'b1; end
      OP_CUSTOM0:                  begin uses_rs1 = 1'b1; uses_rs2 = 1'b1; uses_rs3 = 1'b1; end
      default:                     begin uses_rs1 = 1'b0; uses_rs2 = 1'b0; end
    endcase
  end

  // Does the instruction in ID read register rd, which is about to be written?
  logic dep_e, dep_m;
  assign dep_e = reg_we_e && rd_e != 5'd0 &&
                 ((uses_rs1 && rs1 == rd_e) || (uses_rs2 && rs2 == rd_e) ||
                  (uses_rs3 && rs3 == rd_e));
  assign dep_m = reg_we_m && rd_m != 5'd0 &&
                 ((uses_rs1 && rs1 == rd_m) || (uses_rs2 && rs2 == rd_m) ||
                  (uses_rs3 && rs3 == rd_m));

  assign load_use  = valid_d && mem_re_e && dep_e;
  assign raw_stall = !FORWARDING && valid_d && (dep_e || dep_m);

  // A misprediction squashes the instruction in ID anyway, so it overrides stalls.
  assign flush_fd = mispredict_e;
  assign stall_fd = !mispredict_e && (load_use || raw_stall);
  assign bubble_e = mispredict_e || load_use || raw_stall;

endmodule
