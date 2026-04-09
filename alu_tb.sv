`timescale 1ns/1ps

module alu_tb;

    logic [7:0] a;
    logic [7:0] b;
    logic [1:0] alu_sel;
    logic [7:0] result;

    ALU dut (
        .a(a),
        .b(b),
        .alu_sel(alu_sel),
        .result(result)
    );

    task check_result(
        input logic [7:0] exp
    );
        begin
            #10;
            if (result == exp)
                $display("PASS: alu_sel=%b a=%b b=%b result=%b", alu_sel, a, b, result);
            else
                $display("FAIL: alu_sel=%b a=%b b=%b result=%b expected=%b", alu_sel, a, b, result, exp);
        end
    endtask

    initial begin
        $display("Starting ALU testbench...");

        // ADD
        a = 8'd10; b = 8'd5; alu_sel = 2'b00;
        check_result(8'd15);

        // AND
        a = 8'b11001100; b = 8'b10101010; alu_sel = 2'b01;
        check_result(8'b10001000);

        // OR
        a = 8'b11001100; b = 8'b10101010; alu_sel = 2'b10;
        check_result(8'b11101110);

        // SHIFT RIGHT by 2
        a = 8'b00111100; b = 8'b00000010; alu_sel = 2'b11;
        check_result(8'b00001111);

        // SHIFT RIGHT by 4
        a = 8'b00110000; b = 8'b00000100; alu_sel = 2'b11;
        check_result(8'b00000011);

        $display("Testbench finished.");
        $finish;
    end

endmodule