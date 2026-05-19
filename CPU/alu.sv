module alu (
    input  logic        en,
    input  logic [31:0] a,
    input  logic [31:0] b,
    input  logic [2:0]  alu_sel,
    output logic [31:0] y,
    output logic        is_zero
);
  import sc_pkg::*;

  always_comb begin
    y = 32'b0;

    if (en) begin
      unique case (alu_sel)
        ALU_ADD:  y = a + b;
        ALU_SUB:  y = a - b;
        ALU_AND:  y = a & b;
        ALU_OR:   y = a | b;
        ALU_SLTU: y = ($unsigned(a) < $unsigned(b)) ? 32'd1 : 32'd0;
        ALU_SRA:  y = $signed(a) >>> b[4:0];
        ALU_PASS: y = b;
        default:  y = 32'b0;
      endcase
    end else begin
      y = 32'b0;
    end
  end

  assign is_zero = (y == 32'b0);
endmodule
