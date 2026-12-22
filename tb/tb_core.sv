// tb_core.sv  (simulation only)
// Runs one program on the single-cycle core. The program signals the end by
// storing to the TOHOST address (riscv-tests convention):
//   value 1               -> PASS
//   value (n << 1) | 1    -> FAIL in test case n
//
// Plusargs:
//   +HEX=<file>      program image (required)
//   +MAXCYC=<n>      timeout in cycles (default 100000)
//   +VCD             dump waveforms to dump.vcd
//   +TRACE           print every retired instruction

`timescale 1ns/1ps

module tb_core;

  localparam logic [31:0] TOHOST = 32'h0001_0000;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;           // 100 MHz

  // core <-> memory
  logic [31:0] imem_addr, imem_rdata;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic        dmem_re, dmem_we;
  logic [3:0]  dmem_wstrb;
  logic        illegal;
  logic [31:0] instret;

  core_single_cycle dut (
    .clk           (clk),
    .rst_n         (rst_n),
    .imem_addr     (imem_addr),
    .imem_rdata    (imem_rdata),
    .dmem_addr     (dmem_addr),
    .dmem_re       (dmem_re),
    .dmem_we       (dmem_we),
    .dmem_wstrb    (dmem_wstrb),
    .dmem_wdata    (dmem_wdata),
    .dmem_rdata    (dmem_rdata),
    .illegal_instr (illegal),
    .instret       (instret)
  );

  mem_model #(.WORDS(16384)) u_mem (
    .clk     (clk),
    .i_addr  (imem_addr),
    .i_rdata (imem_rdata),
    .d_addr  (dmem_addr),
    .d_we    (dmem_we),
    .d_wstrb (dmem_wstrb),
    .d_wdata (dmem_wdata),
    .d_rdata (dmem_rdata)
  );

  int unsigned cycles = 0;
  int unsigned max_cycles = 100000;
  bit trace = 0;

  initial begin
    if (!$value$plusargs("MAXCYC=%d", max_cycles)) max_cycles = 100000;
    trace = $test$plusargs("TRACE");
    if ($test$plusargs("VCD")) begin
      $dumpfile("dump.vcd");
      $dumpvars(0, tb_core);
    end
    repeat (2) @(posedge clk);
    rst_n <= 1'b1;
  end

  always @(posedge clk) begin
    if (rst_n) begin
      cycles <= cycles + 1;

      if (trace)
        $display("%6d  pc=%08h  instr=%08h", cycles, imem_addr, imem_rdata);

      if (illegal) begin
        $display("FAIL: illegal instruction %08h at pc %08h", imem_rdata, imem_addr);
        $finish;
      end

      if (dmem_we && dmem_addr == TOHOST) begin
        if (dmem_wdata == 32'd1)
          $display("PASS  (%0d cycles, %0d instructions)", cycles + 1, instret + 1);
        else
          $display("FAIL: test case %0d  (%0d cycles)", dmem_wdata >> 1, cycles + 1);
        $finish;
      end

      if (cycles >= max_cycles) begin
        $display("FAIL: timeout after %0d cycles (pc=%08h)", cycles, imem_addr);
        $finish;
      end
    end
  end

endmodule
