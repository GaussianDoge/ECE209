// Standalone PYNQ-Z2 port test for the Vector CPU PCB header pins: no
// processor or scripts, just program the bitstream and use SW0/SW1 and LEDs.
//   SW1 SW0 = 00: walk one output high at a time, 1 s each, in the order
//                 instr_byte_in[0..7], instr_byte_valid, clk, rst, load_mode,
//                 cpu_en, debug_stream_mode (blue LD5 lights on instr_byte_in[0])
//             01: all 14 outputs high
//             10: all 14 outputs low
//             11: all 14 outputs toggle every second (blue LD5 follows them)
// The 9 inputs show live: LD0-LD3 = stream_data_out[3:0], LD4 red/green/blue
// = stream_data_out[4]/[5]/[6], LD5 red = stream_data_out[7], LD5 green =
// stream_valid_out. Constraints: PYNQ-Z2_Master.xdc (same header pins as
// constraints/vector_pcb_tester.xdc).
module port_test_top #(
    parameter int TICKS_PER_STEP = 125_000_000  // 1 s at the 125 MHz sysclk
) (
    input  wire        sysclk,
    input  wire  [1:0] sw,
    input  wire  [3:0] btn,  // Unused; constrained in the shared XDC.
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
    logic [$clog2(TICKS_PER_STEP)-1:0] count = '0;
    logic [3:0] step = '0;  // Walking position, 0..13.
    logic phase = 1'b0;     // Flips every step.
    logic [13:0] outs;
    (* ASYNC_REG = "TRUE" *) logic [1:0] sw_meta = '0, sw_sync = '0;
    (* ASYNC_REG = "TRUE" *) logic [8:0] in_meta = '0, in_sync = '0;

    always_ff @(posedge sysclk) begin
        sw_meta <= sw;
        sw_sync <= sw_meta;
        in_meta <= {pcb_stream_valid_out, pcb_stream_data_out};
        in_sync <= in_meta;
        if (count == TICKS_PER_STEP - 1) begin
            count <= '0;
            phase <= ~phase;
            step <= (step == 4'd13) ? 4'd0 : step + 4'd1;
        end else begin
            count <= count + 1'b1;
        end
    end

    always_comb begin
        unique case (sw_sync)
            2'b00:   outs = 14'd1 << step;
            2'b01:   outs = '1;
            2'b10:   outs = '0;
            default: outs = {14{phase}};
        endcase
    end

    // Same order as scripts/port_test.tcl.
    assign {pcb_debug_stream_mode, pcb_cpu_en, pcb_load_mode, pcb_rst, pcb_clk,
            pcb_instr_byte_valid, pcb_instr_byte_in} = outs;

    assign led    = in_sync[3:0];
    assign led4_r = in_sync[4];
    assign led4_g = in_sync[5];
    assign led4_b = in_sync[6];
    assign led5_r = in_sync[7];
    assign led5_g = in_sync[8];
    assign led5_b = (sw_sync == 2'b00) ? (step == 4'd0) : (sw_sync == 2'b11 && phase);
endmodule
