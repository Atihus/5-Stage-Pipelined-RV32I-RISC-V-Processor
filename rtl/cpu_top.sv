// cpu_top.sv
// The complete processor: 5-stage pipeline + L1 data cache.
//   * instruction port: ideal single-cycle instruction memory (no I-cache)
//   * memory port: 16-byte line transfers to main memory, used by the cache
// This is the top level for synthesis and place-and-route (Phase 5).

module cpu_top #(
  parameter logic [31:0] RESET_PC     = 32'h0000_0000,
  parameter bit          FORWARDING   = 1'b1,
  parameter bit          BPRED        = 1'b1,
  parameter bit          DOT4_EN      = 1'b1,
  parameter bit          TMAC_EN      = 1'b1,
  parameter bit          DCACHE_EN    = 1'b1,
  parameter int          DCACHE_LINES = 64
) (
  input  logic         clk,
  input  logic         rst_n,

  output logic [31:0]  imem_addr,
  input  logic [31:0]  imem_rdata,

  output logic         mem_req,
  output logic         mem_we,
  output logic [31:0]  mem_addr,
  output logic [15:0]  mem_wstrb,
  output logic [127:0] mem_wdata,
  input  logic [127:0] mem_rdata,
  input  logic         mem_ready,

  output logic         illegal_instr,
  output logic [31:0]  instret
);

  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic        dmem_re, dmem_we, dmem_stall;
  logic [3:0]  dmem_wstrb;

  core_pipeline #(
    .RESET_PC   (RESET_PC),
    .FORWARDING (FORWARDING),
    .BPRED      (BPRED),
    .DOT4_EN    (DOT4_EN),
    .TMAC_EN    (TMAC_EN)
  ) u_core (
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
    .dmem_stall    (dmem_stall),
    .illegal_instr (illegal_instr),
    .instret       (instret)
  );

  l1_dcache #(
    .ENABLE (DCACHE_EN),
    .LINES  (DCACHE_LINES)
  ) u_dcache (
    .clk       (clk),
    .rst_n     (rst_n),
    .cpu_re    (dmem_re),
    .cpu_we    (dmem_we),
    .cpu_addr  (dmem_addr),
    .cpu_wstrb (dmem_wstrb),
    .cpu_wdata (dmem_wdata),
    .cpu_rdata (dmem_rdata),
    .stall     (dmem_stall),
    .mem_req   (mem_req),
    .mem_we    (mem_we),
    .mem_addr  (mem_addr),
    .mem_wstrb (mem_wstrb),
    .mem_wdata (mem_wdata),
    .mem_rdata (mem_rdata),
    .mem_ready (mem_ready)
  );

endmodule
