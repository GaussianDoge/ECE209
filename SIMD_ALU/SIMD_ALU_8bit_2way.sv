module SIMD_ALU_8bit_2way (
    input  logic clk,
    input  logic rst,
    input  logic input_valid,
    input  logic [3:0] a,
    input  logic [3:0] b,
    input  logic [1:0] alu_sel,
    output logic [7:0] result,
    output logic valid_first,
    output logic valid_second
);

    logic [15:0] a_reg;
    logic [15:0] b_reg;
    logic [2:0]  in_count;
    logic        out_count;
    logic [15:0] alu_result;

    logic [1:0] alu_sel_reg;

    logic en_alu;
    assign en_alu = (in_count == 4);

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            a_reg        <= '0;
            b_reg        <= '0;
            in_count     <= '0;
            out_count    <= '0;
            alu_sel_reg <= 2'b00;
            result       <= '0;
            valid_first  <= 1'b0;
            valid_second <= 1'b0;
        end else begin
            valid_first  <= 1'b0;
            valid_second <= 1'b0;

            if (in_count < 4 && input_valid) begin
                if (in_count == 3) begin
                    alu_sel_reg <= alu_sel;
                end

                a_reg    <= {a, a_reg[15:4]};
                b_reg    <= {b, b_reg[15:4]};
                in_count <= in_count + 1'b1;
            end else if (in_count == 4 && !input_valid) begin
                if (out_count == 1'b0) begin
                    result      <= alu_result[7:0];
                    valid_first <= 1'b1;
                    out_count   <= 1'b1;
                end else begin
                    result       <= alu_result[15:8];
                    valid_second <= 1'b1;
                    in_count     <= '0;
                    out_count    <= 1'b0;
                end
            end else begin
            end
        end
    end

    ALU alu1 (
        .en(en_alu),
        .a(a_reg[7:0]),
        .b(b_reg[7:0]),
        .alu_sel(alu_sel_reg),
        .result(alu_result[7:0])
    );

    ALU alu2 (
        .en(en_alu),
        .a(a_reg[15:8]),
        .b(b_reg[15:8]),
        .alu_sel(alu_sel_reg),
        .result(alu_result[15:8])
    );

endmodule
