module ALU (
    input logic en,
    input  logic [7:0] a,
    input  logic [7:0] b,
    input  logic [1:0] alu_sel,
    output logic [7:0] result
);
    always_comb begin
        if (en) begin
            case (alu_sel)
                2'b00: result = a + b;        // ADD
                2'b01: result = a & b;        // AND
                2'b10: result = a | b;        // OR
                2'b11: result = a >> b[2:0];  // SHIFT RIGHT by 0 to 7
                default: result = 8'b0;
            endcase
        end else begin
            result = '0;
        end
    end

endmodule