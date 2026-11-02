// Hardware testbench for an EXTERNAL Vector_CPU. All logic uses clk (100 MHz).
// AXI GPIO mailbox, same clock domain: host_cmd is output channel 1;
// host_status is input channel 2. See README for the command protocol.
module vector_pcb_tester #(
    parameter int IMEM_WORDS = 32,
    parameter int CAPTURE_BYTES = 1024
) (
    input wire clk,
    input wire resetn,
    input wire [31:0] host_cmd,
    output wire [31:0] host_status,
    output logic pcb_clk,
    output logic pcb_rst,
    output logic pcb_load_mode,
    output logic pcb_cpu_en,
    output logic pcb_debug_stream_mode,
    output logic [7:0] pcb_instr_byte_in,
    output logic pcb_instr_byte_valid,
    input wire [7:0] pcb_stream_data_out,
    input wire pcb_stream_valid_out
);
    localparam int IMAGE_BYTES = IMEM_WORDS * 4;
    localparam int IMAGE_AW = $clog2(IMAGE_BYTES);
    localparam int CAPTURE_AW = $clog2(CAPTURE_BYTES);
    typedef enum logic [2:0] {IDLE, RESET_CHIP, ENTER_LOAD, LOAD, FLUSH, RUN} state_t;
    state_t state;
    logic [7:0] image [0:IMAGE_BYTES-1];
    logic [IMAGE_BYTES-1:0] image_written;
    logic [7:0] captured [0:CAPTURE_BYTES-1];
    logic [15:0] half_period, run_cycles, tick, run_count;
    logic [15:0] byte_index;
    logic [2:0] reset_count;
    logic ack, busy, done, overflow, command_error;
    logic [10:0] capture_count;
    logic [7:0] read_data;
    // Matched pipelines; sample the bus only in the settled part of each cycle.
    (* ASYNC_REG = "TRUE" *) logic [8:0] rx_meta, rx_sync;
    wire request = host_cmd[31] != ack;
    wire [2:0] opcode = host_cmd[30:28];
    wire [11:0] address = host_cmd[27:16];
    wire [15:0] payload = host_cmd[15:0];
    assign host_status = {ack, busy, done, overflow, command_error,
                          capture_count, 8'h01, read_data};

    always_ff @(posedge clk) begin
        if (!resetn) begin
            rx_meta <= '0;
            rx_sync <= '0;
        end else begin
            rx_meta <= {pcb_stream_valid_out, pcb_stream_data_out};
            rx_sync <= rx_meta;
        end
    end

    always_ff @(posedge clk) begin
        if (!resetn) begin
            state <= IDLE;
            ack <= 0; busy <= 0; done <= 0; overflow <= 0;
            command_error <= 0; capture_count <= 0; read_data <= 0;
            image_written <= '0;
            half_period <= 500; run_cycles <= 4096;
            tick <= 0; run_count <= 0; byte_index <= 0; reset_count <= 0;
            pcb_clk <= 0; pcb_rst <= 1; pcb_load_mode <= 0;
            pcb_cpu_en <= 0; pcb_debug_stream_mode <= 0;
            pcb_instr_byte_in <= 0; pcb_instr_byte_valid <= 0;
        end else begin
            if (busy) begin
                tick <= tick + 1'b1;
                // Sample once per chip cycle, halfway through the high phase.
                // Returned data and valid must settle before this aperture.
                if (state == RUN && pcb_clk && tick == (half_period >> 1) - 1) begin
                    if (rx_sync[8]) begin
                        if (int'(capture_count) < CAPTURE_BYTES) begin
                            captured[capture_count[CAPTURE_AW-1:0]] <= rx_sync[7:0];
                            capture_count <= capture_count + 1'b1;
                        end else overflow <= 1;
                    end
                end
                if (tick == half_period - 1) begin
                    tick <= 0;
                    pcb_clk <= ~pcb_clk;
                    // Change chip inputs on falling edges, away from sampling.
                    if (pcb_clk) begin
                        case (state)
                            RESET_CHIP: begin
                                if (reset_count == 3) begin
                                    pcb_rst <= 0;
                                    pcb_load_mode <= 1;
                                    state <= ENTER_LOAD;
                                end else reset_count <= reset_count + 1'b1;
                            end
                            ENTER_LOAD: begin
                                // First load-mode rising edge initializes loader.
                                pcb_instr_byte_in <= image[0];
                                pcb_instr_byte_valid <= 1;
                                byte_index <= 0;
                                state <= LOAD;
                            end
                            LOAD: begin
                                if (int'(byte_index) == IMAGE_BYTES - 1) begin
                                    pcb_instr_byte_valid <= 0;
                                    pcb_instr_byte_in <= 0;
                                    state <= FLUSH;
                                end else begin
                                    byte_index <= byte_index + 1'b1;
                                    pcb_instr_byte_in <= image[IMAGE_AW'(byte_index + 16'd1)];
                                end
                            end
                            FLUSH: begin
                                // One additional rising edge commits final word.
                                pcb_load_mode <= 0;
                                pcb_cpu_en <= 1;
                                run_count <= 0;
                                state <= RUN;
                            end
                            RUN: begin
                                if (run_count == run_cycles - 1) begin
                                    pcb_cpu_en <= 0;
                                    busy <= 0;
                                    done <= 1;
                                    state <= IDLE;
                                end else run_count <= run_count + 1'b1;
                            end
                            default: state <= IDLE;
                        endcase
                    end
                end
            end
            // Commands share the AXI GPIO clock; no cross-domain mailbox.
            // ABORT has priority over normal execution and asserts chip reset.
            if (request) begin
                ack <= host_cmd[31];
                command_error <= 0;
                if (opcode == 4) begin
                    busy <= 0; done <= 0; state <= IDLE; tick <= 0;
                    pcb_clk <= 0; pcb_rst <= 1; pcb_cpu_en <= 0;
                    pcb_load_mode <= 0; pcb_instr_byte_valid <= 0;
                    pcb_instr_byte_in <= 0;
                end else if (opcode == 5) begin
                    // Live peek, allowed while busy: 0 = returned data pins,
                    // 1 = {clk, rst, load, cpu_en, debug, byte_valid, 0, stream_valid}.
                    if (address == 0) read_data <= rx_sync[7:0];
                    else if (address == 1)
                        read_data <= {pcb_clk, pcb_rst, pcb_load_mode, pcb_cpu_en,
                                      pcb_debug_stream_mode, pcb_instr_byte_valid,
                                      1'b0, rx_sync[8]};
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
                        if (address == 0 && payload >= 8) half_period <= payload;
                        else if (address == 1 && payload != 0) run_cycles <= payload;
                        else command_error <= 1;
                    end
                    2: begin
                        if (!(&image_written)) command_error <= 1;
                        else begin
                            busy <= 1; done <= 0; overflow <= 0;
                            capture_count <= 0; read_data <= 0;
                            tick <= 0; reset_count <= 0; state <= RESET_CHIP;
                            pcb_clk <= 0; pcb_rst <= 1; pcb_load_mode <= 0;
                            pcb_cpu_en <= 0; pcb_instr_byte_valid <= 0;
                            pcb_instr_byte_in <= 0;
                            pcb_debug_stream_mode <= payload[0];
                        end
                    end
                    3: begin
                        if (address < {1'b0, capture_count}) read_data <= captured[address[CAPTURE_AW-1:0]];
                        else begin read_data <= 0; command_error <= 1; end
                    end
                    default: command_error <= 1;
                endcase
            end
        end
    end
endmodule
