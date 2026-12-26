// rv32i_defs.svh
// Shared constants for the RV32I core: opcodes, ALU operations and
// control-signal encodings. Each module includes this file INSIDE its body:
//     `include "rv32i_defs.svh"
// (an include file is used instead of a SystemVerilog package because older
// Yosys releases cannot parse package imports). No include guard on purpose:
// every module needs its own copy of the constants.

/* verilator lint_off UNUSEDPARAM */
  // ---------------------------------------------------------------
  // Major opcodes (instr[6:0])
  // ---------------------------------------------------------------
  localparam logic [6:0] OP_LUI    = 7'b0110111;
  localparam logic [6:0] OP_AUIPC  = 7'b0010111;
  localparam logic [6:0] OP_JAL    = 7'b1101111;
  localparam logic [6:0] OP_JALR   = 7'b1100111;
  localparam logic [6:0] OP_BRANCH = 7'b1100011;
  localparam logic [6:0] OP_LOAD   = 7'b0000011;
  localparam logic [6:0] OP_STORE  = 7'b0100011;
  localparam logic [6:0] OP_IMM    = 7'b0010011;
  localparam logic [6:0] OP_REG    = 7'b0110011;
  localparam logic [6:0] OP_FENCE  = 7'b0001111;
  localparam logic [6:0] OP_SYSTEM = 7'b1110011;
  localparam logic [6:0] OP_CUSTOM0 = 7'b0001011; // DOT4 / TMAC (custom_ext.sv)

  // ---------------------------------------------------------------
  // ALU operations
  // ---------------------------------------------------------------
  localparam logic [3:0] ALU_ADD  = 4'd0;
  localparam logic [3:0] ALU_SUB  = 4'd1;
  localparam logic [3:0] ALU_SLL  = 4'd2;
  localparam logic [3:0] ALU_SLT  = 4'd3;
  localparam logic [3:0] ALU_SLTU = 4'd4;
  localparam logic [3:0] ALU_XOR  = 4'd5;
  localparam logic [3:0] ALU_SRL  = 4'd6;
  localparam logic [3:0] ALU_SRA  = 4'd7;
  localparam logic [3:0] ALU_OR   = 4'd8;
  localparam logic [3:0] ALU_AND  = 4'd9;

  // ---------------------------------------------------------------
  // Immediate formats
  // ---------------------------------------------------------------
  localparam logic [2:0] IMM_I = 3'd0;
  localparam logic [2:0] IMM_S = 3'd1;
  localparam logic [2:0] IMM_B = 3'd2;
  localparam logic [2:0] IMM_U = 3'd3;
  localparam logic [2:0] IMM_J = 3'd4;

  // ---------------------------------------------------------------
  // ALU operand A select
  // ---------------------------------------------------------------
  localparam logic [1:0] A_RS1  = 2'd0;
  localparam logic [1:0] A_PC   = 2'd1;
  localparam logic [1:0] A_ZERO = 2'd2;

  // ALU operand B select
  localparam logic B_RS2 = 1'b0;
  localparam logic B_IMM = 1'b1;

  // ---------------------------------------------------------------
  // Register write-back select
  // ---------------------------------------------------------------
  localparam logic [1:0] WB_ALU = 2'd0;
  localparam logic [1:0] WB_MEM = 2'd1;
  localparam logic [1:0] WB_PC4 = 2'd2;

  // ---------------------------------------------------------------
  // Forwarding selects (pipeline only)
  // ---------------------------------------------------------------
  localparam logic [1:0] FWD_NONE = 2'd0;
  localparam logic [1:0] FWD_MEM  = 2'd1;
  localparam logic [1:0] FWD_WB   = 2'd2;

  localparam logic [31:0] NOP = 32'h0000_0013;   // addi x0, x0, 0

  // ---------------------------------------------------------------
  // funct3 for branches
  // ---------------------------------------------------------------
  localparam logic [2:0] F3_BEQ  = 3'b000;
  localparam logic [2:0] F3_BNE  = 3'b001;
  localparam logic [2:0] F3_BLT  = 3'b100;
  localparam logic [2:0] F3_BGE  = 3'b101;
  localparam logic [2:0] F3_BLTU = 3'b110;
  localparam logic [2:0] F3_BGEU = 3'b111;

  // funct3 for loads / stores (size + sign)
  localparam logic [2:0] F3_B  = 3'b000;
  localparam logic [2:0] F3_H  = 3'b001;
  localparam logic [2:0] F3_W  = 3'b010;
  localparam logic [2:0] F3_BU = 3'b100;
  localparam logic [2:0] F3_HU = 3'b101;
/* verilator lint_on UNUSEDPARAM */
