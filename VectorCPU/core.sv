module core #(
    parameter int IMEM_WORDS     = 256,
    parameter int DATA_MEM_BYTES = 1024,
    localparam int IMEM_AW       = $clog2(IMEM_WORDS)
) (
    input  logic        clk,
    input  logic        rst,
    input  logic        load_mode,
    input  logic        cpu_en,
    input  logic        debug_stream_mode,

    input  logic [7:0]  instr_byte_in,
    input  logic        instr_byte_valid,

    output logic        illegal_insn,
    output logic [31:0] write_back_data,
    output logic        write_back_valid
);
  import sc_pkg::*;

  // ---------------------------------------------------------------------------
  // Timing model: this core is single-cycle by design. Every scalar instruction
  // completes in one clock, so for a load the combinational path runs:
  //   PC -> instr_mem (comb read) -> decode -> regfile read -> ALU
  //      -> data_memory (comb read) -> writeback mux -> regfile setup.
  // That path crosses BOTH memories in one cycle and is the Fmax bottleneck.
  // It is an accepted simplicity tradeoff; the testbench and the 10ns clock
  // constraint assume single-cycle semantics. Raising Fmax would require
  // synchronous-read memories plus fetch/stall pipelining (a larger rework).
  // ---------------------------------------------------------------------------

  // Simplified vector configuration:
  //   VLEN = 128 bits
  //   SEW  = 32 bits only
  //   LMUL = 1 only
  //   VLMAX = 4 elements
  logic        core_rst;
  logic        cpu_run_en;
  logic        instr_execute_en;
  logic        is_init;

  logic        imem_we;
  logic [IMEM_AW-1:0] imem_waddr;
  logic [31:0] imem_wdata;

  logic [31:0] pc;
  logic [31:0] pc_next;
  logic [31:0] pc_plus4;
  logic [31:0] branch_target;
  logic [31:0] jalr_target;

  logic [31:0] instr;
  logic [6:0]  opcode;
  logic [4:0]  rd;
  logic [4:0]  rs1;
  logic [4:0]  rs2;
  logic [2:0]  funct3;
  logic [6:0]  funct7;

  logic [31:0] rs1_data;
  logic [31:0] rs2_data;

  logic [31:0] imm_i;
  logic [31:0] imm_s;
  logic [31:0] imm_b;
  logic [31:0] imm_u;
  logic [31:0] selected_imm;

  logic        jump;
  logic        branch;
  logic        mem_read;
  logic [1:0]  mem_to_reg;
  logic [2:0]  alu_op;
  logic        mem_write;
  logic        alu_src;
  logic        reg_write;
  logic [1:0]  imm_sel;
  logic        main_decode_illegal;

  logic [2:0]  alu_sel;
  logic        alu_decode_illegal;
  logic        scalar_decode_illegal;
  logic        decode_illegal;

  logic [31:0] alu_b;
  logic [31:0] alu_result;
  logic        alu_is_zero;

  logic        bne_branch_taken;

  logic        scalar_mem_req;
  logic        scalar_mem_write_en;
  logic [1:0]  scalar_mem_access_size;
  logic [31:0] scalar_mem_addr;
  logic [31:0] scalar_mem_write_data;

  logic        vec_mem_req;
  logic        vec_mem_write_en;
  logic [31:0] vec_mem_addr;
  logic [31:0] vec_mem_write_data;

  logic        mem_req_final;
  logic        mem_write_en_final;
  logic [1:0]  mem_access_size_final;
  logic [31:0] mem_addr_final;
  logic [31:0] mem_write_data_final;

  logic [31:0] data_mem_read_data;
  logic [31:0] load_data;
  logic [31:0] scalar_wb_data;
  logic [31:0] scalar_like_wb_data;
  logic [31:0] vector_wb_data;
  logic [31:0] simd_lane_wb_data;
  logic [31:0] wb_data;
  logic        rd_write_enable;
  logic        scalar_wb_fire;
  logic        vector_wb_valid;
  logic        vector_wb_from_simd;

  // Core-local vector writeback/stream timing. stream_out.sv is unchanged and
  // reads data_in live for four byte cycles, so core.sv keeps write_back_data
  // stable for four cycles before updating to the next 32-bit vector word.
  logic        simd_stream_active;
  logic [127:0] simd_stream_payload;
  logic [1:0]   simd_stream_lane;
  logic [1:0]   simd_stream_hold_count;
  logic         simd_stream_word_valid;

  logic [1:0]   vec_load_hold_count;
  logic         vec_load_step_ready;

  //*****************************************************
  // Vector decode/control signals
  logic        is_vector_opcode;
  logic        vec_decode_illegal;
  vec_op_e     vec_op;

  logic [10:0] v_zimm;
  logic        v_vta;

  logic        vector_config_valid;
  logic        vec_busy;
  logic        vec_setvli_execute;
  logic [2:0]  vl_next;

  logic [4:0]   vreg_rs1_addr;
  logic [4:0]   vreg_rs2_addr;
  logic [4:0]   vreg_rd_addr;
  logic [127:0] vreg_rs1_vec;
  logic [127:0] vreg_rs2_vec;
  logic [127:0] vreg_rd_vec;
  logic         vreg_write_enable;
  logic [4:0]   vreg_write_addr;
  logic [127:0] vreg_write_data;

  logic [2:0]   simd_alu_op;
  logic [2:0]   simd_vl;
  logic         simd_tail_agnostic;
  logic [127:0] simd_vd_result;

  logic         vec_load_wb_valid;
  logic         vec_simd_wb_valid;

  assign core_rst         = rst | load_mode;
  assign cpu_run_en       = cpu_en & ~load_mode;
  assign instr_execute_en =
      cpu_run_en && is_init && !decode_illegal && !vec_busy && !simd_stream_active;

  //*****************************************************
  // Load instructions into instruction memory.
  instr_loader #(
      .IMEM_WORDS(IMEM_WORDS)
  ) u_instr_loader (
      .clk          (clk),
      .rst          (rst),
      .load_mode    (load_mode),
      .in_data      (instr_byte_in),
      .in_valid     (instr_byte_valid),
      .imem_we_o    (imem_we),
      .imem_waddr_o (imem_waddr),
      .imem_wdata_o (imem_wdata)
  );

  instr_mem #(
      .IMEM_WORDS(IMEM_WORDS)
  ) u_instr_mem (
      .clk       (clk),
      .wr_en     (imem_we & load_mode),
      .wr_addr   (imem_waddr),
      .wr_data   (imem_wdata),
      .cpu_addr  (pc),
      .cpu_rdata (instr)
  );

  //*****************************************************
  // Decode instruction fields.
  assign opcode = instr[6:0];
  assign rd     = instr[11:7];
  assign funct3 = instr[14:12];
  assign rs1    = instr[19:15];
  assign rs2    = instr[24:20];
  assign funct7 = instr[31:25];

  assign pc_plus4      = pc + 32'd4;
  assign branch_target = pc + imm_b;

  //*****************************************************
  // Vector decode: instruction classification only.
  vector_decode u_vector_decode (
      .instr_i                 (instr),
      .vector_config_valid_i   (vector_config_valid),
      .is_vector_opcode_o      (is_vector_opcode),
      .vec_op_o                (vec_op),
      .vec_decode_illegal_o    (vec_decode_illegal),
      .v_zimm_o                (v_zimm),
      .v_vta_o                 (v_vta)
  );

  assign scalar_decode_illegal = main_decode_illegal | alu_decode_illegal;
  assign decode_illegal        = is_vector_opcode ? vec_decode_illegal : scalar_decode_illegal;

  //*****************************************************
  // PC update.
  always_ff @(posedge clk or posedge core_rst) begin
    if (core_rst) begin
      pc      <= 32'b0;
      is_init <= 1'b0;
    end else if (cpu_run_en && !is_init) begin
      pc      <= pc;
      is_init <= 1'b1;
    end else if (cpu_run_en && is_init && !vec_busy && !decode_illegal && !simd_stream_active) begin
      pc <= pc_next;
    end else begin
      pc <= pc;
    end
  end

  //*****************************************************
  // Scalar register file.
  regfile u_regfile (
      .clk              (clk),
      .rst              (core_rst),
      .rs1_addr         (rs1),
      .rs2_addr         (rs2),
      .rd_addr          (rd),
      .rd_wdata         (wb_data),
      .rd_write_enable  (rd_write_enable),
      .rs1_rdata        (rs1_data),
      .rs2_rdata        (rs2_data)
  );

  imm_gen u_imm_gen (
      .instr (instr),
      .imm_i (imm_i),
      .imm_s (imm_s),
      .imm_b (imm_b),
      .imm_u (imm_u)
  );

  always_comb begin
    unique case (imm_sel)
      IMM_I:   selected_imm = imm_i;
      IMM_S:   selected_imm = imm_s;
      IMM_B:   selected_imm = imm_b;
      IMM_U:   selected_imm = imm_u;
      default: selected_imm = imm_i;
    endcase
  end

  //*****************************************************
  // Scalar control and ALU control.
  control u_control (
      .opcode_i            (opcode),
      .funct3_i            (funct3),
      .jump                (jump),
      .branch              (branch),
      .mem_read            (mem_read),
      .mem_to_reg          (mem_to_reg),
      .alu_op              (alu_op),
      .mem_write           (mem_write),
      .alu_src             (alu_src),
      .reg_write           (reg_write),
      .imm_sel             (imm_sel),
      .main_decode_illegal (main_decode_illegal)
  );

  alu_control u_alu_control (
      .alu_op_i           (alu_op),
      .funct3_i           (funct3),
      .funct7_i           (funct7),
      .alu_sel            (alu_sel),
      .alu_decode_illegal (alu_decode_illegal)
  );

  mux2 #(
      .mux_width(32)
  ) u_alu_src_mux (
      .a   (rs2_data),
      .b   (selected_imm),
      .sel (alu_src),
      .y   (alu_b)
  );

  alu u_alu (
      .en      (cpu_run_en && !vec_busy && !simd_stream_active),
      .a       (rs1_data),
      .b       (alu_b),
      .alu_sel (alu_sel),
      .y       (alu_result),
      .is_zero (alu_is_zero)
  );

  //*****************************************************
  // Vector datapath modules.
  vector_regfile u_vector_regfile (
      .clk              (clk),
      .rst              (core_rst),
      .rs1_addr_i       (vreg_rs1_addr),
      .rs2_addr_i       (vreg_rs2_addr),
      .rd_addr_i        (vreg_rd_addr),
      .rs1_vec_o        (vreg_rs1_vec),
      .rs2_vec_o        (vreg_rs2_vec),
      .rd_vec_o         (vreg_rd_vec),
      .write_enable_i   (vreg_write_enable),
      .write_addr_i     (vreg_write_addr),
      .write_data_i     (vreg_write_data)
  );

  simd_alu_4lane u_simd_alu_4lane (
      .op             (simd_alu_op),
      .vl             (simd_vl),
      .tail_agnostic  (simd_tail_agnostic),
      .vs2_vec        (vreg_rs2_vec),
      .vs1_vec        (vreg_rs1_vec),
      .old_vd_vec     (vreg_rd_vec),
      .vd_vec         (simd_vd_result)
  );

  vector_control u_vector_control (
      .clk                    (clk),
      .rst                    (core_rst),
      .instr_execute_en_i     (instr_execute_en),
      .vec_op_i               (vec_op),
      .rd_i                   (rd),
      .rs1_i                  (rs1),
      .rs2_i                  (rs2),
      .rs1_data_i             (rs1_data),
      .v_vta_i                (v_vta),
      .vreg_rd_vec_i          (vreg_rd_vec),
      .simd_vd_result_i       (simd_vd_result),
      .data_mem_read_data_i   (data_mem_read_data),
      .vec_load_step_ready_i  (vec_load_step_ready),
      .vector_config_valid_o  (vector_config_valid),
      .vec_busy_o             (vec_busy),
      .vec_setvli_execute_o   (vec_setvli_execute),
      .vl_next_o              (vl_next),
      .vreg_rs1_addr_o        (vreg_rs1_addr),
      .vreg_rs2_addr_o        (vreg_rs2_addr),
      .vreg_rd_addr_o         (vreg_rd_addr),
      .vreg_write_enable_o    (vreg_write_enable),
      .vreg_write_addr_o      (vreg_write_addr),
      .vreg_write_data_o      (vreg_write_data),
      .simd_alu_op_o          (simd_alu_op),
      .simd_vl_o              (simd_vl),
      .simd_tail_agnostic_o   (simd_tail_agnostic),
      .vec_mem_req_o          (vec_mem_req),
      .vec_mem_write_en_o     (vec_mem_write_en),
      .vec_mem_addr_o         (vec_mem_addr),
      .vec_mem_write_data_o   (vec_mem_write_data),
      .vec_load_wb_valid_o    (vec_load_wb_valid),
      .vec_simd_wb_valid_o    (vec_simd_wb_valid)
  );

  //*****************************************************
  // PC target selection.
  assign jalr_target      = alu_result & 32'hFFFF_FFFE;
  assign bne_branch_taken = branch && !alu_is_zero;

  mux3 #(
      .WIDTH(32)
  ) u_pc_next_mux (
      .in0 (pc_plus4),
      .in1 (branch_target),
      .in2 (jalr_target),
      .sel ({jump, bne_branch_taken}),
      .out (pc_next)
  );

  //*****************************************************
  // Data memory.
  always_comb begin
    unique case (funct3)
      F3_LBU:  scalar_mem_access_size = MSIZE_B;
      F3_SH:   scalar_mem_access_size = MSIZE_H;
      default: scalar_mem_access_size = MSIZE_W;
    endcase
  end

  assign scalar_mem_req =
      ((mem_read | mem_write) && instr_execute_en && !is_vector_opcode);

  assign scalar_mem_write_en =
      (mem_write && instr_execute_en && cpu_run_en && !is_vector_opcode);

  assign scalar_mem_addr       = alu_result;
  assign scalar_mem_write_data = rs2_data;

  // One shared memory port. Since the CPU executes only one instruction stream,
  // core.sv selects scalar or vector access before the data_memory instance.
  always_comb begin
    if (vec_mem_req) begin
      mem_req_final        = 1'b1;
      mem_write_en_final   = vec_mem_write_en;
      mem_access_size_final= MSIZE_W;
      mem_addr_final       = vec_mem_addr;
      mem_write_data_final = vec_mem_write_data;
    end else begin
      mem_req_final        = scalar_mem_req;
      mem_write_en_final   = scalar_mem_write_en;
      mem_access_size_final= scalar_mem_access_size;
      mem_addr_final       = scalar_mem_addr;
      mem_write_data_final = scalar_mem_write_data;
    end
  end

  data_memory #(
      .DATA_MEM_BYTES(DATA_MEM_BYTES)
  ) u_data_memory (
      .clk                (clk),
      .rst                (core_rst),
      .data_mem_req            (mem_req_final),
      .data_mem_write_en       (mem_write_en_final),
      .data_mem_access_size    (mem_access_size_final),
      .data_mem_addr           (mem_addr_final),
      .data_mem_write_data     (mem_write_data_final),
      .data_mem_read_data (data_mem_read_data)
  );

  //*****************************************************
  // Scalar writeback.
  always_comb begin
    unique case (funct3)
      F3_LBU: begin
        unique case (alu_result[1:0])
          2'b00: load_data = {24'b0, data_mem_read_data[7:0]};
          2'b01: load_data = {24'b0, data_mem_read_data[15:8]};
          2'b10: load_data = {24'b0, data_mem_read_data[23:16]};
          2'b11: load_data = {24'b0, data_mem_read_data[31:24]};
        endcase
      end

      F3_LW: begin
        load_data = data_mem_read_data;
      end

      default: begin
        load_data = 32'b0;
      end
    endcase
  end

  mux3 #(
      .WIDTH(32)
  ) u_writeback_mux (
      .in0 (alu_result),
      .in1 (load_data),
      .in2 (pc_plus4),
      .sel (mem_to_reg),
      .out (scalar_wb_data)
  );

  assign scalar_like_wb_data =
      vec_setvli_execute ? {29'd0, vl_next} : scalar_wb_data;

  // Vector writeback source mux:
  //   0 = 32-bit vector load data from data memory
  //   1 = current 32-bit lane selected from the 128-bit SIMD result
  always_comb begin
    if (simd_stream_active) begin
      unique case (simd_stream_lane)
        2'd0: simd_lane_wb_data = simd_stream_payload[31:0];
        2'd1: simd_lane_wb_data = simd_stream_payload[63:32];
        2'd2: simd_lane_wb_data = simd_stream_payload[95:64];
        2'd3: simd_lane_wb_data = simd_stream_payload[127:96];
        default: simd_lane_wb_data = 32'd0;
      endcase
    end else begin
      // First SIMD word is available before simd_stream_payload is registered.
      simd_lane_wb_data = simd_vd_result[31:0];
    end
  end

  assign simd_stream_word_valid =
      vec_simd_wb_valid ||
      (simd_stream_active && (simd_stream_hold_count == 2'd0));

  assign vector_wb_from_simd = simd_stream_word_valid;
  assign vector_wb_valid     = vec_load_wb_valid || simd_stream_word_valid;

  assign vector_wb_data =
      vector_wb_from_simd ? simd_lane_wb_data : data_mem_read_data;

  // Final 2-to-1 mux: original scalar writeback data vs current 32-bit vector
  // writeback word. No 4-to-1 final mux is used.
  assign wb_data = vector_wb_valid ? vector_wb_data : scalar_like_wb_data;

  assign rd_write_enable =
      cpu_run_en && instr_execute_en && (rd != 5'd0) &&
      (reg_write || vec_setvli_execute) && !vec_busy && !simd_stream_active;

  assign scalar_wb_fire = rd_write_enable;

  // For vector loads, update one 32-bit load word every 4 cycles so the
  // unchanged stream_out.sv can output all four bytes from stable data_in.
  // Only debug streaming needs that 4-cycle hold; in normal mode each element
  // advances in a single cycle (~4x faster vector loads).
  assign vec_load_step_ready = !debug_stream_mode || (vec_load_hold_count == 2'd0);

  always_ff @(posedge clk or posedge core_rst) begin
    if (core_rst) begin
      vec_load_hold_count <= 2'd0;
    end else if (vec_load_wb_valid) begin
      vec_load_hold_count <= 2'd3;
    end else if (vec_load_hold_count != 2'd0) begin
      vec_load_hold_count <= vec_load_hold_count - 2'd1;
    end
  end

  // SIMD result serializer. The SIMD ALU produces 128 bits, but the existing
  // writeback/stream path is 32 bits. Lane 0 is emitted immediately, then the
  // next lane is emitted every 4 cycles. write_back_data remains stable between
  // pulses so stream_out can consume bytes [7:0], [15:8], [23:16], [31:24].
  // The serializer only runs in debug streaming mode. In normal mode the SIMD
  // ALU result is already committed to the vector regfile in one cycle, so the
  // ~16-cycle drain is skipped and the core resumes immediately.
  always_ff @(posedge clk or posedge core_rst) begin
    if (core_rst) begin
      simd_stream_active     <= 1'b0;
      simd_stream_payload    <= 128'd0;
      simd_stream_lane       <= 2'd0;
      simd_stream_hold_count <= 2'd0;
    end else if (vec_simd_wb_valid && debug_stream_mode) begin
      simd_stream_payload    <= simd_vd_result;
      simd_stream_active     <= 1'b1;
      simd_stream_lane       <= 2'd1;
      simd_stream_hold_count <= 2'd3;
    end else if (simd_stream_active) begin
      if (simd_stream_hold_count != 2'd0) begin
        simd_stream_hold_count <= simd_stream_hold_count - 2'd1;
      end else begin
        if (simd_stream_lane == 2'd3) begin
          simd_stream_active     <= 1'b0;
          simd_stream_lane       <= 2'd0;
          simd_stream_hold_count <= 2'd0;
        end else begin
          simd_stream_lane       <= simd_stream_lane + 2'd1;
          simd_stream_hold_count <= 2'd3;
        end
      end
    end
  end

  // Registered output for debug streaming. Either scalar writeback or vector
  // writeback makes write_back_valid high for one cycle. write_back_data is
  // not changed again until the next accepted scalar/vector word, so it stays
  // stable for stream_out.
  always_ff @(posedge clk or posedge core_rst) begin
    if (core_rst) begin
      write_back_data  <= 32'd0;
      write_back_valid <= 1'b0;
    end else begin
      write_back_valid <= 1'b0;

      if (scalar_wb_fire || vector_wb_valid) begin
        write_back_data  <= wb_data;
        write_back_valid <= 1'b1;
      end
    end
  end

  assign illegal_insn =
      decode_illegal && cpu_run_en && is_init && !vec_busy && !simd_stream_active;

endmodule
