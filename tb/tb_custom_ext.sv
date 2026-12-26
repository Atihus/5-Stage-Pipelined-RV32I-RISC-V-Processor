// tb_custom_ext.sv  (simulation only)
// Bit-exact check of DOT4 and TMAC against a reference model written with
// plain integer arithmetic, a different style from the RTL. Covers random
// operands, corner bytes (-128, 127, -1, 0) and every TMAC weight byte,
// including the unused weight code 10 (must count as 0).

`timescale 1ns/1ps

module tb_custom_ext;

  logic [2:0]  funct3;
  logic [1:0]  wsel;
  logic [31:0] a, b, acc, y;
  int errors = 0, checks = 0;

  custom_ext dut (.funct3(funct3), .wsel(wsel), .a(a), .b(b), .acc(acc), .y(y));

  function automatic int s8(input logic [7:0] v);   // signed byte as an int
    s8 = (v >= 8'd128) ? int'(v) - 256 : int'(v);
  endfunction

  function automatic logic [31:0] ref_model(input logic [2:0] f3, input logic [1:0] k,
                                            input logic [31:0] x, input logic [31:0] w,
                                            input logic [31:0] c);
    int sum, code;
    sum = 0;
    if (f3 == 3'b000) begin                         // DOT4
      for (int i = 0; i < 4; i++) sum += s8(x[8*i +: 8]) * s8(w[8*i +: 8]);
    end else begin                                  // TMAC
      for (int i = 0; i < 4; i++) begin
        code = (w >> (8 * k + 2 * i)) & 3;
        if (code == 1)      sum += s8(x[8*i +: 8]);
        else if (code == 3) sum -= s8(x[8*i +: 8]);
      end
    end
    ref_model = c + sum;                            // wraps mod 2^32, like the hardware
  endfunction

  task automatic check(input logic [2:0] f3, input logic [1:0] k,
                       input logic [31:0] x, input logic [31:0] w, input logic [31:0] c);
    logic [31:0] exp;
    funct3 = f3; wsel = k; a = x; b = w; acc = c;
    #1;
    exp = ref_model(f3, k, x, w, c);
    checks++;
    if (y !== exp) begin
      errors++;
      if (errors <= 10)
        $display("MISMATCH %s k=%0d a=%08h b=%08h acc=%08h got=%08h exp=%08h",
                 f3 == 0 ? "DOT4" : "TMAC", k, x, w, c, y, exp);
    end
  endtask

  logic [7:0] corner [0:5];

  initial begin
    corner[0] = 8'h80; corner[1] = 8'h7F; corner[2] = 8'hFF;
    corner[3] = 8'h00; corner[4] = 8'h01; corner[5] = 8'h81;

    // corner bytes in every lane, both instructions, every weight byte
    for (int i = 0; i < 6; i++)
      for (int j = 0; j < 6; j++) begin
        logic [31:0] x, w;
        x = {4{corner[i]}};
        w = {4{corner[j]}};
        check(3'b000, 2'd0, x, w, 32'h0);
        check(3'b000, 2'd0, x, w, 32'h7FFF_FFF0);     // accumulator overflow wraps
        for (int k = 0; k < 4; k++) check(3'b001, k[1:0], x, w, 32'hFFFF_FFFF);
      end

    // every 2-bit weight code combination for one weight byte
    for (int code = 0; code < 256; code++)
      for (int k = 0; k < 4; k++)
        check(3'b001, k[1:0], 32'h80_7F_FF_01, 32'(code) << (8 * k), $urandom);

    // random
    for (int n = 0; n < 20000; n++) begin
      check(3'b000, 2'(n), $urandom, $urandom, $urandom);
      check(3'b001, 2'(n), $urandom, $urandom, $urandom);
    end

    if (errors == 0) $display("tb_custom_ext: PASS (%0d checks)", checks);
    else             $display("tb_custom_ext: FAIL (%0d of %0d checks wrong)", errors, checks);
    $finish;
  end

endmodule
