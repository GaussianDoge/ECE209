module vector_control (
    input  logic             clk,
    input  logic             rst,

    input  logic             instr_execute_en_i,
    input  sc_pkg::vec_op_e  vec_op_i,
    input  logic [4:0]       rd_i,
    input  logic [4:0]       rs1_i,
    input  logic [4:0]       rs2_i,
    input  logic [31:0]      rs1_data_i,

    input  logic             v_vta_i,

    input  logic [127:0]     vreg_rd_vec_i,
    input  logic [127:0]     simd_vd_result_i,
    input  logic [31:0]      data_mem_read_data_i,

    // For vector load debug writeback, core.sv holds each 32-bit loaded word
    // stable for the external stream_out unit. While this is 0, vector_control
    // holds the current vector-load element and does not write/advance.
    input  logic             vec_load_step_ready_i,

    output logic             vector_config_valid_o,
    output logic             vec_busy_o,
    output logic             vec_setvli_execute_o,
    output logic [2:0]       vl_next_o,

    output logic [4:0]       vreg_rs1_addr_o,
    output logic [4:0]       vreg_rs2_addr_o,
    output logic [4:0]       vreg_rd_addr_o,
    output logic             vreg_write_enable_o,
    output logic [4:0]       vreg_write_addr_o,
    output logic [127:0]     vreg_write_data_o,

    output logic [2:0]       simd_alu_op_o,
    output logic [2:0]       simd_vl_o,
    output logic             simd_tail_agnostic_o,

    output logic             vec_mem_req_o,
    output logic             vec_mem_write_en_o,
    output logic [31:0]      vec_mem_addr_o,
    output logic [31:0]      vec_mem_write_data_o,

    // One-cycle pulses used by core.sv to drive write_back_valid/write_back_data.
    output logic             vec_load_wb_valid_o,
    output logic             vec_simd_wb_valid_o
);
  import sc_pkg::*;

  logic        vta_reg;
  logic [2:0]  vl_reg;

  vec_op_e     vec_op_q;
  logic [4:0]  vec_vd_q;
  logic [4:0]  vec_vs1_q;
  logic [4:0]  vec_vs2_q;
  logic [31:0] vec_base_addr_q;
  logic [2:0]  vec_elem_idx;
  logic [2:0]  vec_vl_q;

  logic        vec_start;
  logic        vec_alu_busy_op;
  logic        vec_is_multicycle;
  logic [31:0] vec_store_elem_data;
  logic [127:0] vload_next_vec;

  assign vec_is_multicycle =
      (vec_op_i == VEC_LOAD32)  ||
      (vec_op_i == VEC_STORE32) ||
      (vec_op_i == VEC_ADD_VV)  ||
      (vec_op_i == VEC_SUB_VV)  ||
      (vec_op_i == VEC_AND_VV)  ||
      (vec_op_i == VEC_OR_VV);

  assign vec_start = instr_execute_en_i && vec_is_multicycle;

  assign vec_setvli_execute_o =
      instr_execute_en_i && (vec_op_i == VEC_SET_VLI);

  // vsetvli AVL handling, including the RVV rs1 = x0 special cases:
  //   rs1 = x0, rd != x0 : set vl = VLMAX (4 in this configuration)
  //   rs1 = x0, rd = x0  : keep the current vl unchanged
  //   otherwise          : vl = min(rs1 value, VLMAX)
  always_comb begin
    if (rs1_i == 5'd0) begin
      vl_next_o = (rd_i == 5'd0) ? vl_reg : 3'd4;
    end else if (rs1_data_i > 32'd4) begin
      vl_next_o = 3'd4;
    end else begin
      vl_next_o = rs1_data_i[2:0];
    end
  end

  assign vec_alu_busy_op =
      (vec_op_q == VEC_ADD_VV) ||
      (vec_op_q == VEC_SUB_VV) ||
      (vec_op_q == VEC_AND_VV) ||
      (vec_op_q == VEC_OR_VV);

  assign vreg_rs1_addr_o = vec_busy_o ? vec_vs1_q : rs1_i;
  assign vreg_rs2_addr_o = vec_busy_o ? vec_vs2_q : rs2_i;
  assign vreg_rd_addr_o  = vec_busy_o ? vec_vd_q  : rd_i;

  always_comb begin
    unique case (vec_op_q)
      VEC_ADD_VV: simd_alu_op_o = VEC_ALU_ADD;
      VEC_SUB_VV: simd_alu_op_o = VEC_ALU_SUB;
      VEC_AND_VV: simd_alu_op_o = VEC_ALU_AND;
      VEC_OR_VV:  simd_alu_op_o = VEC_ALU_OR;
      default:    simd_alu_op_o = VEC_ALU_ADD;
    endcase
  end

  assign simd_vl_o             = vec_vl_q;
  assign simd_tail_agnostic_o  = vta_reg;

  always_comb begin
    unique case (vec_elem_idx)
      3'd0: vec_store_elem_data = vreg_rd_vec_i[31:0];
      3'd1: vec_store_elem_data = vreg_rd_vec_i[63:32];
      3'd2: vec_store_elem_data = vreg_rd_vec_i[95:64];
      3'd3: vec_store_elem_data = vreg_rd_vec_i[127:96];
      default: vec_store_elem_data = 32'd0;
    endcase
  end

  always_comb begin
    vload_next_vec = vreg_rd_vec_i;

    unique case (vec_elem_idx)
      3'd0: vload_next_vec[31:0]    = data_mem_read_data_i;
      3'd1: vload_next_vec[63:32]   = data_mem_read_data_i;
      3'd2: vload_next_vec[95:64]   = data_mem_read_data_i;
      3'd3: vload_next_vec[127:96]  = data_mem_read_data_i;
      default: ;
    endcase

    // Tail policy for vector loads. Stores have no destination tail elements.
    // vta=0: tail undisturbed; vta=1: tail agnostic, deterministic all-1s.
    if ((vec_op_q == VEC_LOAD32) && vta_reg && (vec_elem_idx == (vec_vl_q - 3'd1))) begin
      if (vec_vl_q <= 3'd0) begin
        vload_next_vec[31:0] = 32'hFFFF_FFFF;
      end
      if (vec_vl_q <= 3'd1) begin
        vload_next_vec[63:32] = 32'hFFFF_FFFF;
      end
      if (vec_vl_q <= 3'd2) begin
        vload_next_vec[95:64] = 32'hFFFF_FFFF;
      end
      if (vec_vl_q <= 3'd3) begin
        vload_next_vec[127:96] = 32'hFFFF_FFFF;
      end
    end
  end

  assign vec_load_wb_valid_o =
      vec_busy_o && (vec_op_q == VEC_LOAD32) && vec_load_step_ready_i;

  assign vec_simd_wb_valid_o =
      vec_busy_o && vec_alu_busy_op;

  always_comb begin
    vreg_write_enable_o = 1'b0;
    vreg_write_addr_o   = vec_vd_q;
    vreg_write_data_o   = 128'd0;

    if (vec_simd_wb_valid_o) begin
      vreg_write_enable_o = 1'b1;
      vreg_write_addr_o   = vec_vd_q;
      vreg_write_data_o   = simd_vd_result_i;
    end else if (vec_load_wb_valid_o) begin
      vreg_write_enable_o = 1'b1;
      vreg_write_addr_o   = vec_vd_q;
      vreg_write_data_o   = vload_next_vec;
    end
  end

  // Vector memory request generation is owned by this vector control unit.
  // core.sv muxes these vector memory signals against the scalar memory signals
  // before the one-port data_memory.sv instance.
  assign vec_mem_req_o =
      vec_busy_o && ((vec_op_q == VEC_LOAD32) || (vec_op_q == VEC_STORE32));

  assign vec_mem_write_en_o =
      vec_busy_o && (vec_op_q == VEC_STORE32);

  assign vec_mem_addr_o =
      vec_base_addr_q + {27'd0, vec_elem_idx, 2'b00};

  assign vec_mem_write_data_o = vec_store_elem_data;

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      vector_config_valid_o <= 1'b0;
      vta_reg               <= 1'b0;

      vec_busy_o            <= 1'b0;
      vec_op_q              <= VEC_NONE;
      vec_vd_q              <= 5'd0;
      vec_vs1_q             <= 5'd0;
      vec_vs2_q             <= 5'd0;
      vec_base_addr_q       <= 32'd0;
      vec_elem_idx          <= 3'd0;
      vec_vl_q              <= 3'd0;
      vl_reg                <= 3'd0;
    end else begin
      if (vec_setvli_execute_o) begin
        vector_config_valid_o <= 1'b1;
        vta_reg               <= v_vta_i;
        vl_reg                <= vl_next_o;
      end

      if (vec_start) begin
        vec_op_q        <= vec_op_i;
        vec_vd_q        <= rd_i;
        vec_vs1_q       <= rs1_i;
        vec_vs2_q       <= rs2_i;
        vec_base_addr_q <= rs1_data_i;
        vec_elem_idx    <= 3'd0;
        vec_vl_q        <= vl_reg;

        if (vl_reg != 3'd0) begin
          vec_busy_o <= 1'b1;
        end else begin
          vec_busy_o <= 1'b0;
        end
      end else if (vec_busy_o) begin
        if (vec_alu_busy_op) begin
          // 4-lane SIMD ALU writes the full 128-bit result this cycle.
          vec_busy_o   <= 1'b0;
          vec_elem_idx <= 3'd0;
        end else if (vec_op_q == VEC_LOAD32) begin
          // Serial vector load. Advance only after core.sv has accepted the
          // loaded 32-bit word for writeback/streaming.
          if (vec_load_step_ready_i) begin
            if (vec_elem_idx == (vec_vl_q - 3'd1)) begin
              vec_busy_o   <= 1'b0;
              vec_elem_idx <= 3'd0;
            end else begin
              vec_elem_idx <= vec_elem_idx + 3'd1;
            end
          end
        end else begin
          // Serial vector store. No debug writeback is generated for stores.
          if (vec_elem_idx == (vec_vl_q - 3'd1)) begin
            vec_busy_o   <= 1'b0;
            vec_elem_idx <= 3'd0;
          end else begin
            vec_elem_idx <= vec_elem_idx + 3'd1;
          end
        end
      end
    end
  end

endmodule
