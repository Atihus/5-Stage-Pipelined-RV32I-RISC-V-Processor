// tb_alu.sv  (simulation only)
// Self-checking ALU test: directed corner cases plus random vectors,
// each compared against a reference model written independently below.

`timescale 1ns/1ps

module tb_alu;
  `include "rv32i_defs.svh"

  logic [31:0] a, b, y;
  logic [3:0]  op;
  int errors = 0, checks = 0;

  alu dut (.a(a), .b(b), .op(op), .y(y));

  // Reference model, written differently from the RTL on purpose
  // (bit loop for SRA, subtraction sign for SLT) so a shared mistake is unlikely.
  function automatic logic [31:0] ref_alu(input logic [31:0] x,
                                          input logic [31:0] z,
                                          input logic [3:0]  o);
    logic [32:0] diff;
    logic [31:0] r;
    integer i;
    diff = {x[31], x} - {z[31], z};       // 33-bit signed difference
    case (o)
      ALU_ADD:  r = x + z;
      ALU_SUB:  r = x - z;
      ALU_SLL:  r = x << z[4:0];
      ALU_SLT:  r = {31'b0, diff[32]};
      ALU_SLTU: r = {31'b0, ({1'b0, x} - {1'b0, z}) >> 32 != 0};
      ALU_XOR:  r = x ^ z;
      ALU_SRL:  r = x >> z[4:0];
      ALU_SRA: begin
        r = x >> z[4:0];
        for (i = 0; i < 32; i = i + 1)
          if (i >= 32 - z[4:0]) r[i] = x[31];
      end
      ALU_OR:   r = x | z;
      ALU_AND:  r = x & z;
      default:  r = 32'd0;
    endcase
    ref_alu = r;
  endfunction

  task automatic check(logic [31:0] ta, logic [31:0] tb_, logic [3:0] top);
    logic [31:0] exp;
    a = ta; b = tb_; op = top;
    #1;
    exp = ref_alu(ta, tb_, top);
    checks++;
    if (y !== exp) begin
      errors++;
      if (errors <= 10)
        $display("MISMATCH op=%0d a=%08h b=%08h  got=%08h exp=%08h", top, ta, tb_, y, exp);
    end
  endtask

  // corner-case operands
  logic [31:0] corners [8];

  initial begin
    corners[0] = 32'h0;          corners[1] = 32'h1;
    corners[2] = 32'hFFFF_FFFF;  corners[3] = 32'h7FFF_FFFF;
    corners[4] = 32'h8000_0000;  corners[5] = 32'h0000_001F;
    corners[6] = 32'h0000_0020;  corners[7] = 32'hAAAA_5555;

    for (int o = 0; o <= 9; o++) begin
      foreach (corners[i]) foreach (corners[j]) check(corners[i], corners[j], o[3:0]);
      for (int k = 0; k < 2000; k++) check($urandom, $urandom, o[3:0]);
    end
    if (errors == 0) $display("tb_alu: PASS (%0d checks)", checks);
    else             $display("tb_alu: FAIL (%0d of %0d checks wrong)", errors, checks);
    $finish;
  end

endmodule
