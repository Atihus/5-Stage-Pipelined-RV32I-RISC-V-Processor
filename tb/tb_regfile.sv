// tb_regfile.sv  (simulation only)
// Checks: x0 stays zero, writes land in the right register, all three read
// ports work, and reset clears everything. Uses a shadow copy as reference.

`timescale 1ns/1ps

module tb_regfile;

  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;

  logic [4:0]  rs1_addr, rs2_addr, rs3_addr, rd_addr;
  logic [31:0] rs1_data, rs2_data, rs3_data, rd_data;
  logic        we;

  regfile dut (.*);

  logic [31:0] shadow [32];
  int errors = 0, checks = 0;

  task automatic compare_all();
    for (int r = 0; r < 32; r++) begin
      rs1_addr = r[4:0];
      rs2_addr = 5'(31 - r);
      rs3_addr = 5'((r + 7) % 32);
      #1;
      checks += 3;
      if (rs3_data !== shadow[(r + 7) % 32]) begin errors++; $display("rs3 x%0d got %08h exp %08h", (r + 7) % 32, rs3_data, shadow[(r + 7) % 32]); end
      if (rs1_data !== shadow[r])      begin errors++; $display("rs1 x%0d got %08h exp %08h", r, rs1_data, shadow[r]); end
      if (rs2_data !== shadow[31 - r]) begin errors++; $display("rs2 x%0d got %08h exp %08h", 31 - r, rs2_data, shadow[31 - r]); end
    end
  endtask

  initial begin
    we = 0; rd_addr = 0; rd_data = 0; rs1_addr = 0; rs2_addr = 0; rs3_addr = 0;
    foreach (shadow[i]) shadow[i] = 32'h0;

    repeat (2) @(posedge clk);
    rst_n = 1;
    compare_all();                         // all zero after reset

    // random writes, including attempts to write x0
    for (int k = 0; k < 500; k++) begin
      @(negedge clk);
      we      = 1'b1;
      rd_addr = 5'($urandom_range(0, 31));
      rd_data = $urandom;
      @(posedge clk);
      #1;
      if (rd_addr != 0) shadow[rd_addr] = rd_data;
    end
    @(negedge clk) we = 0;
    compare_all();

    // write disabled must not change anything
    @(negedge clk); we = 0; rd_addr = 5'd5; rd_data = 32'hDEAD_BEEF;
    @(posedge clk); #1;
    compare_all();

    if (errors == 0) $display("tb_regfile: PASS (%0d checks)", checks);
    else             $display("tb_regfile: FAIL (%0d of %0d checks wrong)", errors, checks);
    $finish;
  end

endmodule
