// lsu.sv
// Load/store alignment unit. Memory is 32 bits wide, so byte and
// halfword accesses need lane shifting, byte strobes and sign extension.
// Misaligned accesses are not supported (RV32I lets an implementation trap).

module lsu
(
  input  logic [2:0]  funct3,
  input  logic [1:0]  addr_lo,      // address bits [1:0]
  // store path
  input  logic [31:0] store_data,   // rs2
  input  logic        mem_we,
  output logic [31:0] wdata,
  output logic [3:0]  wstrb,
  // load path
  input  logic [31:0] rdata_word,   // full word from memory
  output logic [31:0] load_data
);

  `include "rv32i_defs.svh"

  // ---------------- stores ----------------
  always_comb begin
    case (funct3[1:0])
      2'b00: begin                                    // SB
        wdata = {4{store_data[7:0]}};
        wstrb = 4'b0001 << addr_lo;
      end
      2'b01: begin                                    // SH
        wdata = {2{store_data[15:0]}};
        wstrb = addr_lo[1] ? 4'b1100 : 4'b0011;
      end
      default: begin                                  // SW
        wdata = store_data;
        wstrb = 4'b1111;
      end
    endcase
    if (!mem_we) wstrb = 4'b0000;
  end

  // ---------------- loads ----------------
  /* verilator lint_off UNUSEDSIGNAL */
  logic [31:0] shifted;           // only the low 16 bits are used
  /* verilator lint_on UNUSEDSIGNAL */
  assign shifted = rdata_word >> {addr_lo, 3'b000};

  always_comb begin
    case (funct3)
      F3_B:    load_data = {{24{shifted[7]}},  shifted[7:0]};
      F3_H:    load_data = {{16{shifted[15]}}, shifted[15:0]};
      F3_BU:   load_data = {24'b0, shifted[7:0]};
      F3_HU:   load_data = {16'b0, shifted[15:0]};
      default: load_data = rdata_word;                // LW
    endcase
  end

endmodule
