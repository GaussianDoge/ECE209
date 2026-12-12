// Standalone PYNQ-Z2 tester for the Vector CPU PCB: no processor, SD card or
// scripts. Program the bitstream, then use the buttons, switches and LEDs.
//   BTN0  run the test: reset the chip, load the program (32 words), run it
//         with debug streaming on, and check the returned bytes. Default
//         program (PROGRAM = 3), 5 instructions:
//           addi x1,x0,77; addi x6,x0,50; sub x7,x1,x6; ori x8,x1,50;
//           sltiu x9,x7,48
//         should return 4d 32 1b 7f 01, each followed by 00 00 00 (20 bytes).
//         PROGRAM = 2 is just addi x1,x0,77 (4 bytes: 4d 00 00 00).
//         PROGRAM = 4 / 5 run every scalar / every vector instruction (64 /
//         144 bytes), the same programs as chip_emulator_scalar/vector_top.
//         PROGRAM = 6 (mix_all) runs all 20 instructions, scalar and vector
//         mixed (172 bytes). All programs are in chip_programs.sv.
//   BTN1  stop: abort the test and hold the chip in reset
//   BTN2  run the same test fast: 1 MHz chip clock (SW0 = 0) or 10 MHz (SW0 = 1)
//   BTN3  run the same test faster: 50 MHz (SW0 = 0) or 100 MHz (SW0 = 1).
//         Returned pins are sampled at the chip clock's falling edge; if a
//         fast run fails, sweep the sample point over JTAG
//         (run_pcb_test_jtag.tcl -sweep) to tell timing from a real fault.
//   SW0   chip clock, read when a run button is pressed: BTN0 with SW0 = 0
//         is 100 Hz, with SW0 = 1 it is 1 Hz (1 Hz: reset + load take about
//         2.8 min, then a 40 s run; 200 s for PROGRAM 4 and 5, 250 s for 6)
//   SW1   LED view: 0 = result, 1 = live chip outputs
// Result view: LD4 blue = running, green = PASS, red = FAIL, yellow = setup
//   error. LD0-LD3 = bytes received so far, in binary, stopping at 15 (the
//   5-instruction program returns 20: all four on; the addi program 4: LD2
//   alone; the smoke programs 12: LD3 and LD2; scalar_all, vector_all and
//   mix_all: all four on).
// Live view: LD0-LD3 = stream_data_out[3:0], LD4 red/green/blue =
//   stream_data_out[4]/[5]/[6], LD5 red = stream_data_out[7].
// Both views: LD5 green = stream_valid_out, LD5 blue = chip clock.
// Sources: this file + vector_pcb_tester.sv + chip_programs.sv.
// Constraints: PYNQ-Z2_Master.xdc.
module pcb_test_top #(
    parameter int PROGRAM = 6,                    // 3 = alu5, 2 = addi, 0 = smoke_safe01, 1 = smoke,
                                                  // 4 = scalar_all, 5 = vector_all, 6 = mix_all
    // Chip clock = 100 MHz / period (period >= 1).
    parameter int PERIOD_SW0_0 = 1_000_000,       // BTN0 with SW0 = 0: 100 Hz
    parameter int PERIOD_SW0_1 = 100_000_000,     // BTN0 with SW0 = 1: 1 Hz
    parameter int PERIOD_BTN2_SW0_0 = 100,        // BTN2 with SW0 = 0: 1 MHz
    parameter int PERIOD_BTN2_SW0_1 = 10,         // BTN2 with SW0 = 1: 10 MHz
    parameter int PERIOD_BTN3_SW0_0 = 2,          // BTN3 with SW0 = 0: 50 MHz
    parameter int PERIOD_BTN3_SW0_1 = 1,          // BTN3 with SW0 = 1: 100 MHz
    parameter int RUN_CYCLES_SW0_0 = 1000,
    // Last byte: about run cycle 89 / 179 / 215 for PROGRAM 4 / 5 / 6.
    parameter int RUN_CYCLES_SW0_1 = (PROGRAM >= 6) ? 250 : (PROGRAM >= 4) ? 200 : 40,
    parameter int RUN_CYCLES_FAST = 1000,         // BTN2 and BTN3
    parameter int DEBOUNCE_TICKS = 1_000_000      // 10 ms
) (
    input  wire        sysclk,
    input  wire  [1:0] sw,
    input  wire  [3:0] btn,                       // BTN3 unused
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
    // 125 MHz board clock -> 100 MHz tester clock, as in the JTAG overlay.
    // (125 MHz is too fast: the command register fans out to the whole
    // program image.)
    wire clk, clk_mmcm, clk_fb, locked;
    MMCME2_BASE #(
        .CLKIN1_PERIOD(8.0),
        .CLKFBOUT_MULT_F(8.0),   // 1000 MHz VCO
        .CLKOUT0_DIVIDE_F(10.0)  // 100 MHz
    ) mmcm (
        .CLKIN1(sysclk), .CLKFBIN(clk_fb), .CLKFBOUT(clk_fb), .CLKFBOUTB(),
        .CLKOUT0(clk_mmcm), .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(),
        .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(),
        .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .LOCKED(locked), .PWRDWN(1'b0), .RST(1'b0)
    );
    BUFG bufg (.I(clk_mmcm), .O(clk));

    logic [3:0] por = '0;  // Hold everything in reset until the clock locks.
    always_ff @(posedge clk or negedge locked)
        if (!locked) por <= '0;
        else por <= {por[2:0], 1'b1};
    wire resetn = por[3];

    logic [31:0] cmd;
    wire  [31:0] status;  // [31] ack [30] busy [28] overflow [27] error
                          // [26:16] bytes captured [7:0] read data
    wire clk_level;
    wire [8:0] pins;      // {stream_valid_out, stream_data_out}, synchronized
    vector_pcb_tester tester (
        .clk(clk), .resetn(resetn), .host_cmd(cmd), .host_status(status),
        .pcb_clk(pcb_clk), .pcb_rst(pcb_rst), .pcb_load_mode(pcb_load_mode),
        .pcb_cpu_en(pcb_cpu_en), .pcb_debug_stream_mode(pcb_debug_stream_mode),
        .pcb_instr_byte_in(pcb_instr_byte_in),
        .pcb_instr_byte_valid(pcb_instr_byte_valid),
        .pcb_stream_data_out(pcb_stream_data_out),
        .pcb_stream_valid_out(pcb_stream_valid_out),
        .clk_level(clk_level), .returned_pins(pins)
    );

    // Program image (little-endian words, the rest of the 32 words zero) and
    // the bytes the chip should stream back: each register write as 4 bytes.
    // Programs 0-3 keep bit 0 == bit 1 in every byte (safe with an
    // instr_byte_in[0]/[1] short); programs 2-5 keep returned bit 7 clear.
    localparam logic [1023:0] IMAGE = chip_programs::image(PROGRAM);
    localparam logic [8*chip_programs::MAX_EXPECTED_BYTES-1:0] EXPECTED =
        chip_programs::expected(PROGRAM);
    localparam int EXPECTED_BYTES = chip_programs::expected_bytes(PROGRAM);
    localparam logic [7:0] LAST_SETUP = 132;  // abort, 128 writes, 3 configs, start

    // Setup command for step s: {opcode, address, payload} (see README).
    // speed: {button, SW0}: 0/1 = BTN0, 2/3 = BTN2, 4/5 = BTN3.
    function automatic logic [30:0] setup_cmd(input logic [7:0] s, input logic [2:0] speed);
        logic [31:0] period;
        logic [15:0] cycles;
        logic [6:0] b;
        cycles = 16'(RUN_CYCLES_FAST);
        case (speed)
            3'd1: begin period = 32'(PERIOD_SW0_1); cycles = 16'(RUN_CYCLES_SW0_1); end
            3'd2: period = 32'(PERIOD_BTN2_SW0_0);
            3'd3: period = 32'(PERIOD_BTN2_SW0_1);
            3'd4: period = 32'(PERIOD_BTN3_SW0_0);
            3'd5: period = 32'(PERIOD_BTN3_SW0_1);
            default: begin period = 32'(PERIOD_SW0_0); cycles = 16'(RUN_CYCLES_SW0_0); end
        endcase
        b = 7'(s - 8'd1);
        if (s == 0) return {3'd4, 12'd0, 16'd0};                       // abort
        if (s <= 128)                                                   // write byte b
            return {3'd0, 5'd0, b, 8'd0, IMAGE[{b, 3'b000} +: 8]};
        if (s == 129) return {3'd1, 12'd4, period[15:0]};
        if (s == 130) return {3'd1, 12'd6, period[31:16]};
        if (s == 131) return {3'd1, 12'd1, cycles};
        return {3'd2, 12'd0, 16'd1};                                    // start, debug on
    endfunction

    // Synchronize the buttons and switches; debounce buttons. (The tester
    // synchronizes the returned chip pins.)
    (* ASYNC_REG = "TRUE" *) logic [3:0] btn_meta = '0, btn_sync = '0;
    (* ASYNC_REG = "TRUE" *) logic [1:0] sw_meta = '0, sw_sync = '0;
    logic [3:0] btn_stable = '0, btn_prev = '0;
    logic [$clog2(DEBOUNCE_TICKS + 1)-1:0] debounce = '0;
    always_ff @(posedge clk) begin
        btn_meta <= btn;
        btn_sync <= btn_meta;
        sw_meta <= sw;
        sw_sync <= sw_meta;
        // Accept a button change only after it holds for DEBOUNCE_TICKS.
        if (btn_sync == btn_stable) debounce <= '0;
        else if (debounce == DEBOUNCE_TICKS - 1) begin
            btn_stable <= btn_sync;
            debounce <= '0;
        end else debounce <= debounce + 1'b1;
        btn_prev <= btn_stable;
    end
    wire start_press = btn_stable[0] && !btn_prev[0];
    wire stop_press = btn_stable[1] && !btn_prev[1];
    wire fast_press = btn_stable[2] && !btn_prev[2];
    wire faster_press = btn_stable[3] && !btn_prev[3];

    typedef enum logic [2:0] {IDLE, SETUP, SETUP_ACK, RUNNING, READ, READ_ACK,
                              ABORT_ACK} state_t;
    typedef enum logic [2:0] {R_NONE, R_BUSY, R_PASS, R_FAIL, R_ERROR} result_t;
    state_t state;
    result_t result;
    logic [7:0] step;
    logic [2:0] speed;
    logic mismatch, overflow, stop_pending;
    logic [10:0] count;
    logic [7:0] rd;
    wire acked = status[31] == cmd[31];
    wire [7:0] expected_byte = EXPECTED[{rd, 3'b000} +: 8];

    always_ff @(posedge clk) begin
        if (!resetn) begin
            state <= IDLE; result <= R_NONE; cmd <= '0; step <= '0;
            speed <= '0; mismatch <= 0; overflow <= 0; stop_pending <= 0;
            count <= '0; rd <= '0;
        end else begin
            if (stop_press) stop_pending <= 1;
            // Stop between commands, never while one awaits its acknowledgement.
            if (stop_pending && state != SETUP_ACK && state != READ_ACK
                    && state != ABORT_ACK) begin
                cmd <= {~cmd[31], 3'd4, 12'd0, 16'd0};
                stop_pending <= 0;
                result <= R_NONE;
                state <= ABORT_ACK;
            end else case (state)
                IDLE: if (start_press || fast_press || faster_press) begin
                    step <= '0;
                    speed <= {faster_press, fast_press && !faster_press, sw_sync[0]};
                    count <= '0;
                    result <= R_BUSY;
                    state <= SETUP;
                end
                SETUP: begin
                    cmd <= {~cmd[31], setup_cmd(step, speed)};
                    state <= SETUP_ACK;
                end
                SETUP_ACK: if (acked) begin
                    if (status[27]) begin
                        result <= R_ERROR;
                        state <= IDLE;
                    end else if (step == LAST_SETUP) state <= RUNNING;
                    else begin
                        step <= step + 1'b1;
                        state <= SETUP;
                    end
                end
                RUNNING: if (!status[30]) begin  // Run finished.
                    count <= status[26:16];
                    overflow <= status[28];
                    mismatch <= 0;
                    rd <= '0;
                    state <= READ;
                end
                READ: begin
                    if ({3'd0, rd} == count || rd == EXPECTED_BYTES) begin
                        result <= (count == EXPECTED_BYTES && !mismatch && !overflow)
                                  ? R_PASS : R_FAIL;
                        state <= IDLE;
                    end else begin
                        cmd <= {~cmd[31], 3'd3, 4'd0, rd, 16'd0};
                        state <= READ_ACK;
                    end
                end
                READ_ACK: if (acked) begin
                    if (status[7:0] != expected_byte) mismatch <= 1;
                    rd <= rd + 1'b1;
                    state <= READ;
                end
                ABORT_ACK: if (acked) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end

    wire live = sw_sync[1];
    wire [10:0] shown = (state == RUNNING) ? status[26:16] : count;
    assign led = live ? pins[3:0] : ((shown > 15) ? 4'hF : shown[3:0]);
    assign led4_r = live ? pins[4] : (result == R_FAIL || result == R_ERROR);
    assign led4_g = live ? pins[5] : (result == R_PASS || result == R_ERROR);
    assign led4_b = live ? pins[6] : (result == R_BUSY);
    assign led5_r = live && pins[7];
    assign led5_g = pins[8];
    assign led5_b = clk_level;
endmodule
