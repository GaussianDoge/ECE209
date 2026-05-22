`timescale 1ns/1ps

module SIMD_ALU_tb;

    logic clk;
    logic rst;
    logic input_valid;
    logic [3:0] a;
    logic [3:0] b;
    logic [1:0] alu_sel;
    logic [7:0] result;
    logic valid_first;
    logic valid_second;

    supply1 VDD;
    supply0 VSS;

    chip_top dut (
        .VDD(VDD),
        .VSS(VSS),
        .clk(clk),
        .rst(rst),
        .input_valid(input_valid),
        .a(a),
        .b(b),
        .alu_sel(alu_sel),
        .result(result),
        .valid_first(valid_first),
        .valid_second(valid_second)
    );

    initial begin
        clk = 0;
        forever #5ns clk = ~clk;
    end

    int pass_count = 0;
    int fail_count = 0;

    function automatic [7:0] expected_alu(
        input [7:0] x,
        input [7:0] y,
        input [1:0] sel
    );
        begin
            case (sel)
                2'b00: expected_alu = x + y;
                2'b01: expected_alu = x & y;
                2'b10: expected_alu = x | y;
                2'b11: expected_alu = x >> y[2:0];
                default: expected_alu = 8'h00;
            endcase
        end
    endfunction

    // For gate-delay simulation, do not sample/check outputs immediately after posedge.
    // The gate-level valid/result signals may appear after clock-to-Q/net delays.
    task automatic wait_for_valid_first;
        begin
            do begin
                @(negedge clk);
                #1;
            end while (valid_first !== 1'b1);
        end
    endtask

    task automatic wait_for_valid_second;
        begin
            do begin
                @(negedge clk);
                #1;
            end while (valid_second !== 1'b1);
        end
    endtask

    // Drive input in the middle of the previous cycle, not right after posedge.
    // This gives the synthesized flops setup time before the next posedge and
    // keeps the old value held long enough after the previous posedge.
    task automatic drive_nibble(input logic [3:0] ta, input logic [3:0] tb);
        begin
            @(negedge clk);
            a           = ta;
            b           = tb;
            input_valid = 1'b1;

            // Wait through the sampling edge, but do not change a/b/input_valid here.
            @(posedge clk);
            #1;
        end
    endtask

    task automatic stop_drive;
        begin
            // Deassert valid only on the following negedge. This keeps the 4th nibble
            // and input_valid held after the 4th sampling posedge for gate-level hold time.
            @(negedge clk);
            input_valid = 1'b0;
            a           = 4'h0;
            b           = 4'h0;
            #1;
        end
    endtask

    task automatic drive_4_nibbles(
        input logic [3:0] a1, input logic [3:0] b1,
        input logic [3:0] a2, input logic [3:0] b2,
        input logic [3:0] a3, input logic [3:0] b3,
        input logic [3:0] a4, input logic [3:0] b4
    );
        begin
            drive_nibble(a1, b1);
            drive_nibble(a2, b2);
            drive_nibble(a3, b3);
            drive_nibble(a4, b4);
            stop_drive();
        end
    endtask

    // -------------------------
    // Directed test
    // -------------------------
    task automatic run_test(
        input string test_name,
        input [3:0] a1, input [3:0] b1,
        input [3:0] a2, input [3:0] b2,
        input [3:0] a3, input [3:0] b3,
        input [3:0] a4, input [3:0] b4,
        input [1:0] sel
    );
        logic [7:0] alu1_a, alu1_b, alu2_a, alu2_b;
        logic [7:0] expected_first, expected_second;
        begin
            alu1_a = {a2, a1};
            alu1_b = {b2, b1};
            alu2_a = {a4, a3};
            alu2_b = {b4, b3};
            expected_first  = expected_alu(alu1_a, alu1_b, sel);
            expected_second = expected_alu(alu2_a, alu2_b, sel);

            $display("--------------------------------------------------");
            $display("Starting %s test with alu_sel = %b", test_name, sel);
            $display("ALU1: a=%h b=%h expected=%h", alu1_a, alu1_b, expected_first);
            $display("ALU2: a=%h b=%h expected=%h", alu2_a, alu2_b, expected_second);

            alu_sel = sel;
            drive_4_nibbles(a1, b1, a2, b2, a3, b3, a4, b4);

            wait_for_valid_first();
            if (result !== expected_first) begin
                $error("%s lane0 FAIL: got %h, expected %h", test_name, result, expected_first);
                fail_count++;
            end else begin
                $display("PASS %s lane0: %h", test_name, result);
                pass_count++;
            end

            wait_for_valid_second();
            if (result !== expected_second) begin
                $error("%s lane1 FAIL: got %h, expected %h", test_name, result, expected_second);
                fail_count++;
            end else begin
                $display("PASS %s lane1: %h", test_name, result);
                pass_count++;
            end
        end
    endtask

    // -------------------------
    // Mid-stream reset: verify partial op is discarded, then send a clean zero op
    // -------------------------
    task automatic run_midstream_reset_test;
        begin
            $display("--------------------------------------------------");
            $display("Starting mid-stream reset test");
            alu_sel = 2'b00;

            // Drive 2 nibbles of a partial operation
            drive_nibble(4'hA, 4'h1);
            drive_nibble(4'hB, 4'h2);

            // Assert reset mid-operation
            @(negedge clk);
            rst = 1'b1;
            input_valid = 1'b0;
            a = '0;
            b = '0;
            repeat(2) @(posedge clk);

            @(negedge clk);
            rst = 1'b0;

            // After reset, explicitly send 4 valid zero-nibbles as a fresh op (0+0)
            drive_4_nibbles(4'h0, 4'h0, 4'h0, 4'h0, 4'h0, 4'h0, 4'h0, 4'h0);

            wait_for_valid_first();
            if (result === 8'h00) begin
                $display("PASS mid-stream reset: post-reset lane0 = 0x00");
                pass_count++;
            end else begin
                $error("Mid-stream reset lane0 FAIL: got %h, expected 00", result);
                fail_count++;
            end

            wait_for_valid_second();
            if (result === 8'h00) begin
                $display("PASS mid-stream reset: post-reset lane1 = 0x00");
                pass_count++;
            end else begin
                $error("Mid-stream reset lane1 FAIL: got %h, expected 00", result);
                fail_count++;
            end
        end
    endtask

    // -------------------------
    // Back-to-back test (with non-zero expected values)
    // -------------------------
    task automatic run_back_to_back_test;
        logic [7:0] op1_a_lane0, op1_b_lane0, op1_a_lane1, op1_b_lane1;
        logic [7:0] op2_a_lane0, op2_b_lane0, op2_a_lane1, op2_b_lane1;
        logic [7:0] exp_op1_lane0, exp_op1_lane1;
        logic [7:0] exp_op2_lane0, exp_op2_lane1;
        begin
            $display("--------------------------------------------------");
            $display("Starting back-to-back test (consecutive ops after previous output completes)");

            // Operation 1: ADD
            op1_a_lane0 = 8'h21; op1_b_lane0 = 8'h12;
            op1_a_lane1 = 8'h43; op1_b_lane1 = 8'h34;
            exp_op1_lane0 = op1_a_lane0 + op1_b_lane0;
            exp_op1_lane1 = op1_a_lane1 + op1_b_lane1;

            // Operation 2: AND with NON-ZERO results to verify computation
            op2_a_lane0 = 8'hF0; op2_b_lane0 = 8'hFF;
            op2_a_lane1 = 8'hAA; op2_b_lane1 = 8'hCC;
            exp_op2_lane0 = op2_a_lane0 & op2_b_lane0;
            exp_op2_lane1 = op2_a_lane1 & op2_b_lane1;

            // Drive op1
            alu_sel = 2'b00;
            drive_4_nibbles(
                op1_a_lane0[3:0], op1_b_lane0[3:0],
                op1_a_lane0[7:4], op1_b_lane0[7:4],
                op1_a_lane1[3:0], op1_b_lane1[3:0],
                op1_a_lane1[7:4], op1_b_lane1[7:4]
            );

            wait_for_valid_first();
            if (result !== exp_op1_lane0) begin
                $error("B2B op1 lane0 FAIL: got %h, expected %h", result, exp_op1_lane0);
                fail_count++;
            end else begin
                $display("PASS b2b op1 lane0: %h", result);
                pass_count++;
            end

            wait_for_valid_second();
            if (result !== exp_op1_lane1) begin
                $error("B2B op1 lane1 FAIL: got %h, expected %h", result, exp_op1_lane1);
                fail_count++;
            end else begin
                $display("PASS b2b op1 lane1: %h", result);
                pass_count++;
            end

            // Drive op2
            alu_sel = 2'b01;
            drive_4_nibbles(
                op2_a_lane0[3:0], op2_b_lane0[3:0],
                op2_a_lane0[7:4], op2_b_lane0[7:4],
                op2_a_lane1[3:0], op2_b_lane1[3:0],
                op2_a_lane1[7:4], op2_b_lane1[7:4]
            );

            wait_for_valid_first();
            if (result !== exp_op2_lane0) begin
                $error("B2B op2 lane0 FAIL: got %h, expected %h", result, exp_op2_lane0);
                fail_count++;
            end else begin
                $display("PASS b2b op2 lane0: %h", result);
                pass_count++;
            end

            wait_for_valid_second();
            if (result !== exp_op2_lane1) begin
                $error("B2B op2 lane1 FAIL: got %h, expected %h", result, exp_op2_lane1);
                fail_count++;
            end else begin
                $display("PASS b2b op2 lane1: %h", result);
                pass_count++;
            end
        end
    endtask

    // -------------------------
    // Random stimulus
    // -------------------------
    task automatic run_random_test(input int num_iterations);
        logic [3:0] r_a [0:3];
        logic [3:0] r_b [0:3];
        logic [1:0] r_sel;
        logic [7:0] alu1_a, alu1_b, alu2_a, alu2_b;
        logic [7:0] exp_lane0, exp_lane1;
        begin
            $display("--------------------------------------------------");
            $display("Starting random test (%0d iterations)", num_iterations);

            for (int i = 0; i < num_iterations; i++) begin
                for (int j = 0; j < 4; j++) begin
                    r_a[j] = $urandom_range(0, 15);
                    r_b[j] = $urandom_range(0, 15);
                end
                r_sel = $urandom_range(0, 3);

                alu1_a = {r_a[1], r_a[0]};
                alu1_b = {r_b[1], r_b[0]};
                alu2_a = {r_a[3], r_a[2]};
                alu2_b = {r_b[3], r_b[2]};
                exp_lane0 = expected_alu(alu1_a, alu1_b, r_sel);
                exp_lane1 = expected_alu(alu2_a, alu2_b, r_sel);

                alu_sel = r_sel;
                drive_4_nibbles(
                    r_a[0], r_b[0],
                    r_a[1], r_b[1],
                    r_a[2], r_b[2],
                    r_a[3], r_b[3]
                );

                wait_for_valid_first();
                if (result !== exp_lane0) begin
                    $error("RANDOM iter %0d lane0 FAIL: sel=%b a=%h b=%h got=%h exp=%h",
                           i, r_sel, alu1_a, alu1_b, result, exp_lane0);
                    fail_count++;
                end else begin
                    pass_count++;
                end

                wait_for_valid_second();
                if (result !== exp_lane1) begin
                    $error("RANDOM iter %0d lane1 FAIL: sel=%b a=%h b=%h got=%h exp=%h",
                           i, r_sel, alu2_a, alu2_b, result, exp_lane1);
                    fail_count++;
                end else begin
                    pass_count++;
                end
            end
            $display("Random test complete: %0d iterations done", num_iterations);
        end
    endtask

    // -------------------------
    // Main
    // -------------------------
    initial begin
        $dumpfile("waveform.fsdb");
        $dumpvars(0, SIMD_ALU_tb);

        a           = 4'h0;
        b           = 4'h0;
        alu_sel     = 2'b00;
        input_valid = 1'b0;
        rst         = 1'b1;

        // Reset delay intentionally kept unchanged.
        repeat(2) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        @(posedge clk); #1;

        // Directed
        run_test("ADD",
            4'h1, 4'h2, 4'h3, 4'h4, 4'h5, 4'h6, 4'h7, 4'h8, 2'b00);
        run_test("AND",
            4'h9, 4'h1, 4'h8, 4'h2, 4'h7, 4'h3, 4'h6, 4'h4, 2'b01);
        run_test("OR",
            4'hF, 4'hA, 4'h0, 4'h5, 4'hC, 4'h3, 4'h9, 4'h6, 2'b10);
        run_test("SHIFT RIGHT",
            4'h1, 4'h1, 4'h2, 4'h1, 4'h8, 4'h2, 4'hF, 4'h1, 2'b11);

        // Back-to-back
        run_back_to_back_test();

        // Mid-stream reset
        run_midstream_reset_test();

        // Recovery after reset
        run_test("POST-RESET ADD",
            4'h1, 4'h1, 4'h1, 4'h1, 4'h2, 4'h2, 4'h2, 4'h2, 2'b00);

        // Random
        run_random_test(50);

        $display("--------------------------------------------------");
        $display("SUMMARY: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count == 0)
            $display("ALL TESTS PASSED");
        else
            $display("SOME TESTS FAILED");
        $finish;
    end

    initial begin
        #500000ns;
        $display("TIMEOUT - simulation hung");
        $finish;
    end

endmodule
