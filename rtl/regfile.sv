// regfile.sv
// 32 x 32-bit register file: three combinational read ports, one
// synchronous write port. x0 always reads as zero.
// The third port reads rd, which the custom accumulate instructions
// (DOT4, TMAC) use as their third source operand.

module regfile (
  input  logic        clk,
  input  logic        rst_n,
  // read ports
  input  logic [4:0]  rs1_addr,
  input  logic [4:0]  rs2_addr,
  input  logic [4:0]  rs3_addr,
  output logic [31:0] rs1_data,
  output logic [31:0] rs2_data,
  output logic [31:0] rs3_data,
  // write port
  input  logic        we,
  input  logic [4:0]  rd_addr,
  input  logic [31:0] rd_data
);

  logic [31:0] regs [1:31];   // x0 is not stored

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 1; i < 32; i++) regs[i] <= 32'b0;
    end else if (we && rd_addr != 5'd0) begin
      regs[rd_addr] <= rd_data;
    end
  end

  assign rs1_data = (rs1_addr == 5'd0) ? 32'b0 : regs[rs1_addr];
  assign rs2_data = (rs2_addr == 5'd0) ? 32'b0 : regs[rs2_addr];
  assign rs3_data = (rs3_addr == 5'd0) ? 32'b0 : regs[rs3_addr];

endmodule
