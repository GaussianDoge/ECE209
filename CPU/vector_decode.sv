module vector_decode (
    input  logic [31:0] instr_i,
    input  logic        vector_config_valid_i,

    output logic        is_vector_opcode_o,
    output sc_pkg::vec_op_e vec_op_o,
    output logic        vec_decode_illegal_o,

    output logic [10:0] v_zimm_o,
    output logic        v_vta_o,
    output logic        v_vma_o
);
  import sc_pkg::*;

  logic [6:0] opcode;
  logic [4:0] rd;
  logic [4:0] rs1;
  logic [4:0] rs2;
  logic [2:0] funct3;

  logic [5:0] v_funct6;
  logic       v_vm;

  logic [2:0] v_width;
  logic [4:0] v_lsumop;
  logic [1:0] v_mop;
  logic       v_mew;
  logic [2:0] v_nf;

  logic [2:0] v_vlmul;
  logic [2:0] v_vsew;
  logic       vtype_is_supported;

  assign opcode = instr_i[6:0];
  assign rd     = instr_i[11:7];
  assign funct3 = instr_i[14:12];
  assign rs1    = instr_i[19:15];
  assign rs2    = instr_i[24:20];

  assign v_funct6 = instr_i[31:26];
  assign v_vm     = instr_i[25];

  assign v_width  = instr_i[14:12];
  assign v_lsumop = instr_i[24:20];
  assign v_mop    = instr_i[27:26];
  assign v_mew    = instr_i[28];
  assign v_nf     = instr_i[31:29];

  assign v_zimm_o = instr_i[30:20];
  assign v_vlmul  = v_zimm_o[2:0];
  assign v_vsew   = v_zimm_o[5:3];
  assign v_vta_o  = v_zimm_o[6];
  assign v_vma_o  = v_zimm_o[7];

  assign is_vector_opcode_o =
      (opcode == OPC_VECTOR) ||
      (opcode == OPC_VLOAD)  ||
      (opcode == OPC_VSTORE);

  assign vtype_is_supported =
      (v_vlmul == V_VLMUL_M1) &&
      (v_vsew  == V_VSEW_E32) &&
      (v_zimm_o[10:8] == 3'b000);

  always_comb begin
    vec_op_o              = VEC_NONE;
    vec_decode_illegal_o  = 1'b0;

    unique case (opcode)
      OPC_VECTOR: begin
        unique case (funct3)
          V_F3_CFG: begin
            // vsetvli only. Reject vsetivli/vsetvl and unsupported vtype.
            if ((instr_i[31] == 1'b0) && vtype_is_supported) begin
              vec_op_o = VEC_SET_VLI;
            end else begin
              vec_op_o             = VEC_ILLEGAL;
              vec_decode_illegal_o = 1'b1;
            end
          end

          V_F3_OPIVV: begin
            if (!vector_config_valid_i ||
                (v_vm != 1'b1) ||
                (rd  > 5'd3) ||
                (rs1 > 5'd3) ||
                (rs2 > 5'd3)) begin
              vec_op_o             = VEC_ILLEGAL;
              vec_decode_illegal_o = 1'b1;
            end else begin
              unique case (v_funct6)
                V_F6_ADD: vec_op_o = VEC_ADD_VV;
                V_F6_SUB: vec_op_o = VEC_SUB_VV;
                V_F6_AND: vec_op_o = VEC_AND_VV;
                V_F6_OR:  vec_op_o = VEC_OR_VV;
                default: begin
                  vec_op_o             = VEC_ILLEGAL;
                  vec_decode_illegal_o = 1'b1;
                end
              endcase
            end
          end

          default: begin
            vec_op_o             = VEC_ILLEGAL;
            vec_decode_illegal_o = 1'b1;
          end
        endcase
      end

      OPC_VLOAD: begin
        if (!vector_config_valid_i ||
            (rd       > 5'd3) ||
            (v_width  != V_WIDTH_32) ||
            (v_lsumop != V_LSUMOP_UNIT) ||
            (v_vm     != 1'b1) ||
            (v_mop    != V_MOP_UNIT) ||
            (v_mew    != 1'b0) ||
            (v_nf     != V_NF_ONE)) begin
          vec_op_o             = VEC_ILLEGAL;
          vec_decode_illegal_o = 1'b1;
        end else begin
          vec_op_o = VEC_LOAD32;
        end
      end

      OPC_VSTORE: begin
        if (!vector_config_valid_i ||
            (rd       > 5'd3) ||
            (v_width  != V_WIDTH_32) ||
            (v_lsumop != V_LSUMOP_UNIT) ||
            (v_vm     != 1'b1) ||
            (v_mop    != V_MOP_UNIT) ||
            (v_mew    != 1'b0) ||
            (v_nf     != V_NF_ONE)) begin
          vec_op_o             = VEC_ILLEGAL;
          vec_decode_illegal_o = 1'b1;
        end else begin
          vec_op_o = VEC_STORE32;
        end
      end

      default: begin
        vec_op_o             = VEC_NONE;
        vec_decode_illegal_o = 1'b0;
      end
    endcase
  end
endmodule
