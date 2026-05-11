`timescale 1ns/1ps

module SIMD_ALU_tb;

    logic clk;
    logic rst;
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

    task automatic wait_for_valid_first;
        begin
            do begin
                @(posedge clk); #1;
            end while (valid_first !== 1'b1);
        end
    endtask

    task automatic wait_for_valid_second;
        begin
            do begin
                @(posedge clk); #1;
            end while (valid_second !== 1'b1);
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
            a = a1; b = b1; @(posedge clk); #1;
            a = a2; b = b2; @(posedge clk); #1;
            a = a3; b = b3; @(posedge clk); #1;
            a = a4; b = b4; @(posedge clk); #1;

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
    // Mid-stream reset: drain spurious post-reset op, then verify clean state
    // -------------------------
    task automatic run_midstream_reset_test;
        begin
            $display("--------------------------------------------------");
            $display("Starting mid-stream reset test");
            alu_sel = 2'b00;

            // Drive 2 nibbles of a partial operation
            a = 4'hA; b = 4'h1; @(posedge clk); #1;
            a = 4'hB; b = 4'h2; @(posedge clk); #1;

            // Assert reset mid-operation
            @(negedge clk);
            rst = 1'b1;
            a = '0; b = '0;
            repeat(2) @(posedge clk);

            @(negedge clk);
            rst = 1'b0;

            // Hold a=b=0; DUT will process 4 zero-nibbles as a fresh op (0+0)
            a = '0; b = '0;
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
            $display("Starting back-to-back test (no idle cycles between ops)");

            // Operation 1: ADD
            op1_a_lane0 = 8'h21; op1_b_lane0 = 8'h12;
            op1_a_lane1 = 8'h43; op1_b_lane1 = 8'h34;
            exp_op1_lane0 = op1_a_lane0 + op1_b_lane0;
            exp_op1_lane1 = op1_a_lane1 + op1_b_lane1;

            // Operation 2: AND with NON-ZERO results to verify computation
            op2_a_lane0 = 8'hF0; op2_b_lane0 = 8'hFF;  // 0xF0
            op2_a_lane1 = 8'hAA; op2_b_lane1 = 8'hCC;  // 0x88
            exp_op2_lane0 = op2_a_lane0 & op2_b_lane0;
            exp_op2_lane1 = op2_a_lane1 & op2_b_lane1;

            // Drive op1
            alu_sel = 2'b00;
            a = op1_a_lane0[3:0]; b = op1_b_lane0[3:0]; @(posedge clk); #1;
            a = op1_a_lane0[7:4]; b = op1_b_lane0[7:4]; @(posedge clk); #1;
            a = op1_a_lane1[3:0]; b = op1_b_lane1[3:0]; @(posedge clk); #1;
            a = op1_a_lane1[7:4]; b = op1_b_lane1[7:4]; @(posedge clk); #1;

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

            // Drive op2 immediately, no idle cycle
            alu_sel = 2'b01;
            a = op2_a_lane0[3:0]; b = op2_b_lane0[3:0]; @(posedge clk); #1;
            a = op2_a_lane0[7:4]; b = op2_b_lane0[7:4]; @(posedge clk); #1;
            a = op2_a_lane1[3:0]; b = op2_b_lane1[3:0]; @(posedge clk); #1;
            a = op2_a_lane1[7:4]; b = op2_b_lane1[7:4]; @(posedge clk); #1;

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
                a = r_a[0]; b = r_b[0]; @(posedge clk); #1;
                a = r_a[1]; b = r_b[1]; @(posedge clk); #1;
                a = r_a[2]; b = r_b[2]; @(posedge clk); #1;
                a = r_a[3]; b = r_b[3]; @(posedge clk); #1;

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
        $fsdbDumpfile("waveform.fsdb"); 
        $fsdbDumpvars(0, SIMD_ALU_tb);

        a       = 4'h0;
        b       = 4'h0;
        alu_sel = 2'b00;
        rst     = 1'b1;

        repeat(2) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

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