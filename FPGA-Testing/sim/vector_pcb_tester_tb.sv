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
    wire [7:0] returned_data;
    wire returned_valid;
    // Model nonzero PCB/chip return delay; capture must not sample on launch.
    assign #35 returned_data = chip_data ^ (corrupt ? 8'h01 : 8'h00);
    assign #35 returned_valid = force_valid || (chip_valid && !drop_stream);
    supply1 VDD;
    supply0 VSS;
    vector_pcb_tester tester (
        .clk(clk), .resetn(resetn), .host_cmd(command), .host_status(status),
        .pcb_clk(chip_clk), .pcb_rst(rst), .pcb_load_mode(load_mode),
        .pcb_cpu_en(cpu_en), .pcb_debug_stream_mode(debug_mode),
        .pcb_instr_byte_in(instruction_byte), .pcb_instr_byte_valid(byte_valid),
        .pcb_stream_data_out(returned_data), .pcb_stream_valid_out(returned_valid)
    );
    chip_top #(.IMEM_WORDS(32), .DATA_MEM_BYTES(64)) chip (
        .VDD(VDD), .VSS(VSS), .clk(chip_clk), .rst(rst), .load_mode(load_mode),
        .cpu_en(cpu_en), .debug_stream_mode(debug_mode),
        .instr_byte_in(instruction_byte), .instr_byte_valid(byte_valid),
        .stream_data_out(chip_data), .stream_valid_out(chip_valid)
    );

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

    task automatic run_case(input string name, input int expected_count,
                            input bit debug_enabled = 1,
                            input bit expect_match = 1);
        logic [7:0] program_bytes [0:127];
        logic [7:0] expected_bytes [0:155];
        int count, mismatches;
        $readmemh({"FPGA-Testing/vectors/", name, ".program.mem"}, program_bytes);
        $readmemh({"FPGA-Testing/vectors/", name, ".expected.mem"}, expected_bytes, 0, expected_count-1);
        send(4, 0, 0);
        for (int i = 0; i < 128; i++) send(0, i, int'(program_bytes[i]));
        send(1, 0, 20);  // 2.5 MHz chip clock for simulation, 100 ns aperture.
        send(1, 1, 4096);
        send(2, 0, int'(debug_enabled));
        wait_done();
        count = int'(status[26:16]);
        if (status[28]) $fatal(1, "Unexpected overflow");
        if (count != (debug_enabled ? expected_count : 0))
            $fatal(1, "%s got %0d bytes, expected %0d", name, count, debug_enabled ? expected_count : 0);
        mismatches = 0;
        for (int i = 0; i < count; i++) begin
            send(3, i, 0);
            if (status[7:0] !== expected_bytes[i]) mismatches++;
        end
        if (expect_match && mismatches != 0) $fatal(1, "%s: %0d mismatched bytes", name, mismatches);
        if (!expect_match && mismatches == 0) $fatal(1, "Fault injection was not detected");
        $display("PASS %s debug=%b match=%b captured=%0d", name, debug_enabled, expect_match, count);
    endtask

    initial begin
        repeat (4) @(negedge clk);
        resetn = 1;
        @(negedge clk);
        if (rst !== 1 || chip_clk !== 0 || cpu_en !== 0) $fatal(1, "Unsafe initial state");
        send(1, 0, 7, 1);  // Divider below minimum.
        send(1, 1, 0, 1);  // Empty run.
        send(0, 128, 0, 1);
        send(3, 0, 0, 1);  // No capture exists yet.
        send(2, 0, 1, 1);  // Reject incomplete image after fabric reset.
        run_case("smoke", 12);
        run_case("short1", 148);
        run_case("short2", 148);
        run_case("short2_readback", 156);
        run_case("short2_readback", 156);  // Reset/reload/repeat.
        run_case("short2", 148, 0);        // Stream suppression only.
        corrupt = 1;
        run_case("smoke", 12, 1, 0);
        corrupt = 0;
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
