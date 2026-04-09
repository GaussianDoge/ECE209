module SIMD_ALU_8bit_2way (
    input  logic [15:0] a,
    input  logic [15:0] b,
    input  logic [1:0] alu_sel,
    output logic [15:0] result
);

    // Instantiate first ALU
    ALU alu1 (
        .a(a[7:0]),
        .b(b[7:0]),
        .alu_sel(alu_sel),
        .result(result[7:0])
    );

    // Instantiate second ALU
    ALU alu2 (
        .a(a[15:8]),
        .b(b[15:8]),
        .alu_sel(alu_sel),
        .result(result[15:8])
    );

endmodule