`timescale 1ns / 1ps

module SIMD_ALU_tb;

    // Inputs
    logic [15:0] a;
    logic [15:0] b;
    logic [1:0] alu_sel;

    // Outputs
    logic [15:0] result;

    // Instantiate the DUT
    SIMD_ALU_8bit_2way dut (
        .a(a),
        .b(b),
        .alu_sel(alu_sel),
        .result(result)
    );

    // Test procedure
    initial begin
        // Test ADD operation (alu_sel = 00)
        a = 16'h1234;  // Upper: 0x12, Lower: 0x34
        b = 16'h5678;  // Upper: 0x56, Lower: 0x78
        alu_sel = 2'b00;
        #10;
        $display("ADD: a=%h, b=%h, result=%h (Expected: %h)", a, b, result, {8'h12 + 8'h56, 8'h34 + 8'h78});

        // Test AND operation (alu_sel = 01)
        a = 16'hFFFF;
        b = 16'hAAAA;
        alu_sel = 2'b01;
        #10;
        $display("AND: a=%h, b=%h, result=%h (Expected: %h)", a, b, result, {8'hFF & 8'hAA, 8'hFF & 8'hAA});

        // Test OR operation (alu_sel = 10)
        a = 16'h1234;
        b = 16'h5678;
        alu_sel = 2'b10;
        #10;
        $display("OR: a=%h, b=%h, result=%h (Expected: %h)", a, b, result, {8'h12 | 8'h56, 8'h34 | 8'h78});

        // Test SHIFT RIGHT operation (alu_sel = 11)
        a = 16'hFF00;  // Upper: 0xFF, Lower: 0x00
        b = 16'h0301;  // Shift upper by 3, lower by 1
        alu_sel = 2'b11;
        #10;
        $display("SHIFT: a=%h, b=%h, result=%h (Expected: %h)", a, b, result, {8'hFF >> 3, 8'h00 >> 1});

        // Additional test: Different shifts
        a = 16'h8080;
        b = 16'h0702;  // Shift upper by 7, lower by 2
        alu_sel = 2'b11;
        #10;
        $display("SHIFT: a=%h, b=%h, result=%h (Expected: %h)", a, b, result, {8'h80 >> 7, 8'h80 >> 2});

        $finish;
    end

endmodule