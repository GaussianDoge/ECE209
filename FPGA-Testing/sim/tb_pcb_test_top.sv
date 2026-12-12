`timescale 1ns/1ps
// Testbench for pcb_test_top against the Vector_CPU RTL (chip_top). Short
// clock and debounce settings; ends with "PCB TOP TB PASSED" or "FAILED".
// Simulation sources: this file, rtl/pcb_test_top.sv, rtl/vector_pcb_tester.sv,
// rtl/chip_programs.sv
// and the Vector_CPU RTL (scripts/simulate_xsim.ps1 lists the 18 files).
// The tester uses ODDR/IDDR and pcb_test_top an MMCM: link unisims_ver + glbl.
module tb_pcb_test_top #(parameter int PROGRAM = 3);  // 3 = alu5 (default)
    localparam int N = chip_programs::expected_bytes(PROGRAM);  // Full stream.
    localparam int RUN = (PROGRAM >= 6) ? 250 : (PROGRAM >= 4) ? 200 : 60;  // Every byte.
    localparam logic [3:0] N_LEDS = (N > 15) ? 4'd15 : 4'(N);  // LD0-LD3 stop at 15.
    logic sysclk = 0;
    always #4 sysclk = ~sysclk;  // 125 MHz
    logic [1:0] sw = 2'b00;
    logic [3:0] btn = 4'b0000;
    wire chip_clk, rst, load_mode, cpu_en, debug_mode, byte_valid;
    wire [7:0] instruction_byte, chip_data;
    wire chip_valid;
    wire [3:0] led;
    wire l4r, l4g, l4b, l5r, l5g, l5b;
    logic corrupt = 0, drop_stream = 0;
    logic [7:0] returned_data = 0;
    logic returned_valid = 0;
    // Model a PCB/chip round trip, as in vector_pcb_tester_tb (transport
    // delay: at 100 MHz the stream changes every 10 ns).
    always @(chip_data, corrupt)
        returned_data <= #33 chip_data ^ (corrupt ? 8'h01 : 8'h00);
    always @(chip_valid, drop_stream) returned_valid <= #33 chip_valid && !drop_stream;
    supply1 VDD;
    supply0 VSS;

    // BTN0 clocks shortened; BTN2 / BTN3 keep their real 1, 10, 50, 100 MHz.
    pcb_test_top #(
        .PROGRAM(PROGRAM), .PERIOD_SW0_0(16), .PERIOD_SW0_1(24),
        .RUN_CYCLES_SW0_0(RUN), .RUN_CYCLES_SW0_1(RUN),
        .RUN_CYCLES_FAST(RUN), .DEBOUNCE_TICKS(4)
    ) dut (
        .sysclk(sysclk), .sw(sw), .btn(btn),
        .pcb_instr_byte_in(instruction_byte), .pcb_instr_byte_valid(byte_valid),
        .pcb_clk(chip_clk), .pcb_rst(rst), .pcb_load_mode(load_mode),
        .pcb_cpu_en(cpu_en), .pcb_debug_stream_mode(debug_mode),
        .pcb_stream_data_out(returned_data), .pcb_stream_valid_out(returned_valid),
        .led(led), .led4_r(l4r), .led4_g(l4g), .led4_b(l4b),
        .led5_r(l5r), .led5_g(l5g), .led5_b(l5b)
    );
    chip_top #(.IMEM_WORDS(32), .DATA_MEM_BYTES(64)) chip (
        .VDD(VDD), .VSS(VSS), .clk(chip_clk), .rst(rst), .load_mode(load_mode),
        .cpu_en(cpu_en), .debug_stream_mode(debug_mode),
        .instr_byte_in(instruction_byte), .instr_byte_valid(byte_valid),
        .stream_data_out(chip_data), .stream_valid_out(chip_valid)
    );

    int errors = 0;
    task automatic check(input string what, input bit ok);
        if (!ok) begin
            errors++;
            $display("FAIL %s (led=%b LD4 rgb=%b%b%b)", what, led, l4r, l4g, l4b);
        end else $display("ok   %s", what);
    endtask
    task automatic press(input int b);
        btn[b] = 1;
        repeat (40) @(posedge sysclk);
        btn[b] = 0;
        repeat (40) @(posedge sysclk);
    endtask
    task automatic run_test(input bit sw0, input int button = 0);
        sw[0] = sw0;
        press(button);
        wait (l4b === 1'b1);  // Running.
        fork
            wait (l4b === 1'b0);
            begin #5ms; $display("FAIL timeout"); errors++; end
        join_any
        disable fork;
    endtask

    initial begin
        wait (dut.resetn === 1'b1);
        check("chip held in reset at power-up", rst === 1'b1);

        run_test(0);
        check("fast run: PASS (green), all bytes", l4g && !l4r && led == N_LEDS);
        check("debug_stream_mode was on", debug_mode === 1'b1);

        run_test(1);
        check("slow run: PASS, all bytes", l4g && !l4r && led == N_LEDS);

        run_test(0, 2);
        check("BTN2 + SW0=0 run (1 MHz): PASS, all bytes",
              l4g && !l4r && led == N_LEDS && dut.tester.period == 100);
        run_test(1, 2);
        check("BTN2 + SW0=1 run (10 MHz): PASS, all bytes",
              l4g && !l4r && led == N_LEDS && dut.tester.period == 10);
        run_test(0, 3);
        check("BTN3 + SW0=0 run (50 MHz): PASS, all bytes",
              l4g && !l4r && led == N_LEDS && dut.tester.period == 2);
        run_test(1, 3);
        check("BTN3 + SW0=1 run (100 MHz): PASS, all bytes",
              l4g && !l4r && led == N_LEDS && dut.tester.period == 1);

        corrupt = 1;
        run_test(0);
        check("corrupted data: FAIL (red), all bytes", l4r && !l4g && led == N_LEDS);
        corrupt = 0;

        drop_stream = 1;
        run_test(0);
        check("no stream: FAIL (red), 0 bytes", l4r && !l4g && led == 4'd0);
        drop_stream = 0;

        sw[0] = 0;
        press(0);
        wait (load_mode === 1'b1);
        press(1);
        repeat (200) @(posedge sysclk);
        check("stop: LD4 off, chip in reset", !l4r && !l4g && !l4b && rst === 1'b1);

        sw[1] = 1;  // Live view mirrors the returned pins.
        force returned_data = 8'b1010_0110;
        force returned_valid = 1'b1;
        repeat (20) @(posedge sysclk);
        check("live view", led == 4'b0110 && !l4r && l4g && !l4b && l5r && l5g);
        release returned_data;
        release returned_valid;

        if (errors) $display("PCB TOP TB FAILED (%0d)", errors);
        else $display("PCB TOP TB PASSED");
        $finish;
    end
endmodule
