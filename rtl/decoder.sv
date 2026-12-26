// decoder.sv
// Main control decoder: turns a 32-bit instruction into the control
// signals that steer the datapath. Purely combinational.

module decoder #(
  parameter bit DOT4_EN = 1'b1,     // custom instructions; disabled = illegal
  parameter bit TMAC_EN = 1'b1
) (
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [31:0] instr,      // register fields are decoded elsewhere
  /* verilator lint_on UNUSEDSIGNAL */

  output logic [3:0]  alu_op,
  output logic [1:0]  a_sel,      // A_RS1 / A_PC / A_ZERO
  output logic        b_sel,      // B_RS2 / B_IMM
  output logic [2:0]  imm_type,
  output logic        reg_we,
  output logic [1:0]  wb_sel,     // WB_ALU / WB_MEM / WB_PC4
  output logic        mem_re,
  output logic        mem_we,
  output logic        is_branch,
  output logic        is_jal,
  output logic        is_jalr,
  output logic        is_custom,  // DOT4 / TMAC: result from custom_ext
  output logic        reads_rd,   // rd is also a source (accumulate)
  output logic        illegal
);

  `include "rv32i_defs.svh"

  logic [6:0] opcode;
  logic [2:0] funct3;
  logic [6:0] funct7;

  assign opcode = instr[6:0];
  assign funct3 = instr[14:12];
  assign funct7 = instr[31:25];

  // ALU op for register-register and register-immediate arithmetic.
  // For OP-IMM, funct7 only matters for shifts (SRAI vs SRLI); ADDI has
  // no SUB form, so bit 30 is ignored there.
  function automatic logic [3:0] arith_op(input logic [2:0] f3,
                                          input logic       f7b5,
                                          input logic       is_reg);
    case (f3)
      3'b000:  arith_op = (is_reg && f7b5) ? ALU_SUB : ALU_ADD;
      3'b001:  arith_op = ALU_SLL;
      3'b010:  arith_op = ALU_SLT;
      3'b011:  arith_op = ALU_SLTU;
      3'b100:  arith_op = ALU_XOR;
      3'b101:  arith_op = f7b5 ? ALU_SRA : ALU_SRL;
      3'b110:  arith_op = ALU_OR;
      default: arith_op = ALU_AND;
    endcase
  endfunction

  always_comb begin
    // Safe defaults: behaves like a NOP
    alu_op    = ALU_ADD;
    a_sel     = A_RS1;
    b_sel     = B_IMM;
    imm_type  = IMM_I;
    reg_we    = 1'b0;
    wb_sel    = WB_ALU;
    mem_re    = 1'b0;
    mem_we    = 1'b0;
    is_branch = 1'b0;
    is_jal    = 1'b0;
    is_jalr   = 1'b0;
    is_custom = 1'b0;
    reads_rd  = 1'b0;
    illegal   = 1'b0;

    case (opcode)
      OP_LUI: begin                 // rd = imm
        a_sel    = A_ZERO;
        imm_type = IMM_U;
        reg_we   = 1'b1;
      end

      OP_AUIPC: begin               // rd = pc + imm
        a_sel    = A_PC;
        imm_type = IMM_U;
        reg_we   = 1'b1;
      end

      OP_JAL: begin                 // rd = pc + 4; pc = pc + imm
        imm_type = IMM_J;
        reg_we   = 1'b1;
        wb_sel   = WB_PC4;
        is_jal   = 1'b1;
      end

      OP_JALR: begin                // rd = pc + 4; pc = (rs1 + imm) & ~1
        imm_type = IMM_I;
        reg_we   = 1'b1;
        wb_sel   = WB_PC4;
        is_jalr  = 1'b1;
        illegal  = (funct3 != 3'b000);
      end

      OP_BRANCH: begin              // compare rs1, rs2; pc = pc + imm if taken
        imm_type  = IMM_B;
        b_sel     = B_RS2;
        is_branch = 1'b1;
        illegal   = (funct3 == 3'b010) || (funct3 == 3'b011);
      end

      OP_LOAD: begin                // rd = mem[rs1 + imm]
        imm_type = IMM_I;
        reg_we   = 1'b1;
        wb_sel   = WB_MEM;
        mem_re   = 1'b1;
        illegal  = (funct3 == 3'b011) || (funct3 == 3'b110) || (funct3 == 3'b111);
      end

      OP_STORE: begin               // mem[rs1 + imm] = rs2
        imm_type = IMM_S;
        mem_we   = 1'b1;
        illegal  = (funct3 > 3'b010);
      end

      OP_IMM: begin                 // rd = rs1 op imm
        imm_type = IMM_I;
        reg_we   = 1'b1;
        alu_op   = arith_op(funct3, funct7[5], 1'b0);
      end

      OP_REG: begin                 // rd = rs1 op rs2
        b_sel   = B_RS2;
        reg_we  = 1'b1;
        alu_op  = arith_op(funct3, funct7[5], 1'b1);
        illegal = (funct7 != 7'b0000000) &&
                  !(funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101));
      end

      OP_FENCE: begin
        // Single-hart core with in-order memory: FENCE acts as a NOP.
      end

      OP_SYSTEM: begin
        // ECALL / EBREAK / CSRs are not implemented in Phase 1: NOP.
      end

      OP_CUSTOM0: begin             // rd = rd + f(rs1, rs2)
        b_sel     = B_RS2;
        if ((DOT4_EN && funct3 == 3'b000 && funct7 == 7'b0000000) ||
            (TMAC_EN && funct3 == 3'b001 && funct7[6:2] == 5'b00000)) begin
          reg_we    = 1'b1;
          is_custom = 1'b1;
          reads_rd  = 1'b1;
        end else begin
          illegal   = 1'b1;
        end
      end

      default: illegal = 1'b1;
    endcase
  end

endmodule
