`timescale 1ns/1ps
module tb_port_top;
    logic clk = 0;
    logic [1:0] sw = 2'b00;
    logic [7:0] din = 0;
    logic vin = 0;
    wire [7:0] instr;
    wire bv, pclk, prst, pload, pen, pdbg;
    wire [3:0] led;
    wire l4r, l4g, l4b, l5r, l5g, l5b;
    port_test_top #(.TICKS_PER_STEP(4)) dut(.sysclk(clk), .sw, .btn(4'b0),
        .pcb_instr_byte_in(instr), .pcb_instr_byte_valid(bv), .pcb_clk(pclk),
        .pcb_rst(prst), .pcb_load_mode(pload), .pcb_cpu_en(pen),
        .pcb_debug_stream_mode(pdbg), .pcb_stream_data_out(din),
        .pcb_stream_valid_out(vin), .led, .led4_r(l4r), .led4_g(l4g), .led4_b(l4b),
        .led5_r(l5r), .led5_g(l5g), .led5_b(l5b));
    always #4 clk = ~clk;
    wire [13:0] outs = {pdbg, pen, pload, prst, pclk, bv, instr};
    int errors = 0;
    task check(input string what, input logic ok);
        if (!ok) begin errors++; $display("FAIL %s", what); end
    endtask
    initial begin
        repeat (3) @(posedge clk);
        // Walk: sample once per step (4 clocks) and expect one-hot in order.
        for (int s = 0; s < 28; s++) begin
            check($sformatf("walk step %0d outs=%b", s, outs), outs == 14'd1 << (s % 14));
            check($sformatf("blue marker step %0d", s), l5b == ((s % 14) == 0));
            repeat (4) @(posedge clk);
        end
        sw = 2'b01; repeat (4) @(posedge clk); check("all high", outs == '1);
        sw = 2'b10; repeat (4) @(posedge clk); check("all low", outs == '0);
        sw = 2'b11; repeat (3) @(posedge clk);
        begin
            logic [13:0] a; a = outs; repeat (4) @(posedge clk);
            check("toggle", (a == '0 || a == '1) && outs == ~a);
        end
        din = 8'b1010_0110; vin = 1; repeat (3) @(posedge clk);
        check("LEDs mirror inputs",
              led == 4'b0110 && l4r == 0 && l4g == 1 && l4b == 0 && l5r == 1 && l5g == 1);
        if (errors) $display("PORT TOP TB FAILED (%0d)", errors);
        else $display("PORT TOP TB PASSED");
        $finish;
    end
endmodule
