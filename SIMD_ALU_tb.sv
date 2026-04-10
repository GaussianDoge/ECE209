module SIMD_ALU_tb;

    // DUT signals
    logic        clk;
    logic        rst;
    logic [3:0]  a;
    logic [3:0]  b;
    logic [1:0]  alu_sel;
    logic [7:0]  result;
    logic        valid;

    // Instantiate DUT
    SIMD_ALU_8bit_2way dut (
        .clk(clk),
        .rst(rst),
        .a(a),
        .b(b),
        .alu_sel(alu_sel),
        .result(result),
        .valid(valid)
    );

    // Clock generation: 10ns period
    initial clk = 0;
    always #5 clk = ~clk;

    // Task to send 16-bit inputs serially (4 bits per cycle, LSB first)
    task send_inputs(
        input logic [15:0] a_full,
        input logic [15:0] b_full,
        input logic [1:0]  sel
    );
        logic [15:0] a_tmp, b_tmp;
        alu_sel = sel;
        a_tmp = a_full;
        b_tmp = b_full;
        repeat (4) begin
            a = a_tmp[3:0];
            b = b_tmp[3:0];
            a_tmp = a_tmp >> 4;
            b_tmp = b_tmp >> 4;
            @(posedge clk);
        end
    endtask

    // Task to collect 2-cycle output
    task collect_output(output logic [15:0] full_result);
        logic [7:0] lo, hi;
        // Wait for output phase cycle 1
        @(posedge clk);
        lo = result;
        // Wait for output phase cycle 2 (valid=1)
        @(posedge clk);
        hi = result;
        full_result = {hi, lo};
        if (!valid) $display("WARNING: valid not high on last output cycle!");
    endtask

    // Expected result checker
    task check_result(
        input logic [15:0] a_full,
        input logic [15:0] b_full,
        input logic [1:0]  sel,
        input logic [15:0] got
    );
        logic [15:0] expected;
        logic [7:0]  a_lo, a_hi, b_lo, b_hi;
        a_lo = a_full[7:0];
        a_hi = a_full[15:8];
        b_lo = b_full[7:0];
        b_hi = b_full[15:8];
        case (sel)
            2'b00: expected = {a_hi + b_hi, a_lo + b_lo};
            2'b01: expected = {a_hi & b_hi, a_lo & b_lo};
            2'b10: expected = {a_hi | b_hi, a_lo | b_lo};
            2'b11: expected = {a_hi >> b_hi[2:0], a_lo >> b_lo[2:0]};
        endcase

        if (got === expected)
            $display("PASS | alu_sel=%b | a=%h b=%h | result=%h", sel, a_full, b_full, got);
        else
            $display("FAIL | alu_sel=%b | a=%h b=%h | got=%h expected=%h", sel, a_full, b_full, got, expected);
    endtask

    // Main test
    logic [15:0] full_result;

    initial begin
        // Reset
        rst = 1; a = 0; b = 0; alu_sel = 0;
        @(posedge clk);
        @(posedge clk);
        rst = 0;

        // Test ADD
        send_inputs(16'h1234, 16'h0001, 2'b00);
        collect_output(full_result);
        check_result(16'h1234, 16'h0001, 2'b00, full_result);

        // Test AND
        send_inputs(16'hFF00, 16'h0FF0, 2'b01);
        collect_output(full_result);
        check_result(16'hFF00, 16'h0FF0, 2'b01, full_result);

        // Test OR
        send_inputs(16'hA0A0, 16'h0B0B, 2'b10);
        collect_output(full_result);
        check_result(16'hA0A0, 16'h0B0B, 2'b10, full_result);

        // Test SHIFT RIGHT
        send_inputs(16'hF0F0, 16'h0101, 2'b11);
        collect_output(full_result);
        check_result(16'hF0F0, 16'h0101, 2'b11, full_result);

        // Test edge case: all zeros
        send_inputs(16'h0000, 16'h0000, 2'b00);
        collect_output(full_result);
        check_result(16'h0000, 16'h0000, 2'b00, full_result);

        // Test edge case: all ones
        send_inputs(16'hFFFF, 16'hFFFF, 2'b01);
        collect_output(full_result);
        check_result(16'hFFFF, 16'hFFFF, 2'b01, full_result);

        $display("Testbench complete.");
        $finish;
    end

    // Timeout watchdog
    initial begin
        #10000;
        $display("TIMEOUT");
        $finish;
    end

endmodule