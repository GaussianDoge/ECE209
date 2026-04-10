module SIMD_ALU_8bit_2way (
    input logic clk,
    input logic rst,
    input  logic [3:0] a,
    input  logic [3:0] b,
    input  logic [1:0] alu_sel,
    output logic [7:0] result,
    output logic valid
);
    logic [15:0] a_reg;
    logic [15:0] b_reg;
    logic [2:0] in_count;
    logic [15:0] result_reg;
    logic en_alu;
    assign en_alu = (in_count == 4);
    logic out_count;
    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            a_reg <= '0;
            b_reg <= '0;
            in_count <= '0;
            out_count <= '0;
            valid <= '0;
        end else begin
            valid <= 0;
            if (in_count < 4) begin
                a_reg <= {a, a_reg[15:4]};
                b_reg <= {b, b_reg[15:4]};
                in_count <= in_count + 1;
            end else begin
                if (out_count == 0) begin
                    result <= result_reg[7:0];
                    out_count <= 1;
                end else begin
                    result <= result_reg[15:8];
                    valid <= 1;
                    in_count <= '0;
                    out_count <= 0;
                end
            end
        end
    end

    // Instantiate first ALU
    ALU alu1 (
        .en(en_alu),
        .a(a_reg[7:0]),
        .b(b_reg[7:0]),
        .alu_sel(alu_sel),
        .result(result_reg[7:0])
    );

    // Instantiate second ALU
    ALU alu2 (
        .en(en_alu),
        .a(a_reg[15:8]),
        .b(b_reg[15:8]),
        .alu_sel(alu_sel),
        .result(result_reg[15:8])
    );

endmodule