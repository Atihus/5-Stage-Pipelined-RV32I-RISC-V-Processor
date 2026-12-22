// main_mem.sv  (simulation only)
// Main memory for the cached system.
//   * line port: 16-byte reads and writes with byte strobes. The request must
//     stay high until ready; ready pulses for one cycle LATENCY cycles after
//     the request first appears.
//   * instruction port: ideal combinational read. The proposal has no
//     instruction cache, so fetch never stalls.
// Loaded from the same hex files as mem_model.sv.

module main_mem #(
  parameter int WORDS   = 16384,       // 64 KB
  parameter int LATENCY = 10
) (
  input  logic         clk,
  input  logic [31:0]  i_addr,
  output logic [31:0]  i_rdata,

  input  logic         req,
  input  logic         we,
  input  logic [31:0]  addr,           // line aligned
  input  logic [15:0]  wstrb,
  input  logic [127:0] wdata,
  output logic [127:0] rdata,
  output logic         ready
);

  localparam int AW = $clog2(WORDS);

  logic [31:0] mem [0:WORDS-1];

  function automatic logic in_range(input logic [31:0] a);
    in_range = (a >> 2) < WORDS;
  endfunction

  assign i_rdata = in_range(i_addr) ? mem[i_addr[AW+1:2]] : 32'h0000_0013;

  // ---------------- line port ----------------
  int cnt = 0;
  logic [AW-1:0] base;
  assign base = {addr[AW+1:4], 2'b00};

  initial ready = 1'b0;

  always @(posedge clk) begin
    ready <= 1'b0;
    if (req && !ready) begin
      if (cnt == LATENCY - 1) begin
        cnt   <= 0;
        ready <= 1'b1;
        for (int w = 0; w < 4; w++) begin
          if (we && in_range(addr)) begin
            for (int b = 0; b < 4; b++)
              if (wstrb[4*w + b]) mem[base + w][8*b +: 8] <= wdata[32*w + 8*b +: 8];
          end
          rdata[32*w +: 32] <= in_range(addr) ? mem[base + w] : 32'h0;
        end
      end else begin
        cnt <= cnt + 1;
      end
    end else begin
      cnt <= 0;
    end
  end

  // ---------------- image loader ----------------
  initial begin
    string hexfile;
    int fd, n, words;
    logic [31:0] w;
    for (int i = 0; i < WORDS; i++) mem[i] = 32'h0;
    if ($value$plusargs("HEX=%s", hexfile)) begin
      fd = $fopen(hexfile, "r");
      if (fd == 0) $fatal(1, "main_mem: cannot open %s", hexfile);
      words = 0;
      n = $fscanf(fd, "%h\n", w);
      while (n == 1 && words < WORDS) begin
        mem[words] = w;
        words++;
        n = $fscanf(fd, "%h\n", w);
      end
      $fclose(fd);
    end
  end

endmodule
