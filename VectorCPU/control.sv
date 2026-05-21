module control (
    input  logic [6:0] opcode_i,
    input  logic [2:0] funct3_i,

    output logic       jump,
    output logic       branch,
    output logic       mem_read,
    output logic [1:0] mem_to_reg,
    output logic [2:0] alu_op,
    output logic       mem_write,
    output logic       alu_src,
    output logic       reg_write,
    output logic [1:0] imm_sel,
    output logic       main_decode_illegal
);
  import sc_pkg::*;

  always_comb begin
    jump                = 1'b0;
    branch              = 1'b0;
    mem_read            = 1'b0;
    mem_to_reg          = WB_ALU;
    alu_op              = ALU_OP_ADD;
    mem_write           = 1'b0;
    alu_src             = 1'b0;
    reg_write           = 1'b0;
    imm_sel             = IMM_I;
    main_decode_illegal = 1'b0;

    unique case (opcode_i)
      OPC_OP_IMM: begin
        alu_src   = 1'b1;
        alu_op    = ALU_OP_I_TYPE;
        reg_write = 1'b1;
        imm_sel   = IMM_I;
      end

      OPC_LUI: begin
        alu_src   = 1'b1;
        alu_op    = ALU_OP_U_TYPE;
        reg_write = 1'b1;
        imm_sel   = IMM_U;
      end

      OPC_OP_R: begin
        alu_src   = 1'b0;
        alu_op    = ALU_OP_R_TYPE;
        reg_write = 1'b1;
      end

      OPC_LOAD: begin
        alu_src    = 1'b1;
        alu_op     = ALU_OP_ADD;
        mem_read   = 1'b1;
        mem_to_reg = WB_MEM;
        reg_write  = 1'b1;
        imm_sel    = IMM_I;

        unique case (funct3_i)
          F3_LBU: ;
          F3_LW:  ;
          default: begin
            mem_read            = 1'b0;
            reg_write           = 1'b0;
            main_decode_illegal = 1'b1;
          end
        endcase
      end

      OPC_STORE: begin
        alu_src   = 1'b1;
        alu_op    = ALU_OP_ADD;
        mem_write = 1'b1;
        imm_sel   = IMM_S;

        unique case (funct3_i)
          F3_SH: ;
          F3_SW: ;
          default: begin
            mem_write           = 1'b0;
            main_decode_illegal = 1'b1;
          end
        endcase
      end

      OPC_BRANCH: begin
        alu_src = 1'b0;
        alu_op  = ALU_OP_SUB;
        imm_sel = IMM_B;

        if (funct3_i == F3_BNE) begin
          branch = 1'b1;
        end else begin
          main_decode_illegal = 1'b1;
        end
      end

      OPC_JALR: begin
        alu_src    = 1'b1;
        alu_op     = ALU_OP_ADD;
        jump       = 1'b1;
        mem_to_reg = WB_PC4;
        reg_write  = 1'b1;
        imm_sel    = IMM_I;

        if (funct3_i != F3_JALR) begin
          jump                = 1'b0;
          reg_write           = 1'b0;
          main_decode_illegal = 1'b1;
        end
      end

      default: begin
        main_decode_illegal = 1'b1;
      end
    endcase
  end
endmodule