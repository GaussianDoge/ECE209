// pcb_test_top with one fixed chip clock: 100 MHz (100 MHz / 1), running
// mix_all (PROGRAM 6: all 20 instructions, scalar and vector mixed, 172 bytes).
// BTN0, BTN2 and BTN3 all start the same 100 MHz run; SW0 is ignored. BTN1
// stops, SW1 switches the LED view, and the LEDs read as in pcb_test_top.sv:
// LD4 green = PASS (with LD0-LD3 all on), red = FAIL.
// Sources: this file, pcb_test_top.sv, vector_pcb_tester.sv, chip_programs.sv.
// Constraints: PYNQ-Z2_Master.xdc.
module pcb_test_top_100mhz #(
    parameter int DEBOUNCE_TICKS = 1_000_000   // 10 ms
) (
    input  wire        sysclk,
    input  wire  [1:0] sw,
    input  wire  [3:0] btn,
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
    localparam int PERIOD = 1;  // tester clock cycles (10 ns) per chip cycle
    pcb_test_top #(
        .PROGRAM(6),
        .PERIOD_SW0_0(PERIOD), .PERIOD_SW0_1(PERIOD),
        .PERIOD_BTN2_SW0_0(PERIOD), .PERIOD_BTN2_SW0_1(PERIOD),
        .PERIOD_BTN3_SW0_0(PERIOD), .PERIOD_BTN3_SW0_1(PERIOD),
        .RUN_CYCLES_SW0_0(1000), .RUN_CYCLES_SW0_1(1000), .RUN_CYCLES_FAST(1000),
        .DEBOUNCE_TICKS(DEBOUNCE_TICKS)
    ) top (.*);
endmodule
