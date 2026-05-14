module alu_control (
    input  logic [2:0] alu_op_i,
    input  logic [2:0] funct3_i,
    input  logic [6:0] funct7_i,

    output logic [2:0] alu_sel,
    output logic       alu_decode_illegal
);
  import sc_pkg::*;

  always_comb begin
    alu_sel            = ALU_ADD;
    alu_decode_illegal = 1'b0;

    unique case (alu_op_i)
      ALU_OP_ADD: begin
        alu_sel = ALU_ADD;
      end

      ALU_OP_SUB: begin
        // BNE uses ALU subtraction: rs1 - rs2.
        // ALU zero = 1 means equal, zero = 0 means not equal.
        alu_sel = ALU_SUB;
      end

      ALU_OP_U_TYPE: begin
        alu_sel = ALU_PASS;
      end

      ALU_OP_I_TYPE: begin
        unique case (funct3_i)
          F3_ADDI:  alu_sel = ALU_ADD;
          F3_ORI:   alu_sel = ALU_OR;
          F3_SLTIU: alu_sel = ALU_SLTU;
          default: begin
            alu_sel            = ALU_ADD;
            alu_decode_illegal = 1'b1;
          end
        endcase
      end

      ALU_OP_R_TYPE: begin
        unique case ({funct7_i, funct3_i})
          {F7_SRA, F3_SRA}: alu_sel = ALU_SRA;
          {F7_SUB, F3_SUB}: alu_sel = ALU_SUB;
          {F7_AND, F3_AND}: alu_sel = ALU_AND;
          default: begin
            alu_sel            = ALU_ADD;
            alu_decode_illegal = 1'b1;
          end
        endcase
      end

      default: begin
        alu_sel            = ALU_ADD;
        alu_decode_illegal = 1'b1;
      end
    endcase
  end
endmodule