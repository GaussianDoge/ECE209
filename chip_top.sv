module chip_top (
    inout wire VDD,
    inout wire VSS,

    input  wire clk,
    input  wire rst,
    input  wire input_valid,
    input  wire [3:0] a,
    input  wire [3:0] b,
    input  wire [1:0] alu_sel,
    output wire [7:0] result,
    output wire valid_first,
    output wire valid_second
);

    SIMD_ALU_8bit_2way u_core (
        .clk(clk),
        .rst(rst),
        .input_valid(input_valid),
        .a(a),
        .b(b),
        .alu_sel(alu_sel),
        .result(result),
        .valid_first(valid_first),
        .valid_second(valid_second)
    );

endmodule