`timescale 1ns/1ps
module vector_pcb_tester_tb;
    logic clk = 0;
    always #5 clk = ~clk;
    logic resetn = 0;
    logic [31:0] command = 0;
    wire [31:0] status;
    wire chip_clk, rst, load_mode, cpu_en, debug_mode, byte_valid;
    wire [7:0] instruction_byte, chip_data;
    wire chip_valid;
    logic corrupt = 0, drop_stream = 0, force_valid = 0;
    logic [7:0] returned_data = 0;
    logic returned_valid = 0;
    // Model a nonzero PCB/chip round trip; capture must not sample on launch.
    // 33 ns is off the 5 ns sample grid, so no sample lands on a transition.
    realtime return_delay = 33.0;
    realtime round_trips [2] = '{33.0, 37.0};
    always @(chip_data, corrupt)
        returned_data <= #(return_delay) chip_data ^ (corrupt ? 8'h01 : 8'h00);
    always @(chip_valid, drop_stream, force_valid)
        returned_valid <= #(return_delay) force_valid || (chip_valid && !drop_stream);
    supply1 VDD;
    supply0 VSS;
    vector_pcb_tester tester (
        .clk(clk), .resetn(resetn), .host_cmd(command), .host_status(status),
        .pcb_clk(chip_clk), .pcb_rst(rst), .pcb_load_mode(load_mode),
        .pcb_cpu_en(cpu_en), .pcb_debug_stream_mode(debug_mode),
        .pcb_instr_byte_in(instruction_byte), .pcb_instr_byte_valid(byte_valid),
        .pcb_stream_data_out(returned_data), .pcb_stream_valid_out(returned_valid),
        .clk_level(), .returned_pins()
    );
    chip_top #(.IMEM_WORDS(32), .DATA_MEM_BYTES(64)) chip (
        .VDD(VDD), .VSS(VSS), .clk(chip_clk), .rst(rst), .load_mode(load_mode),
        .cpu_en(cpu_en), .debug_stream_mode(debug_mode),
        .instr_byte_in(instruction_byte), .instr_byte_valid(byte_valid),
        .stream_data_out(chip_data), .stream_valid_out(chip_valid)
    );

    // Independent reference for the sample point: after each rising edge of
    // the chip clock pin, count `delay` clk edges (5 ns each) and record the
    // returned pins there. The tester must capture exactly these values.
    int ref_period = 1000, ref_delay = 0;
    bit tracking = 0;
    logic [8:0] pin_samples [$];
    always @(posedge chip_clk) if (tracking) begin
        automatic int n = (ref_delay == 0) ? ref_period : ref_delay;
        fork
            begin
                repeat (n) @(clk);
                pin_samples.push_back({returned_valid, returned_data});
            end
        join_none
    end
    // The chip clock must be 100 MHz / period with 50% duty.
    realtime last_rise = 0, last_fall = 0, high_time = 0, low_time = 0;
    always @(posedge chip_clk) begin low_time = $realtime - last_fall; last_rise = $realtime; end
    always @(negedge chip_clk) begin high_time = $realtime - last_rise; last_fall = $realtime; end

    task automatic send(input int op, input int address, input int payload,
                        input bit expect_error = 0);
        bit toggle;
        toggle = ~command[31];
        @(negedge clk);
        command = {toggle, 3'(op), 12'(address), 16'(payload)};
        @(negedge clk);
        if (status[31] !== toggle) $fatal(1, "Mailbox acknowledgement failed");
        if (status[27] !== expect_error) $fatal(1, "Command %0d error status %b", op, status[27]);
    endtask

    task automatic wait_done;
        int cycles;
        cycles = 0;
        while (!status[29] && cycles < 400000) begin
            @(negedge clk);
            cycles++;
        end
        if (!status[29]) $fatal(1, "Tester watchdog expired");
        if (chip_clk !== 0 || cpu_en !== 0) $fatal(1, "Done must stop clock low and disable CPU");
    endtask

    // period: clk cycles per chip cycle (100 MHz / period); sample: half clk
    // cycles after the rising edge, 0 = default (= period); raw: capture
    // every cycle's data pins.
    task automatic run_case(input string name, input int expected_count,
                            input bit debug_enabled = 1,
                            input bit expect_match = 1,
                            input int period = 40,
                            input int sample = 0,
                            input bit raw = 0,
                            input int cycles = 4096);
        logic [7:0] program_bytes [0:127];
        logic [7:0] expected_bytes [0:255];
        logic [7:0] got [$], want [$];
        int count, mismatches;
        $readmemh({"FPGA-Testing/vectors/", name, ".program.mem"}, program_bytes);
        $readmemh({"FPGA-Testing/vectors/", name, ".expected.mem"}, expected_bytes, 0, expected_count-1);
        send(4, 0, 0);
        for (int i = 0; i < 128; i++) send(0, i, int'(program_bytes[i]));
        send(1, 4, period);
        send(1, 5, sample);
        send(1, 1, cycles);
        ref_period = period;
        ref_delay = sample;
        pin_samples.delete();
        tracking = 1;
        send(2, 0, int'(debug_enabled) | (int'(raw) << 1));
        wait_done();
        tracking = 0;
        if (high_time != period * 5.0 || low_time != period * 5.0)
            $fatal(1, "%s period %0d: clock high %0t, low %0t", name, period, high_time, low_time);
        count = int'(status[26:16]);
        if (status[28]) $fatal(1, "Unexpected overflow");
        for (int i = 0; i < count; i++) begin
            send(3, i, 0);
            got.push_back(status[7:0]);
        end
        // Every capture equals the pins at the chosen sample point.
        foreach (pin_samples[i])
            if (raw || (debug_enabled && pin_samples[i][8])) want.push_back(pin_samples[i][7:0]);
        mismatches = (got.size() != want.size());
        foreach (got[i]) if (i < want.size() && got[i] !== want[i]) mismatches++;
        if (mismatches)
            $fatal(1, "%s period %0d sample %0d raw %b: %0d captures differ from the %0d pin samples",
                   name, period, sample, raw, count, want.size());
        if (raw) begin
            if (count != 8 + 5 * 32 + cycles) $fatal(1, "%s raw: %0d captures", name, count);
            $display("PASS %s raw period=%0d sample=%0d captured=%0d", name, period, sample, count);
            return;
        end
        if (count != (debug_enabled ? expected_count : 0))
            $fatal(1, "%s got %0d bytes, expected %0d", name, count, debug_enabled ? expected_count : 0);
        mismatches = 0;
        for (int i = 0; i < count; i++)
            if (got[i] !== expected_bytes[i]) mismatches++;
        if (expect_match && mismatches != 0) $fatal(1, "%s: %0d mismatched bytes", name, mismatches);
        if (!expect_match && mismatches == 0) $fatal(1, "Fault injection was not detected");
        $display("PASS %s debug=%b match=%b period=%0d sample=%0d captured=%0d",
                 name, debug_enabled, expect_match, period, sample, count);
    endtask

    initial begin
        repeat (4) @(negedge clk);
        resetn = 1;
        @(negedge clk);
        if (rst !== 1 || chip_clk !== 0 || cpu_en !== 0) $fatal(1, "Unsafe initial state");
        send(1, 0, 0, 1);  // Zero half period.
        send(1, 1, 0, 1);  // Empty run.
        send(1, 2, 16'h8000, 1);  // Half period past 2^31.
        send(0, 128, 0, 1);
        send(3, 0, 0, 1);  // No capture exists yet.
        send(2, 0, 1, 1);  // Reject incomplete image after fabric reset.
        // Older half-period form: period = 2 x half period.
        send(1, 0, 20);
        send(1, 2, 3);
        @(negedge clk);
        if (tester.period != 32'h0006_0028) $fatal(1, "Half-period form gave period %h", tester.period);

        run_case("smoke", 12);
        run_case("short1", 148);
        run_case("short2", 148);
        run_case("short2_readback", 156);
        run_case("short2_readback", 156);  // Reset/reload/repeat.
        run_case("short2", 148, 0);        // Stream suppression only.
        corrupt = 1;
        run_case("smoke", 12, 1, 0);
        corrupt = 0;

        // All 20 instructions at 1, 10, 50 and 100 MHz.
        run_case("mix_all", 172, 1, 1, 100, 0, 0, 1000);
        run_case("mix_all", 172, 1, 1, 10, 0, 0, 1000);
        run_case("mix_all", 172, 1, 1, 2, 0, 0, 1000);
        run_case("mix_all", 172, 1, 1, 1, 0, 0, 1000);
        // Every sample point at periods 1, 2 and 3 (odd: 1.5 cycles high),
        // at two round trips: 37 ns puts data transitions between the two
        // samples of a clk cycle at period 1, 33 ns does so at period 2.
        foreach (round_trips[k]) begin
            return_delay = round_trips[k];
            for (int p = 1; p <= 3; p++)
                for (int d = 1; d <= 2 * p; d++) begin
                    run_case("mix_all", 172, 1, 1, p, d, 1, 300);
                    run_case("mix_all", 172, 1, 1, p, d, 0, 300);
                end
        end
        return_delay = 33.0;
        // A few sample points at 10 MHz, before and after the falling edge.
        run_case("mix_all", 172, 1, 1, 10, 1, 1, 300);
        run_case("mix_all", 172, 1, 1, 10, 9, 1, 300);
        run_case("mix_all", 172, 1, 1, 10, 20, 1, 300);
        // Sample point past the next rising edge, and period 0: rejected.
        send(1, 4, 2);
        send(1, 5, 5);
        send(2, 0, 1, 1);
        send(1, 5, 0);
        send(1, 4, 0);
        send(2, 0, 1, 1);
        send(1, 4, 40);
        send(1, 1, 4096);

        drop_stream = 1;
        send(2, 0, 1);
        wait_done();
        if (status[26:16] != 0) $fatal(1, "Missing-stream fault was not reproduced");
        drop_stream = 0;
        force_valid = 1;
        send(2, 0, 1);
        wait_done();
        if (!status[28] || status[26:16] != 1024) $fatal(1, "Overflow not detected/saturated");
        force_valid = 0;
        send(2, 0, 1);
        send(0, 0, 0, 1); // Reject image mutation while running.
        repeat (100) @(negedge clk);
        send(4, 0, 0);
        repeat (100) @(negedge clk);
        if (status[30] || status[29] || chip_clk || !rst || cpu_en || byte_valid)
            $fatal(1, "Abort did not hold chip reset");
        $display("PASS missing stream, overflow, invalid commands, busy rejection, abort");
        $display("ALL PCB TESTER TESTS PASSED");
        $finish;
    end
endmodule
