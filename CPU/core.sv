module core #(
    parameter int IMEM_WORDS     = 256,
    parameter int DATA_MEM_BYTES = 1024,
    localparam int IMEM_AW       = $clog2(IMEM_WORDS)
) (
    input  logic        clk,
    input  logic        rst,
    input  logic        load_mode,
    input  logic        cpu_en,

    input  logic [7:0]  instr_byte_in,
    input  logic        instr_byte_valid,

    output logic        illegal_insn,
    output logic [31:0] write_back_data,
    output logic        write_back_valid
);
  import sc_pkg::*;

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
  logic        decode_illegal;

  logic [31:0] alu_b;
  logic [31:0] alu_result;
  logic        alu_is_zero;

  logic        bne_branch_taken;

  logic        data_mem_req;
  logic        data_mem_write_en;
  logic [1:0]  data_mem_access_size;
  logic [31:0] data_mem_read_data;
  logic [31:0] load_data;
  logic [31:0] wb_data;

  assign core_rst   = rst | load_mode;
  assign cpu_run_en       = cpu_en & ~load_mode;
  assign instr_execute_en = cpu_run_en && is_init && !decode_illegal;

  //*****************************************************
  // load instructions into instruction memory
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
      .rst       (rst),
      .wr_en     (imem_we & load_mode),
      .wr_addr   (imem_waddr),
      .wr_data   (imem_wdata),
      .cpu_addr  (pc),
      .cpu_rdata (instr)
  );

  //*****************************************************
  // decode instruction fields
  assign opcode = instr[6:0];
  assign rd     = instr[11:7];
  assign funct3 = instr[14:12];
  assign rs1    = instr[19:15];
  assign rs2    = instr[24:20];
  assign funct7 = instr[31:25];

  assign pc_plus4      = pc + 32'd4;
  assign branch_target = pc + imm_b;
  always_ff @(posedge clk or posedge core_rst) begin
    if (core_rst) begin
      pc <= 32'b0;
      is_init <= 1'b0;
    end else if (cpu_run_en && !decode_illegal && is_init) begin
      pc <= pc_next;
    end else if (cpu_run_en && !decode_illegal && !is_init) begin
      pc <= pc;
      is_init <= 1'b1;
    end else begin
      pc <= pc;
    end
  end

  regfile u_regfile (
      .clk             (clk),
      .rst             (core_rst),
      .rs1_addr        (rs1),
      .rs2_addr        (rs2),
      .rd_addr         (rd),
      .rd_wdata        (wb_data),
      .rd_write_enable (cpu_run_en && reg_write && instr_execute_en && (rd != 5'd0)),
      .rs1_rdata       (rs1_data),
      .rs2_rdata       (rs2_data),
      .write_back_valid (write_back_valid)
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
  // Flow control and ALU control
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

  assign decode_illegal = main_decode_illegal | alu_decode_illegal;

  //*****************************************************
  // ALU source mux
  mux2 #(
      .mux_width(32)
  ) u_alu_src_mux (
      .a   (rs2_data),
      .b   (selected_imm),
      .sel (alu_src),
      .y   (alu_b)
  );

  // ALU
  alu u_alu (
      .en      (cpu_run_en),
      .a       (rs1_data),
      .b       (alu_b),
      .alu_sel (alu_sel),
      .y       (alu_result),
      .is_zero (alu_is_zero)
  );



  //*****************************************************
  // update PC
  assign jalr_target      = alu_result & 32'hFFFF_FFFE; //Mask off the least significant bit to ensure the target address is even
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
  // Memory
  always_comb begin
    unique case (funct3)
      F3_LBU:  data_mem_access_size = MSIZE_B;
      F3_SH:   data_mem_access_size = MSIZE_H;
      default: data_mem_access_size = MSIZE_W;
    endcase
  end

  assign data_mem_req      = (mem_read | mem_write) && instr_execute_en;
  assign data_mem_write_en = mem_write && instr_execute_en && cpu_run_en;

  data_memory #(
      .DATA_MEM_BYTES(DATA_MEM_BYTES)
  ) u_data_memory (
      .clk                  (clk),
      .rst                  (core_rst),
      .data_mem_req         (data_mem_req),
      .data_mem_write_en    (data_mem_write_en),
      .data_mem_access_size (data_mem_access_size),
      .data_mem_addr        (alu_result),
      .data_mem_write_data  (rs2_data),
      .data_mem_read_data   (data_mem_read_data)
  );


  //*****************************************************
  // Write back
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
      .out (wb_data)
  );

  always_ff @( posedge clk ) begin
    write_back_data <= cpu_run_en ? wb_data : write_back_data;
  end

  assign illegal_insn      = decode_illegal && cpu_run_en && is_init;

endmodule