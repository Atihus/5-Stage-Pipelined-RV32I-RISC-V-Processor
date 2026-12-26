// custom_ext.sv
// Phase 4: custom AI/DSP instructions in the RISC-V CUSTOM-0 opcode space
// (opcode 0001011). Both are R-type, accumulate into rd, and finish in one
// cycle in the EX stage. They read three registers: rs1, rs2 and rd.
//
//   DOT4  rd, rs1, rs2      funct3 = 000, funct7 = 0000000
//         rd = rd + sum_{i=0..3} int8(rs1.byte[i]) * int8(rs2.byte[i])
//         Four signed 8x8 multiplies and an adder tree.
//
//   TMAC  rd, rs1, rs2, k   funct3 = 001, funct7 = 00000kk (k = 0..3)
//         rs1 holds 4 signed 8-bit activations. rs2 holds 16 ternary
//         weights, 2 bits each; byte k of rs2 gives the 4 used here.
//         rd = rd + sum_{i=0..3} w[i] * int8(rs1.byte[i]),  w in {-1, 0, +1}
//         Weight code: 00 = 0, 01 = +1, 11 = -1 (10 is treated as 0).
//         No multipliers: each term is the activation, its negation, or zero.
//         Weights take 2 bits instead of 8, so one 32-bit load brings in 16
//         of them (as in BitNet-style 1.58-bit models).
//
// Assembler (GNU as, no toolchain changes needed):
//   .insn r 0x0B, 0, 0, rd, rs1, rs2     # DOT4
//   .insn r 0x0B, 1, k, rd, rs1, rs2     # TMAC with weight byte k

module custom_ext #(
  parameter bit DOT4_EN = 1'b1,
  parameter bit TMAC_EN = 1'b1
) (
  input  logic [2:0]  funct3,
  input  logic [1:0]  wsel,        // funct7[1:0]: TMAC weight byte
  input  logic [31:0] a,           // rs1
  input  logic [31:0] b,           // rs2
  input  logic [31:0] acc,         // rd (old value)
  output logic [31:0] y
);

  // ---------------- DOT4 ----------------
  // Each product fits in 16 bits (-128 * -128 = 16384); the sum of four in 18.
  // Sign extension is written out explicitly for portability across tools.
  logic signed [15:0] p0, p1, p2, p3;
  logic        [17:0] dot_sum;

  assign p0 = $signed(a[ 7: 0]) * $signed(b[ 7: 0]);
  assign p1 = $signed(a[15: 8]) * $signed(b[15: 8]);
  assign p2 = $signed(a[23:16]) * $signed(b[23:16]);
  assign p3 = $signed(a[31:24]) * $signed(b[31:24]);
  assign dot_sum = {{2{p0[15]}}, p0} + {{2{p1[15]}}, p1}
                 + {{2{p2[15]}}, p2} + {{2{p3[15]}}, p3};

  // ---------------- TMAC ----------------
  // Each term is in [-128, +128] (+128 = -(-128)), so the sum of four is in
  // [-512, +512]. +512 needs 11 signed bits: 10 bits stop at +511.
  logic [7:0]  wbyte;
  logic [10:0] t0, t1, t2, t3, tern_sum;

  // one ternary term: +x, -x or 0, with x sign-extended to 11 bits
  function automatic logic [10:0] tern(input logic [1:0] w, input logic [7:0] x);
    logic [10:0] xe;
    xe = {{3{x[7]}}, x};
    case (w)
      2'b01:   tern = xe;
      2'b11:   tern = -xe;
      default: tern = 11'd0;
    endcase
  endfunction

  always_comb begin
    case (wsel)
      2'd0:    wbyte = b[ 7: 0];
      2'd1:    wbyte = b[15: 8];
      2'd2:    wbyte = b[23:16];
      default: wbyte = b[31:24];
    endcase
  end

  assign t0 = tern(wbyte[1:0], a[ 7: 0]);
  assign t1 = tern(wbyte[3:2], a[15: 8]);
  assign t2 = tern(wbyte[5:4], a[23:16]);
  assign t3 = tern(wbyte[7:6], a[31:24]);
  assign tern_sum = t0 + t1 + t2 + t3;

  // ---------------- result ----------------
  always_comb begin
    case (funct3)
      3'b000:  y = DOT4_EN ? acc + {{14{dot_sum[17]}}, dot_sum}  : acc;
      3'b001:  y = TMAC_EN ? acc + {{21{tern_sum[10]}}, tern_sum} : acc;
      default: y = acc;
    endcase
  end

endmodule
