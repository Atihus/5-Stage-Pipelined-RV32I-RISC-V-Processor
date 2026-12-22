// l1_dcache.sv
// Phase 3: L1 data cache. 1 KB, direct-mapped, write-back, write-allocate,
// 64 lines x 16 bytes. Sits between the pipeline's MEM stage and a slow
// main memory that transfers whole 16-byte lines.
//
// Address split (32-bit byte address, default 64 lines):
//   [31:10] tag (22 bits) | [9:4] index (6 bits) | [3:2] word | [1:0] byte
//
// FSM
//   COMPARE_TAG  Default state. Checks every request in the same cycle, so a
//                hit costs no extra cycles. (The proposal's IDLE and
//                COMPARE_TAG are merged for this reason.) A miss raises
//                stall and moves to WRITE_BACK (victim dirty) or ALLOCATE.
//   WRITE_BACK   Writes the dirty victim line to memory, then ALLOCATE.
//   ALLOCATE     Reads the missing line from memory and installs it, then
//                back to COMPARE_TAG, where the waiting access now hits.
//   MEM_DIRECT   Only when ENABLE = 0 (no cache): every access goes straight
//                to memory. This is the baseline for the AMAT comparison.
//
// Addresses at or above UNCACHED_BASE bypass the cache and complete at once
// (reads return 0). The test bench's TOHOST register lives there.
//
// stall stays high from the cycle a miss is seen until the cycle the access
// completes. The pipeline freezes completely while it is high.

