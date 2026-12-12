// pcb_test_top with one fixed chip clock: 30 MHz, as near as the 100 MHz
// tester clock allows: 100 MHz / 3 = 33.33 MHz (30 ns; the period must be a
// whole number of 10 ns cycles, and 100 / 30 = 3.33; period 4 would be 25 MHz).
// The tester draws the clock in 5 ns half steps, so it stays 50% duty: 15 ns
// high, 15 ns low.
// Runs mix_all (PROGRAM 6: all 20 instructions, scalar and vector mixed,
// 172 bytes).
//   BTN2  run: reset the chip, load mix_all, run it at 33.33 MHz, check the bytes
//   BTN1  reset: abort the run and hold the chip in reset (LD4 goes off)
//   BTN0, BTN3 do nothing; SW0 is ignored.
//   SW1   LED view: 0 = result, 1 = live chip outputs
// Result view: LD4 blue = running, green = PASS (with LD0-LD3 all on),
// red = FAIL. The LEDs read as in pcb_test_top.sv.
// Sources: this file, pcb_test_top.sv, vector_pcb_tester.sv, chip_programs.sv.
// Constraints: PYNQ-Z2_Master.xdc.
module pcb_test_top_30mhz #(
    parameter int DEBOUNCE_TICKS = 1_000_000   // 10 ms
) (
    input  wire        sysclk,
    input  wire  [1:0] sw,
    input  wire  [3:0] btn,                    // only BTN1 and BTN2 are used
    output wire  [7:0] pcb_instr_byte_in,
    output wire        pcb_instr_byte_valid,
    output wire        pcb_clk,
    output wire        pcb_rst,
    output wire        pcb_load_mode,
    output wire        pcb_cpu_en,
    output wire        pcb_debug_stream_mode,
    input  wire  [7:0] pcb_stream_data_out,
    input  wire        pcb_stream_valid_out,
    output wire  [3:0] led,
    output wire        led4_r, led4_g, led4_b,
    output wire        led5_r, led5_g, led5_b
);
    localparam int PERIOD = 3;  // tester clock cycles (10 ns) per chip cycle
    // pcb_test_top: BTN1 = stop, BTN2 = run at PERIOD_BTN2_*. BTN0 and BTN3
    // are tied off.
    wire [3:0] run_reset_btn = {1'b0, btn[2], btn[1], 1'b0};
    pcb_test_top #(
        .PROGRAM(6),
        .PERIOD_BTN2_SW0_0(PERIOD), .PERIOD_BTN2_SW0_1(PERIOD),
        .RUN_CYCLES_FAST(1000),
        .DEBOUNCE_TICKS(DEBOUNCE_TICKS)
    ) top (.btn(run_reset_btn), .*);
endmodule
