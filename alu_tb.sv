module alu_tb;

    // DUT signals
    logic [7:0] a;
    logic [7:0] b;
    logic [1:0] alu_sel;
    logic       en;
    logic [7:0] result;

    // Instantiate DUT
    ALU dut (
        .a(a),
        .b(b),
        .alu_sel(alu_sel),
        .en(en),
        .result(result)
    );

    // Checker task
    task check(
        input logic [7:0]  a_in,
        input logic [7:0]  b_in,
        input logic [1:0]  sel,
        input logic        en_in,
        input logic [7:0]  expected
    );
        a      = a_in;
        b      = b_in;
        alu_sel = sel;
        en     = en_in;
        #1; // let combinational logic settle
        if (result === expected)
            $display("PASS | en=%b alu_sel=%b | a=%h b=%h | result=%h", en_in, sel, a_in, b_in, result);
        else
            $display("FAIL | en=%b alu_sel=%b | a=%h b=%h | got=%h expected=%h", en_in, sel, a_in, b_in, result, expected);
    endtask

    initial begin
        $display("=== ALU Testbench ===");

        // --- en=0 tests (should always output 0) ---
        $display("--- en=0 ---");
        check(8'hFF, 8'hFF, 2'b00, 0, 8'h00);
        check(8'hFF, 8'hFF, 2'b01, 0, 8'h00);
        check(8'hFF, 8'hFF, 2'b10, 0, 8'h00);
        check(8'hFF, 8'hFF, 2'b11, 0, 8'h00);

        // --- ADD tests ---
        $display("--- ADD (alu_sel=00) ---");
        check(8'h00, 8'h00, 2'b00, 1, 8'h00); // 0+0
        check(8'h01, 8'h01, 2'b00, 1, 8'h02); // 1+1
        check(8'hFF, 8'h01, 2'b00, 1, 8'h00); // overflow
        check(8'hA5, 8'h5A, 2'b00, 1, 8'hFF); // 165+90=255
        check(8'h0F, 8'hF0, 2'b00, 1, 8'hFF); // 15+240=255

        // --- AND tests ---
        $display("--- AND (alu_sel=01) ---");
        check(8'hFF, 8'h00, 2'b01, 1, 8'h00);
        check(8'hFF, 8'hFF, 2'b01, 1, 8'hFF);
        check(8'hA5, 8'h5A, 2'b01, 1, 8'h00);
        check(8'hF0, 8'hFF, 2'b01, 1, 8'hF0);
        check(8'h0F, 8'hFF, 2'b01, 1, 8'h0F);

        // --- OR tests ---
        $display("--- OR (alu_sel=10) ---");
        check(8'h00, 8'h00, 2'b10, 1, 8'h00);
        check(8'hFF, 8'h00, 2'b10, 1, 8'hFF);
        check(8'hA5, 8'h5A, 2'b10, 1, 8'hFF);
        check(8'hF0, 8'h0F, 2'b10, 1, 8'hFF);
        check(8'h00, 8'hFF, 2'b10, 1, 8'hFF);

        // --- SHIFT RIGHT tests ---
        $display("--- SHIFT RIGHT (alu_sel=11) ---");
        check(8'hFF, 8'h00, 2'b11, 1, 8'hFF); // shift by 0
        check(8'hFF, 8'h01, 2'b11, 1, 8'h7F); // shift by 1
        check(8'hFF, 8'h02, 2'b11, 1, 8'h3F); // shift by 2
        check(8'hFF, 8'h04, 2'b11, 1, 8'h0F); // shift by 4
        check(8'hFF, 8'h07, 2'b11, 1, 8'h01); // shift by 7
        check(8'h80, 8'h03, 2'b11, 1, 8'h10); // 128 >> 3 = 16

        $display("=== Testbench complete ===");
        $finish;
    end

endmodule