module l1_dcache #(
  parameter bit          ENABLE        = 1'b1,
  parameter int          LINES         = 64,           // 64 x 16 B = 1 KB
  parameter logic [31:0] UNCACHED_BASE = 32'h0001_0000
) (
  input  logic         clk,
  input  logic         rst_n,

  // CPU side (from the MEM stage)
  input  logic         cpu_re,
  input  logic         cpu_we,
  input  logic [31:0]  cpu_addr,
  input  logic [3:0]   cpu_wstrb,
  input  logic [31:0]  cpu_wdata,
  output logic [31:0]  cpu_rdata,
  output logic         stall,

  // memory side: one 16-byte line per transfer, request held until ready
  output logic         mem_req,
  output logic         mem_we,
  output logic [31:0]  mem_addr,      // line aligned
  output logic [15:0]  mem_wstrb,
  output logic [127:0] mem_wdata,
  input  logic [127:0] mem_rdata,
  input  logic         mem_ready
);

  localparam int IW = $clog2(LINES);    // index bits
  localparam int TW = 32 - IW - 4;      // tag bits

  // FSM states (plain constants rather than an enum, for tool portability)
  localparam logic [1:0] COMPARE_TAG = 2'd0;
  localparam logic [1:0] WRITE_BACK  = 2'd1;
  localparam logic [1:0] ALLOCATE    = 2'd2;
  localparam logic [1:0] MEM_DIRECT  = 2'd3;

  logic [1:0] state, state_n;

  // ---------------- storage ----------------
  logic          valid [0:LINES-1];
  logic          dirty [0:LINES-1];
  logic [TW-1:0] tags  [0:LINES-1];
  logic [127:0]  data  [0:LINES-1];

  // ---------------- address decode ----------------
  logic          req, uncached, hit;
  logic [IW-1:0] idx;
  logic [TW-1:0] tag_in;
  logic [1:0]    word;

  assign req      = cpu_re || cpu_we;
  assign uncached = cpu_addr >= UNCACHED_BASE;
  assign idx      = cpu_addr[IW+3:4];
  assign tag_in   = cpu_addr[31:IW+4];
  assign word     = cpu_addr[3:2];
  assign hit      = ENABLE && valid[idx] && tags[idx] == tag_in;

  // ---------------- no-cache mode bookkeeping ----------------
  logic        done;          // MEM_DIRECT finished; complete the access this cycle
  logic [31:0] hold_rdata;    // word read in MEM_DIRECT

  // ---------------- stall ----------------
  always_comb begin
    if (!req || uncached)          stall = 1'b0;
    else if (state != COMPARE_TAG) stall = 1'b1;
    else if (ENABLE)               stall = !hit;
    else                           stall = !done;
  end

  // ---------------- CPU read data ----------------
  logic [127:0] line;
  assign line = data[idx];

  always_comb begin
    if (uncached)    cpu_rdata = 32'b0;
    else if (ENABLE) cpu_rdata = line[32*word +: 32];
    else             cpu_rdata = hold_rdata;
  end

  // ---------------- memory side ----------------
  always_comb begin
    mem_req   = 1'b0;
    mem_we    = 1'b0;
    mem_addr  = {cpu_addr[31:4], 4'b0};
    mem_wstrb = 16'b0;
    mem_wdata = {4{cpu_wdata}};
    case (state)
      WRITE_BACK: begin                       // victim's own address
        mem_req   = 1'b1;
        mem_we    = 1'b1;
        mem_addr  = {tags[idx], idx, 4'b0};
        mem_wstrb = 16'hFFFF;
        mem_wdata = line;
      end
      ALLOCATE: begin
        mem_req   = 1'b1;
      end
      MEM_DIRECT: begin                       // single word, straight to memory
        mem_req   = 1'b1;
        mem_we    = cpu_we;
        mem_wstrb = cpu_we ? ({12'b0, cpu_wstrb} << {word, 2'b00}) : 16'b0;
      end
      default: ;
    endcase
  end

  // ---------------- next state ----------------
  always_comb begin
    state_n = state;
    case (state)
      COMPARE_TAG:
        if (req && !uncached) begin
          if (ENABLE && !hit)       state_n = (valid[idx] && dirty[idx]) ? WRITE_BACK : ALLOCATE;
          else if (!ENABLE && !done) state_n = MEM_DIRECT;
        end
      WRITE_BACK: if (mem_ready) state_n = ALLOCATE;
      ALLOCATE:   if (mem_ready) state_n = COMPARE_TAG;
      MEM_DIRECT: if (mem_ready) state_n = COMPARE_TAG;
      default:    state_n = COMPARE_TAG;
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) state <= COMPARE_TAG;
    else        state <= state_n;
  end

  // ---------------- line updates ----------------
  // Merge a 32-bit store, with byte strobes, into one word of a line.
  function automatic logic [127:0] merge(input logic [127:0] l, input logic [1:0] w,
                                         input logic [3:0] s, input logic [31:0] d);
    logic [127:0] r;
    r = l;
    for (int b = 0; b < 4; b++)
      if (s[b]) r[32*w + 8*b +: 8] = d[8*b +: 8];
    merge = r;
  endfunction

  logic write_hit, fill;
  assign write_hit = ENABLE && state == COMPARE_TAG && cpu_we && !uncached && hit;
  assign fill      = state == ALLOCATE && mem_ready;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < LINES; i++) begin
        valid[i] <= 1'b0;
        dirty[i] <= 1'b0;
      end
    end else if (fill) begin
      valid[idx] <= 1'b1;
      dirty[idx] <= 1'b0;
    end else if (write_hit) begin
      dirty[idx] <= 1'b1;
    end
  end

  // Tag and data arrays need no reset: valid guards them.
  always_ff @(posedge clk) begin
    if (fill) begin
      tags[idx] <= tag_in;
      data[idx] <= mem_rdata;
    end else if (write_hit) begin
      data[idx] <= merge(line, word, cpu_wstrb, cpu_wdata);
    end
  end

  // no-cache mode: capture the word, then let the access complete next cycle
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      done       <= 1'b0;
      hold_rdata <= 32'b0;
    end else if (state == MEM_DIRECT && mem_ready) begin
      done       <= 1'b1;
      hold_rdata <= mem_rdata[32*word +: 32];
    end else if (state == COMPARE_TAG && done) begin
      done       <= 1'b0;                 // the waiting access completes now
    end
  end

  // ---------------- statistics (read by the test bench) ----------------
  // Synthesis removes these, since nothing outside the cache reads them.
  logic [31:0] cnt_access, cnt_miss, cnt_writeback, cnt_stall;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cnt_access <= 0; cnt_miss <= 0; cnt_writeback <= 0; cnt_stall <= 0;
    end else begin
      if (req && !uncached && !stall)                    cnt_access    <= cnt_access + 1;
      if (state == COMPARE_TAG && state_n != COMPARE_TAG) cnt_miss     <= cnt_miss + 1;
      if (state == WRITE_BACK && mem_ready)              cnt_writeback <= cnt_writeback + 1;
      if (stall)                                         cnt_stall     <= cnt_stall + 1;
    end
  end

endmodule
