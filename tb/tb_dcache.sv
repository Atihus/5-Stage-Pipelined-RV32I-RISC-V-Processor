// tb_dcache.sv  (simulation only)
// Random self-checking test for l1_dcache + main_mem.
//
// Issues random loads and stores (byte, halfword and word strobes) over 8 KB,
// eight times the cache size, so lines constantly conflict, dirty lines get
// written back and refetched. Every load is checked against a shadow copy of
// memory. At the end every word is read back and checked, which also forces
// all dirty data through write-back and refill.
//
// Run with -Ptb_dcache.CACHE_EN=0 to test the no-cache path the same way.

`timescale 1ns/1ps

module tb_dcache #(
  parameter bit CACHE_EN = 1'b1,
  parameter int OPS      = 20000
);

  localparam int SPAN = 8192;                 // bytes tested
  localparam logic [31:0] UNCACHED = 32'h0001_0000;

  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;

  logic         cpu_re = 0, cpu_we = 0, stall;
  logic [31:0]  cpu_addr = 0, cpu_wdata = 0, cpu_rdata;
  logic [3:0]   cpu_wstrb = 0;
  logic         mem_req, mem_we, mem_ready;
  logic [31:0]  mem_addr;
  logic [15:0]  mem_wstrb;
  logic [127:0] mem_wdata, mem_rdata;

  l1_dcache #(.ENABLE(CACHE_EN)) dut (
    .clk(clk), .rst_n(rst_n),
    .cpu_re(cpu_re), .cpu_we(cpu_we), .cpu_addr(cpu_addr), .cpu_wstrb(cpu_wstrb),
    .cpu_wdata(cpu_wdata), .cpu_rdata(cpu_rdata), .stall(stall),
    .mem_req(mem_req), .mem_we(mem_we), .mem_addr(mem_addr), .mem_wstrb(mem_wstrb),
    .mem_wdata(mem_wdata), .mem_rdata(mem_rdata), .mem_ready(mem_ready)
  );

  logic [31:0] unused_i;
  main_mem #(.WORDS(16384), .LATENCY(10)) u_mem (
    .clk(clk), .i_addr(32'h0), .i_rdata(unused_i),
    .req(mem_req), .we(mem_we), .addr(mem_addr), .wstrb(mem_wstrb),
    .wdata(mem_wdata), .rdata(mem_rdata), .ready(mem_ready)
  );

  logic [7:0] shadow [0:SPAN-1];               // expected memory contents
  int errors = 0, loads = 0, stores = 0;

  // One access, held until the cache stops stalling.
  task automatic access(input bit is_store, input logic [31:0] a,
                        input logic [3:0] strb, input logic [31:0] d);
    logic [31:0] exp;
    @(negedge clk);
    cpu_re = !is_store; cpu_we = is_store;
    cpu_addr = a; cpu_wstrb = is_store ? strb : 4'b0; cpu_wdata = d;
    #1;
    while (stall) begin @(negedge clk); #1; end
    // the access completes at the next rising edge
    if (!is_store) begin
      loads++;
      if (a >= UNCACHED) exp = 32'h0;
      else for (int b = 0; b < 4; b++) exp[8*b +: 8] = shadow[a + b];
      if (cpu_rdata !== exp) begin
        errors++;
        if (errors <= 10)
          $display("MISMATCH load %08h: got %08h expected %08h", a, cpu_rdata, exp);
      end
    end else begin
      stores++;
      if (a < UNCACHED)
        for (int b = 0; b < 4; b++) if (strb[b]) shadow[a + b] = d[8*b +: 8];
    end
    @(posedge clk);
    #1;
    cpu_re = 0; cpu_we = 0;
  endtask

  function automatic logic [3:0] rand_strb();
    case ($urandom_range(0, 2))
      0:       rand_strb = 4'b0001 << $urandom_range(0, 3);   // byte
      1:       rand_strb = $urandom_range(0, 1) ? 4'b1100 : 4'b0011;  // half
      default: rand_strb = 4'b1111;                            // word
    endcase
  endfunction

  initial begin
    for (int i = 0; i < SPAN; i++) shadow[i] = 8'h00;   // main_mem starts zeroed
    repeat (3) @(posedge clk);
    rst_n = 1;

    for (int k = 0; k < OPS; k++) begin
      logic [31:0] a;
      // mostly a hot 2 KB region (so there are hits), sometimes anywhere,
      // occasionally the uncached region
      case ($urandom_range(0, 9))
        0, 1, 2:    a = {$urandom_range(0, SPAN / 4 - 1), 2'b00};
        3:          a = UNCACHED;
        default:    a = {$urandom_range(0, 511), 2'b00};
      endcase
      access($urandom_range(0, 1), a, rand_strb(), $urandom);
      if ($urandom_range(0, 7) == 0) @(negedge clk);   // idle cycles too
    end

    // read everything back
    for (int a = 0; a < SPAN; a += 4) access(1'b0, a, 4'b0, 32'b0);

    if (errors == 0)
      $display("tb_dcache (CACHE_EN=%0d): PASS (%0d loads, %0d stores; misses=%0d writebacks=%0d)",
               CACHE_EN, loads, stores, dut.cnt_miss, dut.cnt_writeback);
    else
      $display("tb_dcache (CACHE_EN=%0d): FAIL (%0d of %0d loads wrong)", CACHE_EN, errors, loads);
    $finish;
  end

endmodule
