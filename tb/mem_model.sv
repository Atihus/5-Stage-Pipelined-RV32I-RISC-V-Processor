// mem_model.sv  (simulation only)
// Unified instruction + data memory with combinational reads, as the
// single-cycle core needs. Writes happen on the clock edge with byte strobes.
// Loaded from a hex file with one 32-bit word per line.

module mem_model #(
  parameter int WORDS = 16384          // 64 KB
) (
  input  logic        clk,
  // instruction port
  input  logic [31:0] i_addr,
  output logic [31:0] i_rdata,
  // data port
  input  logic [31:0] d_addr,
  input  logic        d_we,
  input  logic [3:0]  d_wstrb,
  input  logic [31:0] d_wdata,
  output logic [31:0] d_rdata
);

  localparam int AW = $clog2(WORDS);

  logic [31:0] mem [0:WORDS-1];

  function automatic logic in_range(input logic [31:0] a);
    return (a >> 2) < WORDS;
  endfunction

  assign i_rdata = in_range(i_addr) ? mem[i_addr[AW+1:2]] : 32'h0000_0013; // NOP
  assign d_rdata = in_range(d_addr) ? mem[d_addr[AW+1:2]] : 32'h0;

  always_ff @(posedge clk) begin
    if (d_we && in_range(d_addr)) begin
      for (int b = 0; b < 4; b++)
        if (d_wstrb[b]) mem[d_addr[AW+1:2]][8*b +: 8] <= d_wdata[8*b +: 8];
    end
  end

  // Load the image word by word ($readmemh warns when the file is smaller
  // than the memory, which it always is here).
  initial begin
    string hexfile;
    int fd, n, words;
    logic [31:0] w;
    for (int i = 0; i < WORDS; i++) mem[i] = 32'h0;
    if (!$value$plusargs("HEX=%s", hexfile)) begin
      $display("mem_model: no +HEX=<file> given, memory is empty");
    end else begin
      fd = $fopen(hexfile, "r");
      if (fd == 0) $fatal(1, "mem_model: cannot open %s", hexfile);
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
