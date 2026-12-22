// tb_core.sv  (simulation only)
// Runs one program on either core. Compile with -DPIPELINE for the 5-stage
// core; set parameters FWD and BP with iverilog -Ptb_core.FWD=0 etc.
//
// The program signals the end by storing to TOHOST (riscv-tests convention):
//   value 1               -> PASS
//   value (n << 1) | 1    -> FAIL in test case n
//
// Plusargs:
//   +HEX=<file>      program image (required)
//   +MAXCYC=<n>      timeout in cycles (default 200000)
//   +VCD             dump waveforms to dump.vcd
//   +TRACE           print the PC and instruction fetched every cycle

`timescale 1ns/1ps

module tb_core #(
  parameter bit FWD = 1'b1,     // pipeline only: forwarding on/off
  parameter bit BP  = 1'b1      // pipeline only: branch predictor on/off
);

  localparam logic [31:0] TOHOST = 32'h0001_0000;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;           // 100 MHz

  logic [31:0] imem_addr, imem_rdata;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic        dmem_re, dmem_we;
  logic [3:0]  dmem_wstrb;
  logic        illegal;
  logic [31:0] instret;

`ifdef PIPELINE
  core_pipeline #(.FORWARDING(FWD), .BPRED(BP)) dut (
`else
  core_single_cycle dut (
`endif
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
  int unsigned max_cycles;
  bit trace = 0;

  initial begin
    if (!$value$plusargs("MAXCYC=%d", max_cycles)) max_cycles = 200000;
    trace = $test$plusargs("TRACE");
    if ($test$plusargs("VCD")) begin
      $dumpfile("dump.vcd");
      $dumpvars(0, tb_core);
    end
    repeat (2) @(posedge clk);
    rst_n <= 1'b1;
  end

  // Instructions completed when the final TOHOST store is in MEM:
  // everything already retired, the instruction in WB, and the store itself.
  function automatic int unsigned instr_count();
`ifdef PIPELINE
    instr_count = instret + (dut.valid_w ? 1 : 0) + 1;
`else
    instr_count = instret + 1;
`endif
  endfunction

  task automatic report(input string verdict);
    int unsigned n;
    n = instr_count();
    $display("%s  cycles=%0d instr=%0d CPI=%0.3f", verdict, cycles + 1, n,
             $itor(cycles + 1) / $itor(n));
`ifdef PIPELINE
    $display("STATS load_use=%0d raw_stall=%0d mispredict=%0d control=%0d",
             dut.cnt_load_use, dut.cnt_raw_stall, dut.cnt_mispredict, dut.cnt_branches);
`endif
  endtask

  always @(posedge clk) begin
    if (rst_n) begin
      cycles <= cycles + 1;

      if (trace)
        $display("%6d  pc=%08h  instr=%08h", cycles, imem_addr, imem_rdata);

      if (illegal) begin
        $display("FAIL: illegal instruction reached write-back (cycle %0d)", cycles);
        $finish;
      end

      if (dmem_we && dmem_addr == TOHOST) begin
        if (dmem_wdata == 32'd1) report("PASS");
        else begin
          $display("FAIL: test case %0d", dmem_wdata >> 1);
          report("FAIL");
        end
        $finish;
      end

      if (cycles >= max_cycles) begin
        $display("FAIL: timeout after %0d cycles (pc=%08h)", cycles, imem_addr);
        $finish;
      end
    end
  end

endmodule
