// Hardware testbench for an EXTERNAL Vector_CPU. All logic uses clk (100 MHz
// in both the JTAG overlay and pcb_test_top).
// AXI GPIO mailbox, same clock domain: host_cmd is output channel 1;
// host_status is input channel 2. See README for the command protocol.
//
// Chip clock: one chip cycle lasts `period` clk cycles (opcode 1, addresses
// 4 and 6). At 100 MHz: period 1 = 100 MHz, 2 = 50 MHz, 10 = 10 MHz,
// 100 = 1 MHz, 100_000_000 = 1 Hz. Every output pin comes from an ODDR, so
// the clock is drawn in half clk cycles (5 ns): it stays 50% duty even at
// period 1 or an odd period, and all pins share the same one-cycle delay.
// Each chip cycle starts at a falling edge, where the chip inputs change (the
// sequence copies Vector_CPU/core_tb_short.sv), and rises halfway through.
//
// Returned pins go into IDDRs (sampled on both clk edges, 5 ns apart), then
// two more registers. Each chip cycle is sampled once, `sample_delay` half
// clk cycles after its rising edge at the FPGA pins (opcode 1, address 5:
// 1..2 x period; 0 = default = period, i.e. at the falling edge). At fast
// clocks the round trip (FPGA output, PCB, chip clock-to-output, FPGA input)
// is a large part of a cycle, so sweep it (run_pcb_test_jtag.tcl -sweep).
module vector_pcb_tester #(
    parameter int IMEM_WORDS = 32,
    parameter int CAPTURE_BYTES = 1024
) (
    input wire clk,
    input wire resetn,
    input wire [31:0] host_cmd,
    output wire [31:0] host_status,
    output wire pcb_clk,
    output wire pcb_rst,
    output wire pcb_load_mode,
    output wire pcb_cpu_en,
    output wire pcb_debug_stream_mode,
    output wire [7:0] pcb_instr_byte_in,
    output wire pcb_instr_byte_valid,
    input wire [7:0] pcb_stream_data_out,
    input wire pcb_stream_valid_out,
    // For status LEDs. The pcb_* pins themselves can't feed other logic: the
    // outputs come straight from ODDRs and the inputs go straight to IDDRs.
    output wire clk_level,            // chip clock, first half of this clk cycle
    output wire [8:0] returned_pins   // {stream_valid_out, stream_data_out}, synchronized
);
    localparam int IMAGE_BYTES = IMEM_WORDS * 4;
    localparam int IMAGE_AW = $clog2(IMAGE_BYTES);
    localparam int CAPTURE_AW = $clog2(CAPTURE_BYTES);
    // clk cycles from a sample strobe to its synchronized sample: ODDR (pins
    // show this cycle's values one cycle later), IDDR, then two registers.
    localparam int SAMPLE_LATENCY = 4;
    typedef enum logic [3:0] {IDLE, RESET_CHIP, PRE_LOAD, ENTER_LOAD, LOAD, GAP, FLUSH, RUN,
                              DRAIN, FINISH} state_t;
    state_t state;
    logic [7:0] image [0:IMAGE_BYTES-1];
    logic [IMAGE_BYTES-1:0] image_written;
    logic [7:0] captured [0:CAPTURE_BYTES-1];
    logic [31:0] period, tick;
    logic [15:0] sample_delay;
    logic [15:0] run_cycles, run_count;
    logic [15:0] byte_index;
    logic [15:0] load_bytes;  // Bytes sent to the chip per run (whole words).
    logic [2:0] reset_count;
    logic ack, busy, done, overflow, command_error;
    logic capture_raw;  // Diagnostic: capture data every cycle, ignoring valid.
    logic [10:0] capture_count;
    logic [7:0] read_data;
    // Chip inputs for this clk cycle; they reach the pins one cycle later.
    logic chip_clk_idle, chip_rst, chip_load_mode, chip_cpu_en, chip_debug, chip_byte_valid;
    logic [7:0] chip_byte;
    logic clk_running;  // Chip clock toggling: RESET_CHIP through RUN.
    logic cap_prev;     // The previous chip cycle is captured.
    logic [SAMPLE_LATENCY-1:0] strobe_pipe;
    wire request = host_cmd[31] != ack;
    wire [2:0] opcode = host_cmd[30:28];
    wire [11:0] address = host_cmd[27:16];
    wire [15:0] payload = host_cmd[15:0];
    assign host_status = {ack, busy, done, overflow, command_error,
                          capture_count, 8'h02, read_data};

    // ---------------- Timing derived from period and sample_delay ----------------
    // Both change only while idle; these settle two cycles later, long before
    // a start command can follow.
    logic [31:0] last_tick, rise_d1, rise_d2, sample_tick;
    logic [32:0] two_periods, sample_sum;
    logic sample_half, sample_wraps, timing_ok;
    wire [32:0] delay_eff = (sample_delay == 0) ? {1'b0, period} : {17'd0, sample_delay};
    always_ff @(posedge clk) begin
        last_tick <= period - 1;
        rise_d1 <= 32'(({1'b0, period} + 33'd1) >> 1);  // first half high when 2t >= period
        rise_d2 <= period >> 1;                          // second half high when 2t+1 >= period
        two_periods <= {period, 1'b0};
        sample_sum <= {1'b0, period} + delay_eff;        // in half clk cycles from the fall
        timing_ok <= period != 0 && delay_eff <= {period, 1'b0};
        // A sample at or past the next falling edge lands in the next chip
        // cycle; it still belongs to (and is gated by) the cycle that rose.
        sample_wraps <= sample_sum >= two_periods;
        {sample_tick, sample_half} <= (sample_sum >= two_periods) ? sample_sum - two_periods
                                                                    : sample_sum;
    end

    wire fall = busy && tick == last_tick;  // The chip cycle ends: falling edge.
    wire ck1 = clk_running ? (tick >= rise_d1) : chip_clk_idle;
    wire ck2 = clk_running ? (tick >= rise_d2) : chip_clk_idle;
    wire cap_now = clk_running && (state == RUN || capture_raw);
    wire strobe = busy && tick == sample_tick && (sample_wraps ? cap_prev : cap_now);
    assign clk_level = ck1;

    // ---------------- Pins ----------------
    wire [13:0] tx_d1 = {ck1, chip_rst, chip_load_mode, chip_cpu_en, chip_debug,
                         chip_byte_valid, chip_byte};
    wire [13:0] tx_d2 = {ck2, chip_rst, chip_load_mode, chip_cpu_en, chip_debug,
                         chip_byte_valid, chip_byte};
    wire [13:0] tx_q;
    for (genvar i = 0; i < 14; i++) begin : g_tx
        // D1 drives the first half of the next clk cycle, D2 the second half.
        ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(i == 12 ? 1'b1 : 1'b0), .SRTYPE("SYNC")) oddr (
            .Q(tx_q[i]), .C(clk), .CE(1'b1), .D1(tx_d1[i]), .D2(tx_d2[i]), .R(1'b0), .S(1'b0)
        );
    end
    assign {pcb_clk, pcb_rst, pcb_load_mode, pcb_cpu_en, pcb_debug_stream_mode,
            pcb_instr_byte_valid, pcb_instr_byte_in} = tx_q;

    wire [8:0] rx_pins = {pcb_stream_valid_out, pcb_stream_data_out};
    wire [8:0] rx_rise, rx_fall;  // Sampled at a rising clk edge and the falling edge after it.
    (* ASYNC_REG = "TRUE" *) logic [8:0] rx1_rise, rx1_fall, rx2_rise, rx2_fall;
    for (genvar i = 0; i < 9; i++) begin : g_rx
        IDDR #(.DDR_CLK_EDGE("SAME_EDGE_PIPELINED"), .SRTYPE("SYNC")) iddr (
            .Q1(rx_rise[i]), .Q2(rx_fall[i]), .C(clk), .CE(1'b1), .D(rx_pins[i]),
            .R(1'b0), .S(1'b0)
        );
    end
    always_ff @(posedge clk) begin
        rx1_rise <= rx_rise;
        rx1_fall <= rx_fall;
        rx2_rise <= rx1_rise;
        rx2_fall <= rx1_fall;
    end
    wire [8:0] sample = sample_half ? rx2_fall : rx2_rise;
    assign returned_pins = rx2_rise;

    // ---------------- Sequencer and mailbox ----------------
    always_ff @(posedge clk) begin
        if (!resetn) begin
            state <= IDLE;
            ack <= 0; busy <= 0; done <= 0; overflow <= 0;
            command_error <= 0; capture_count <= 0; read_data <= 0;
            image_written <= '0; capture_raw <= 0;
            period <= 1000; sample_delay <= 0; run_cycles <= 4096; load_bytes <= IMAGE_BYTES;
            tick <= 0; run_count <= 0; byte_index <= 0; reset_count <= 0;
            clk_running <= 0; cap_prev <= 0; strobe_pipe <= '0;
            chip_clk_idle <= 0; chip_rst <= 1; chip_load_mode <= 0;
            chip_cpu_en <= 0; chip_debug <= 0;
            chip_byte <= 0; chip_byte_valid <= 0;
        end else begin
            // One sample per captured chip cycle. Returned data and valid
            // must be settled at the sample point.
            strobe_pipe <= {strobe_pipe[SAMPLE_LATENCY-2:0], strobe};
            if (strobe_pipe[SAMPLE_LATENCY-1] && (sample[8] || capture_raw)) begin
                if (int'(capture_count) < CAPTURE_BYTES) begin
                    captured[capture_count[CAPTURE_AW-1:0]] <= sample[7:0];
                    capture_count <= capture_count + 1'b1;
                end else overflow <= 1;
            end
            if (busy) begin
                tick <= fall ? '0 : tick + 1'b1;
                if (state == FINISH) begin
                    // Let the last samples through the pipeline, then report.
                    if (reset_count == 3'(SAMPLE_LATENCY)) begin
                        busy <= 0;
                        done <= 1;
                        state <= IDLE;
                    end else reset_count <= reset_count + 1'b1;
                end
                if (fall) begin
                    cap_prev <= cap_now;
                    // Change chip inputs on falling edges, away from sampling.
                    // The sequence copies Vector_CPU/core_tb_short.sv edge for
                    // edge (apply_reset, load_test_program, load_instruction),
                    // including its cpu_en = !rst && !load_mode.
                    case (state)
                        RESET_CHIP: begin
                            // rst high for 4 rising edges, then released
                            // with load_mode still low.
                            if (reset_count == 3) begin
                                chip_rst <= 0;
                                chip_cpu_en <= 1;
                                reset_count <= 0;
                                state <= PRE_LOAD;
                            end else reset_count <= reset_count + 1'b1;
                        end
                        PRE_LOAD: begin
                            // Two rising edges out of reset before load_mode
                            // rises (apply_reset's last negedge, then
                            // load_test_program's first).
                            if (reset_count == 1) begin
                                chip_load_mode <= 1;
                                chip_cpu_en <= 0;
                                state <= ENTER_LOAD;
                            end else reset_count <= reset_count + 1'b1;
                        end
                        ENTER_LOAD: begin
                            // First load-mode rising edge initializes loader.
                            chip_byte <= image[0];
                            chip_byte_valid <= 1;
                            byte_index <= 0;
                            state <= LOAD;
                        end
                        LOAD: begin
                            if (byte_index[1:0] == 2'd3) begin
                                // Word done: one rising edge with valid low,
                                // as at the end of load_instruction.
                                chip_byte_valid <= 0;
                                chip_byte <= 0;
                                reset_count <= 0;
                                state <= (byte_index == load_bytes - 1) ? FLUSH : GAP;
                            end else begin
                                byte_index <= byte_index + 1'b1;
                                chip_byte <= image[IMAGE_AW'(byte_index + 16'd1)];
                            end
                        end
                        GAP: begin
                            byte_index <= byte_index + 1'b1;
                            chip_byte <= image[IMAGE_AW'(byte_index + 16'd1)];
                            chip_byte_valid <= 1;
                            state <= LOAD;
                        end
                        FLUSH: begin
                            // The last word's idle edge commits its write;
                            // load_test_program adds one more idle edge
                            // before dropping load_mode.
                            if (reset_count == 1) begin
                                chip_load_mode <= 0;
                                chip_cpu_en <= 1;
                                run_count <= 0;
                                state <= RUN;
                            end else reset_count <= reset_count + 1'b1;
                        end
                        RUN: begin
                            if (run_count == run_cycles - 1) begin
                                // Stop with the clock low and the CPU disabled.
                                chip_cpu_en <= 0;
                                clk_running <= 0;
                                state <= DRAIN;
                            end else run_count <= run_count + 1'b1;
                        end
                        DRAIN: begin
                            // One more chip cycle, clock stopped, for a sample
                            // that lands after the last falling edge.
                            reset_count <= 0;
                            state <= FINISH;
                        end
                        FINISH: ;
                        default: state <= IDLE;
                    endcase
                end
            end
            // Commands share the AXI GPIO clock; no cross-domain mailbox.
            // ABORT has priority over normal execution and asserts chip reset.
            if (request) begin
                ack <= host_cmd[31];
                command_error <= 0;
                if (opcode == 4) begin
                    busy <= 0; done <= 0; state <= IDLE; tick <= 0;
                    clk_running <= 0; cap_prev <= 0; strobe_pipe <= '0;
                    chip_clk_idle <= 0; chip_rst <= 1; chip_cpu_en <= 0;
                    chip_load_mode <= 0; chip_byte_valid <= 0;
                    chip_byte <= 0;
                end else if (opcode == 5) begin
                    // Live peek, allowed while busy: 0 = returned data pins,
                    // 1 = {clk, rst, load, cpu_en, debug, byte_valid, 0, stream_valid}.
                    if (address == 0) read_data <= rx2_rise[7:0];
                    else if (address == 1)
                        read_data <= {ck1, chip_rst, chip_load_mode, chip_cpu_en,
                                      chip_debug, chip_byte_valid, 1'b0, rx2_rise[8]};
                    else command_error <= 1;
                end else if (busy) command_error <= 1;
                else case (opcode)
                    0: begin
                        if (int'(address) < IMAGE_BYTES) begin
                            image[address[IMAGE_AW-1:0]] <= payload[7:0];
                            image_written[address[IMAGE_AW-1:0]] <= 1;
                        end
                        else command_error <= 1;
                    end
                    1: begin
                        // Address 4 sets the chip clock period in clk cycles
                        // (clearing bits 31:16); address 6 then optionally sets
                        // bits 31:16. Addresses 0 and 2 are the older form, a
                        // half period (period = 2 x half period): 0 sets it
                        // (clearing the high half), 2 sets its bits 31:16.
                        if (address == 4) period <= {16'd0, payload};
                        else if (address == 6) period[31:16] <= payload;
                        else if (address == 0 && payload != 0) period <= {15'd0, payload, 1'b0};
                        else if (address == 2 && !payload[15]) period[31:17] <= payload[14:0];
                        // Address 5: sample point, half clk cycles after the
                        // chip clock's rising edge; 0 = at its falling edge.
                        else if (address == 5) sample_delay <= payload;
                        // Address 3: load only the first N words (unloaded chip
                        // IMEM words keep their previous contents).
                        else if (address == 3 && payload >= 1 && int'(payload) <= IMEM_WORDS)
                            load_bytes <= {payload[13:0], 2'b00};
                        else if (address == 1 && payload != 0) run_cycles <= payload;
                        else command_error <= 1;
                    end
                    2: begin
                        // Needs a full image, period >= 1 and a sample point
                        // within 1..2 x period.
                        if (!(&image_written) || !timing_ok) command_error <= 1;
                        else begin
                            busy <= 1; done <= 0; overflow <= 0;
                            capture_count <= 0; read_data <= 0;
                            tick <= 0; reset_count <= 0; state <= RESET_CHIP;
                            clk_running <= 1; cap_prev <= 0;
                            chip_clk_idle <= 0; chip_rst <= 1; chip_load_mode <= 0;
                            chip_cpu_en <= 0; chip_byte_valid <= 0;
                            chip_byte <= 0;
                            chip_debug <= payload[0];
                            capture_raw <= payload[1];
                        end
                    end
                    3: begin
                        if (address < {1'b0, capture_count}) read_data <= captured[address[CAPTURE_AW-1:0]];
                        else begin read_data <= 0; command_error <= 1; end
                    end
                    6: begin
                        // Port test, idle only: 0 = instr_byte_in, 1 = {debug,
                        // cpu_en, load_mode, rst, clk, instr_byte_valid}.
                        if (address == 0) chip_byte <= payload[7:0];
                        else if (address == 1)
                            {chip_debug, chip_cpu_en, chip_load_mode,
                             chip_rst, chip_clk_idle, chip_byte_valid} <= payload[5:0];
                        else command_error <= 1;
                    end
                    default: command_error <= 1;
                endcase
            end
        end
    end
endmodule
