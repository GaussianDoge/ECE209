`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// Minimal bring-up testbench for chip_top.
//
// Reduced version of core_tb.sv whose program fits a 32-word instruction
// memory (IMEM_WORDS = 32), so chip_top can be synthesized with the smallest
// power-of-2 IMEM. The CPU hardware still supports every instruction; this
// program just exercises each supported instruction once, in a simple
// scenario, instead of the multi-scenario coverage of core_tb.sv.
//
// This build prioritizes full vl = 4 vector coverage (all four SIMD lanes)
// and one instruction from each scalar type:
//   U-type : LUI        I-type : ADDI       R-type : AND
//   S-type : SW         Load   : LW         B-type : BNE        JALR
//   Vector : VSETVLI, VLE32, VSE32, VADD/VSUB/VAND/VOR.VV  (vl = 4)
//
// Program is 30 instructions (words 0..29); words 30-31 are left unloaded so
// the CPU halts on an all-zero (illegal) fetch. The full 79-instruction test
// in core_tb.sv covers the remaining scalar instructions (ORI/SLTIU/SUB/SRA/
// SH/LBU) and multi-scenario branch/loop cases.
// ---------------------------------------------------------------------------

module core_tb_short;

  localparam int IMEM_WORDS     = 32;
  localparam int DATA_MEM_BYTES = 64;

  logic        clk;
  logic        rst;
  logic        load_mode;
  logic        cpu_en;
  logic        debug_stream_mode;

  logic [7:0]  instr_byte_in;
  logic        instr_byte_valid;
  logic [7:0]  stream_data_out;
  logic        stream_valid_out;

  logic [31:0] expected_stream_words[$];
  logic [31:0] stream_word_build;
  logic [7:0]  stream_data_d1;
  logic        stream_valid_d1;
  int unsigned stream_byte_count;
  int unsigned stream_word_index;

  logic        stream_check_enable;
  int unsigned unexpected_normal_stream_count;

  supply1 VDD;
  supply0 VSS;

  int fail_count;

  assign cpu_en = (!rst && !load_mode);

  chip_top #(
      .IMEM_WORDS     (IMEM_WORDS),
      .DATA_MEM_BYTES (DATA_MEM_BYTES)
  ) dut (
      .VDD              (VDD),
      .VSS              (VSS),
      .clk              (clk),
      .rst              (rst),
      .load_mode        (load_mode),
      .cpu_en           (cpu_en),
      .debug_stream_mode(debug_stream_mode),

      .instr_byte_in    (instr_byte_in),
      .instr_byte_valid (instr_byte_valid),

      .stream_data_out  (stream_data_out),
      .stream_valid_out (stream_valid_out)
  );

  initial begin
    clk = 1'b0;
    forever #5ns clk = ~clk;
  end

  // Check stream_out one clk cycle after the DUT drives valid/data.
  task automatic check_stream_byte_next_cycle(input logic [7:0] actual_byte);
    logic [31:0] expected_word;
    logic [7:0]  expected_byte;
    begin
      if (stream_word_index >= expected_stream_words.size()) begin
        $error("stream_out unexpected extra byte: word[%0d] byte[%0d] got 0x%02h",
               stream_word_index, stream_byte_count, actual_byte);
        fail_count++;
      end else begin
        expected_word = expected_stream_words[stream_word_index];
        expected_byte = expected_word[8*stream_byte_count +: 8];

        if (actual_byte !== expected_byte) begin
          $error("stream_out byte next-cycle check FAIL: word[%0d] byte[%0d] got 0x%02h, expected 0x%02h",
                 stream_word_index, stream_byte_count, actual_byte, expected_byte);
          fail_count++;
        end else begin
          $display("[%0t] stream_out byte next-cycle check PASS: word[%0d] byte[%0d] = 0x%02h",
                   $time, stream_word_index, stream_byte_count, actual_byte);
        end

        stream_word_build[8*stream_byte_count +: 8] = actual_byte;

        if (stream_byte_count == 3) begin
          expect_equal($sformatf("stream_out word[%0d] next-cycle", stream_word_index),
                       stream_word_build,
                       expected_word);
          stream_word_build = 32'b0;
          stream_byte_count = 0;
          stream_word_index++;
        end else begin
          stream_byte_count++;
        end
      end
    end
  endtask

  always @(posedge clk) begin
    #1;

    if (rst || load_mode) begin
      stream_word_build = 32'b0;
      stream_byte_count = 0;
      stream_word_index = 0;
      stream_data_d1    = 8'b0;
      stream_valid_d1   = 1'b0;
    end else begin
      if (stream_check_enable) begin
        if (stream_valid_d1) begin
          check_stream_byte_next_cycle(stream_data_d1);
        end
      end else begin
        if (stream_valid_d1 !== 1'b0) begin
          $error("stream_out unexpected valid while debug_stream_mode is disabled: valid=%b data=0x%02h",
                 stream_valid_d1, stream_data_d1);
          fail_count++;
          unexpected_normal_stream_count++;
        end
      end

      stream_data_d1  = stream_data_out;
      stream_valid_d1 = stream_valid_out;
    end
  end

  localparam logic [6:0] OPC_LUI    = 7'b0110111;
  localparam logic [6:0] OPC_OP_IMM = 7'b0010011;
  localparam logic [6:0] OPC_OP_R   = 7'b0110011;
  localparam logic [6:0] OPC_LOAD   = 7'b0000011;
  localparam logic [6:0] OPC_STORE  = 7'b0100011;
  localparam logic [6:0] OPC_BRANCH = 7'b1100011;
  localparam logic [6:0] OPC_JALR   = 7'b1100111;
  localparam logic [6:0] OPC_VLOAD  = 7'b0000111;
  localparam logic [6:0] OPC_VSTORE = 7'b0100111;
  localparam logic [6:0] OPC_VECTOR = 7'b1010111;

  localparam logic [2:0] V_WIDTH_32 = 3'b110;
  localparam logic [2:0] V_F3_OPIVV = 3'b000;
  localparam logic [2:0] V_F3_CFG   = 3'b111;

  localparam logic [5:0] V_F6_ADD = 6'b000000;
  localparam logic [5:0] V_F6_SUB = 6'b000010;
  localparam logic [5:0] V_F6_AND = 6'b001001;
  localparam logic [5:0] V_F6_OR  = 6'b001010;

  localparam logic [10:0] VTYPE_E32_M1_TA_MA = 11'h0D0;

  localparam logic [2:0] F3_ADDI  = 3'b000;
  localparam logic [2:0] F3_ORI   = 3'b110;
  localparam logic [2:0] F3_SLTIU = 3'b011;
  localparam logic [2:0] F3_SRA   = 3'b101;
  localparam logic [2:0] F3_SUB   = 3'b000;
  localparam logic [2:0] F3_AND   = 3'b111;
  localparam logic [2:0] F3_LBU   = 3'b100;
  localparam logic [2:0] F3_LW    = 3'b010;
  localparam logic [2:0] F3_SH    = 3'b001;
  localparam logic [2:0] F3_SW    = 3'b010;
  localparam logic [2:0] F3_BNE   = 3'b001;
  localparam logic [2:0] F3_JALR  = 3'b000;

  localparam logic [6:0] F7_SRA   = 7'b0100000;
  localparam logic [6:0] F7_SUB   = 7'b0100000;
  localparam logic [6:0] F7_AND   = 7'b0000000;

  function automatic logic [31:0] enc_r (
      input logic [6:0] funct7,
      input logic [4:0] rs2,
      input logic [4:0] rs1,
      input logic [2:0] funct3,
      input logic [4:0] rd
  );
    enc_r = {funct7, rs2, rs1, funct3, rd, OPC_OP_R};
  endfunction

  function automatic logic [31:0] enc_i (
      input logic [11:0] imm,
      input logic [4:0]  rs1,
      input logic [2:0]  funct3,
      input logic [4:0]  rd,
      input logic [6:0]  opcode
  );
    enc_i = {imm, rs1, funct3, rd, opcode};
  endfunction

  function automatic logic [31:0] enc_s (
      input logic [11:0] imm,
      input logic [4:0]  rs2,
      input logic [4:0]  rs1,
      input logic [2:0]  funct3
  );
    enc_s = {imm[11:5], rs2, rs1, funct3, imm[4:0], OPC_STORE};
  endfunction

  function automatic logic [31:0] enc_b (
      input logic signed [12:0] imm,
      input logic [4:0]         rs2,
      input logic [4:0]         rs1,
      input logic [2:0]         funct3
  );
    enc_b = {
      imm[12],
      imm[10:5],
      rs2,
      rs1,
      funct3,
      imm[4:1],
      imm[11],
      OPC_BRANCH
    };
  endfunction

  function automatic logic [31:0] enc_u (
      input logic [19:0] imm20,
      input logic [4:0]  rd,
      input logic [6:0]  opcode
  );
    enc_u = {imm20, rd, opcode};
  endfunction

  function automatic logic [31:0] enc_vsetvli (
      input logic [4:0]   rd,
      input logic [4:0]   rs1,
      input logic [10:0]  vtype_zimm
  );
    enc_vsetvli = {1'b0, vtype_zimm, rs1, V_F3_CFG, rd, OPC_VECTOR};
  endfunction

  function automatic logic [31:0] enc_vle32 (
      input logic [4:0] vd,
      input logic [4:0] rs1
  );
    enc_vle32 = {3'b000, 1'b0, 2'b00, 1'b1, 5'b00000, rs1, V_WIDTH_32, vd, OPC_VLOAD};
  endfunction

  function automatic logic [31:0] enc_vse32 (
      input logic [4:0] vs3,
      input logic [4:0] rs1
  );
    enc_vse32 = {3'b000, 1'b0, 2'b00, 1'b1, 5'b00000, rs1, V_WIDTH_32, vs3, OPC_VSTORE};
  endfunction

  function automatic logic [31:0] enc_vv (
      input logic [5:0] funct6,
      input logic [4:0] vd,
      input logic [4:0] vs2,
      input logic [4:0] vs1
  );
    enc_vv = {funct6, 1'b1, vs2, vs1, V_F3_OPIVV, vd, OPC_VECTOR};
  endfunction

  function automatic logic [31:0] read_reg(input int unsigned reg_index);
    begin
`ifdef RTL_SIM
      if (reg_index == 0) begin
        read_reg = 32'b0;
      end else begin
        read_reg = dut.u_core.u_regfile.regs[reg_index];
      end
`else
      read_reg = 32'hxxxx_xxxx;
`endif
    end
  endfunction

  function automatic logic [127:0] read_vreg(input int unsigned vreg_index);
    begin
`ifdef RTL_SIM
      if (vreg_index < 4) begin
        read_vreg = dut.u_core.u_vector_regfile.vreg[vreg_index];
      end else begin
        read_vreg = 128'hxxxx_xxxx_xxxx_xxxx_xxxx_xxxx_xxxx_xxxx;
      end
`else
      read_vreg = 128'hxxxx_xxxx_xxxx_xxxx_xxxx_xxxx_xxxx_xxxx;
`endif
    end
  endfunction

  task automatic expect_equal_128(
      input string        name,
      input logic [127:0] got,
      input logic [127:0] expected
  );
    begin
      if (got !== expected) begin
        $error("%s FAIL: got 0x%032h, expected 0x%032h", name, got, expected);
        fail_count++;
      end else begin
        $display("%s PASS: 0x%032h", name, got);
      end
    end
  endtask

  task automatic expect_equal(
      input string       name,
      input logic [31:0] got,
      input logic [31:0] expected
  );
    begin
      if (got !== expected) begin
        $error("%s FAIL: got 0x%08h, expected 0x%08h", name, got, expected);
        fail_count++;
      end else begin
        $display("%s PASS: 0x%08h", name, got);
      end
    end
  endtask

  task automatic expect_stream_word(input logic [31:0] expected_word);
    begin
      expected_stream_words.push_back(expected_word);
    end
  endtask

  task automatic check_stream_sequence();
    int unsigned timeout_cycles;
    begin
      timeout_cycles = 0;
      while ((stream_word_index < expected_stream_words.size()) &&
             (timeout_cycles < 2000)) begin
        @(posedge clk);
        timeout_cycles++;
      end

      @(posedge clk);
      #1500ps;

      $display("--------------------------------------------------");
      $display("Checking stream_out completion");

      if (timeout_cycles >= 2000) begin
        $error("stream_out timeout: checked %0d word(s), expected %0d word(s)",
               stream_word_index, expected_stream_words.size());
        fail_count++;
      end

      if (stream_byte_count != 0) begin
        $error("stream_out ended with an incomplete word: %0d byte(s) captured",
               stream_byte_count);
        fail_count++;
      end

      if (stream_word_index != expected_stream_words.size()) begin
        $error("stream_out word count FAIL: checked %0d word(s), expected %0d word(s)",
               stream_word_index, expected_stream_words.size());
        fail_count++;
      end else begin
        $display("stream_out word count PASS: checked %0d word(s)", stream_word_index);
      end
    end
  endtask

  task automatic load_instruction(input logic [31:0] instr);
    begin
      @(negedge clk);
      instr_byte_valid = 1'b1;
      instr_byte_in    = instr[7:0];

      @(negedge clk);
      instr_byte_in    = instr[15:8];

      @(negedge clk);
      instr_byte_in    = instr[23:16];

      @(negedge clk);
      instr_byte_in    = instr[31:24];

      @(negedge clk);
      instr_byte_valid = 1'b0;
      instr_byte_in    = 8'h00;
    end
  endtask

  task automatic wait_until_cpu_ready_for_next_instr();
    begin
`ifdef RTL_SIM
      #1;
      while (debug_stream_mode && dut.debug_stream_stall) begin
        @(negedge clk);
        #1;
      end
`endif
    end
  endtask

  task automatic check_instr_step(
      input string       instr_name,
      input logic [31:0] expected_pc_before,
      input logic [31:0] expected_wb_data,
      input bit          check_wb,
      input int unsigned reg_index,
      input logic [31:0] expected_reg_value,
      input bit          check_reg,
      input logic [31:0] expected_pc_after
  );
    begin
      wait_until_cpu_ready_for_next_instr();
      #1;

      $display("--------------------------------------------------");
      $display("[%0t] Checking %s", $time, instr_name);
`ifdef RTL_SIM
      $display("PC before = 0x%08h, internal write_back_data = 0x%08h",
               dut.u_core.pc, dut.u_core.write_back_data);
      expect_equal({instr_name, " PC before"}, dut.u_core.pc, expected_pc_before);
`else
      $display("Top-level write_back_data is not exposed; checking stream output instead.");
`endif

      if (check_wb) begin
`ifdef RTL_SIM
        expect_equal({instr_name, " internal write_back_data"},
                     dut.u_core.write_back_data,
                     expected_wb_data);
`endif
      end

      @(posedge clk);
      #1;

`ifdef RTL_SIM
      $display("PC after  = 0x%08h", dut.u_core.pc);
      expect_equal({instr_name, " PC after"}, dut.u_core.pc, expected_pc_after);

      if (check_reg) begin
        expect_equal({instr_name, " regfile x", $sformatf("%0d", reg_index)},
                     read_reg(reg_index),
                     expected_reg_value);
      end
`endif

      @(negedge clk);
    end
  endtask

  task automatic check_vector_step(
      input string        instr_name,
      input logic [31:0]  expected_pc_before,
      input logic [31:0]  expected_pc_after,
      input bit           check_vreg,
      input int unsigned  vreg_index,
      input logic [127:0] expected_vreg_value
  );
    int unsigned timeout_cycles;
    begin
      wait_until_cpu_ready_for_next_instr();
      #1;

      $display("--------------------------------------------------");
      $display("[%0t] Checking %s", $time, instr_name);

`ifdef RTL_SIM
      $display("PC before = 0x%08h", dut.u_core.pc);
      expect_equal({instr_name, " PC before"}, dut.u_core.pc, expected_pc_before);
`else
      $display("RTL internal PC/vector regs are not exposed; checking stream output instead.");
`endif

      timeout_cycles = 0;

`ifdef RTL_SIM
      while ((dut.u_core.pc !== expected_pc_after) && (timeout_cycles < 1000)) begin
        @(posedge clk);
        #1;
        timeout_cycles++;
      end

      if (timeout_cycles >= 1000) begin
        $error("%s timeout waiting for PC after = 0x%08h", instr_name, expected_pc_after);
        fail_count++;
      end

      $display("PC after  = 0x%08h", dut.u_core.pc);
      expect_equal({instr_name, " PC after"}, dut.u_core.pc, expected_pc_after);

      if (check_vreg) begin
        expect_equal_128({instr_name, " vreg", $sformatf("%0d", vreg_index)},
                         read_vreg(vreg_index),
                         expected_vreg_value);
      end
`else
      repeat (80) @(posedge clk);
      #1;
`endif

      @(negedge clk);
    end
  endtask

  task automatic clear_stream_monitor_state();
    begin
      expected_stream_words.delete();
      stream_word_build              = 32'b0;
      stream_data_d1                 = 8'b0;
      stream_valid_d1                = 1'b0;
      stream_byte_count              = 0;
      stream_word_index              = 0;
      unexpected_normal_stream_count = 0;
    end
  endtask

  // -------------------------------------------------------------------------
  // 30-instruction program (words 0..29), fits a 32-word IMEM.
  // Data memory map (vl = 4, four elements per vector, DATA_MEM_BYTES = 64):
  //   0x00      : scalar SW/LW scratch
  //   0x10-0x1F : vector A = [5, 5, 5, 5]
  //   0x20-0x2F : vector B = [2, 2, 2, 2]
  //   0x30-0x3F : vector C result
  // -------------------------------------------------------------------------
  task automatic load_test_program();
    begin
      @(negedge clk);
      load_mode = 1'b1;

      $display("[%0t] Start loading instructions: rst=%b load_mode=%b cpu_en=%b debug_stream_mode=%b",
               $time, rst, load_mode, cpu_en, debug_stream_mode);

      // ----- Scalar instructions (one per type) -----
      load_instruction(enc_u(20'h00012, 5'd1, OPC_LUI));                   // 0x00: LUI  x1 = 0x00012000   (U)
      load_instruction(enc_i(12'h00F, 5'd1, F3_ADDI, 5'd2, OPC_OP_IMM));   // 0x04: ADDI x2 = 0x0001200F   (I)
      load_instruction(enc_r(F7_AND, 5'd2, 5'd1, F3_AND, 5'd3));           // 0x08: AND  x3 = x1 & x2 = 0x00012000  (R)
      load_instruction(enc_i(12'd4,  5'd0, F3_ADDI, 5'd6, OPC_OP_IMM));    // 0x0C: ADDI x6 = 4  (vector AVL)
      load_instruction(enc_s(12'd0, 5'd3, 5'd0, F3_SW));                   // 0x10: SW   mem[0] = x3 = 0x00012000  (S)
      load_instruction(enc_i(12'd0, 5'd0, F3_LW, 5'd4, OPC_LOAD));         // 0x14: LW   x4 = mem[0] = 0x00012000  (Load)
      load_instruction(enc_i(12'h020, 5'd0, F3_ADDI, 5'd11, OPC_OP_IMM));  // 0x18: ADDI x11 = 0x20 (JALR target)
      load_instruction(enc_i(12'd0, 5'd11, F3_JALR, 5'd10, OPC_JALR));     // 0x1C: JALR x10 = 0x20, jump 0x20    (JALR)
      load_instruction(enc_b(-13'sd4, 5'd0, 5'd0, F3_BNE));                // 0x20: BNE  x0,x0 -> not taken       (B)

      // ----- Vector setup (vl = 4) -----
      load_instruction(enc_i(12'd16, 5'd0, F3_ADDI, 5'd24, OPC_OP_IMM));   // 0x24: ADDI x24 = base A = 0x10
      load_instruction(enc_i(12'd32, 5'd0, F3_ADDI, 5'd25, OPC_OP_IMM));   // 0x28: ADDI x25 = base B = 0x20
      load_instruction(enc_i(12'd48, 5'd0, F3_ADDI, 5'd26, OPC_OP_IMM));   // 0x2C: ADDI x26 = base C = 0x30
      load_instruction(enc_i(12'd5,  5'd0, F3_ADDI, 5'd20, OPC_OP_IMM));   // 0x30: ADDI x20 = 5  (A element value)
      load_instruction(enc_s(12'd0,  5'd20, 5'd24, F3_SW));                // 0x34: SW   A[0] = 5
      load_instruction(enc_s(12'd4,  5'd20, 5'd24, F3_SW));                // 0x38: SW   A[1] = 5
      load_instruction(enc_s(12'd8,  5'd20, 5'd24, F3_SW));                // 0x3C: SW   A[2] = 5
      load_instruction(enc_s(12'd12, 5'd20, 5'd24, F3_SW));                // 0x40: SW   A[3] = 5
      load_instruction(enc_i(12'd2,  5'd0, F3_ADDI, 5'd20, OPC_OP_IMM));   // 0x44: ADDI x20 = 2  (B element value)
      load_instruction(enc_s(12'd0,  5'd20, 5'd25, F3_SW));                // 0x48: SW   B[0] = 2
      load_instruction(enc_s(12'd4,  5'd20, 5'd25, F3_SW));                // 0x4C: SW   B[1] = 2
      load_instruction(enc_s(12'd8,  5'd20, 5'd25, F3_SW));                // 0x50: SW   B[2] = 2
      load_instruction(enc_s(12'd12, 5'd20, 5'd25, F3_SW));                // 0x54: SW   B[3] = 2

      // ----- Vector instructions (vl = 4) -----
      load_instruction(enc_vsetvli(5'd5, 5'd6, VTYPE_E32_M1_TA_MA));       // 0x58: VSETVLI vl = min(x6,4)=4, x5 = 4
      load_instruction(enc_vle32(5'd1, 5'd24));                            // 0x5C: VLE32   v1 = A = [5,5,5,5]
      load_instruction(enc_vle32(5'd2, 5'd25));                            // 0x60: VLE32   v2 = B = [2,2,2,2]
      load_instruction(enc_vv(V_F6_ADD, 5'd3, 5'd1, 5'd2));                // 0x64: VADD.VV v3 = v1 + v2 = [7,7,7,7]
      load_instruction(enc_vse32(5'd3, 5'd26));                            // 0x68: VSE32   C = v3 = [7,7,7,7]
      load_instruction(enc_vv(V_F6_SUB, 5'd3, 5'd1, 5'd2));                // 0x6C: VSUB.VV v3 = v1 - v2 = [3,3,3,3]
      load_instruction(enc_vv(V_F6_AND, 5'd3, 5'd1, 5'd2));                // 0x70: VAND.VV v3 = v1 & v2 = [0,0,0,0]
      load_instruction(enc_vv(V_F6_OR,  5'd3, 5'd1, 5'd2));                // 0x74: VOR.VV  v3 = v1 | v2 = [7,7,7,7]

      // Words 30-31 are left unloaded; the CPU halts on the all-zero fetch.

      @(negedge clk);
      instr_byte_valid = 1'b0;
      instr_byte_in    = 8'h00;

      @(negedge clk);
      load_mode = 1'b0;

      @(negedge clk);
    end
  endtask

  // -------------------------------------------------------------------------
  // Expected debug-stream words for the shortened program. One word per
  // instruction that writes a non-x0 register; vector loads stream each loaded
  // element and vector ALU ops stream each 32-bit result lane.
  // -------------------------------------------------------------------------
  task automatic setup_expected_debug_stream();
    begin
      expected_stream_words.delete();

      // One word per non-x0 writeback. Scalar section.
      expect_stream_word(32'h00012000); // 0x00: LUI  x1
      expect_stream_word(32'h0001200F); // 0x04: ADDI x2
      expect_stream_word(32'h00012000); // 0x08: AND  x3
      expect_stream_word(32'h00000004); // 0x0C: ADDI x6
      expect_stream_word(32'h00012000); // 0x14: LW   x4
      expect_stream_word(32'h00000020); // 0x18: ADDI x11
      expect_stream_word(32'h00000020); // 0x1C: JALR x10 = PC + 4

      // Vector base-address setup (ADDI writes).
      expect_stream_word(32'h00000010); // 0x24: x24 = base A
      expect_stream_word(32'h00000020); // 0x28: x25 = base B
      expect_stream_word(32'h00000030); // 0x2C: x26 = base C
      expect_stream_word(32'h00000005); // 0x30: x20 = 5  (A value)
      expect_stream_word(32'h00000002); // 0x44: x20 = 2  (B value)

      expect_stream_word(32'h00000004); // 0x58: VSETVLI writes x5 = vl = 4

      // Vector loads stream vl = 4 elements each.
      expect_stream_word(32'h00000005); // 0x5C: VLE32 v1 = A[0]
      expect_stream_word(32'h00000005); //       VLE32 v1 = A[1]
      expect_stream_word(32'h00000005); //       VLE32 v1 = A[2]
      expect_stream_word(32'h00000005); //       VLE32 v1 = A[3]
      expect_stream_word(32'h00000002); // 0x60: VLE32 v2 = B[0]
      expect_stream_word(32'h00000002); //       VLE32 v2 = B[1]
      expect_stream_word(32'h00000002); //       VLE32 v2 = B[2]
      expect_stream_word(32'h00000002); //       VLE32 v2 = B[3]

      // Vector ALU ops stream all 4 lanes; vl = 4 so every lane is a result.
      expect_stream_word(32'h00000007); // 0x64: VADD = 5 + 2
      expect_stream_word(32'h00000007);
      expect_stream_word(32'h00000007);
      expect_stream_word(32'h00000007);

      expect_stream_word(32'h00000003); // 0x6C: VSUB = 5 - 2
      expect_stream_word(32'h00000003);
      expect_stream_word(32'h00000003);
      expect_stream_word(32'h00000003);

      expect_stream_word(32'h00000000); // 0x70: VAND = 5 & 2
      expect_stream_word(32'h00000000);
      expect_stream_word(32'h00000000);
      expect_stream_word(32'h00000000);

      expect_stream_word(32'h00000007); // 0x74: VOR = 5 | 2
      expect_stream_word(32'h00000007);
      expect_stream_word(32'h00000007);
      expect_stream_word(32'h00000007);
    end
  endtask

  task automatic run_core_instruction_checks(input string phase_name);
    begin
`ifdef RTL_SIM
      $display("[%0t] Start CPU run (%s): rst=%b load_mode=%b cpu_en=%b debug_stream_mode=%b pc=0x%08h",
               $time, phase_name, rst, load_mode, cpu_en, debug_stream_mode, dut.u_core.pc);
`else
      $display("[%0t] Start CPU run (%s): rst=%b load_mode=%b cpu_en=%b debug_stream_mode=%b",
               $time, phase_name, rst, load_mode, cpu_en, debug_stream_mode);
`endif

      // ----- Scalar instruction checks (one per type) -----
      check_instr_step($sformatf("%s LUI x1", phase_name),    32'h00000000, 32'h00012000, 1, 1, 32'h00012000, 1, 32'h00000004);
      check_instr_step($sformatf("%s ADDI x2", phase_name),   32'h00000004, 32'h0001200F, 1, 2, 32'h0001200F, 1, 32'h00000008);
      check_instr_step($sformatf("%s AND x3", phase_name),    32'h00000008, 32'h00012000, 1, 3, 32'h00012000, 1, 32'h0000000C);
      check_instr_step($sformatf("%s ADDI x6", phase_name),   32'h0000000C, 32'h00000004, 1, 6, 32'h00000004, 1, 32'h00000010);
      check_instr_step($sformatf("%s SW mem[0]", phase_name), 32'h00000010, 32'h00000000, 0, 0, 32'h00000000, 0, 32'h00000014);
      check_instr_step($sformatf("%s LW x4", phase_name),     32'h00000014, 32'h00012000, 1, 4, 32'h00012000, 1, 32'h00000018);
      check_instr_step($sformatf("%s ADDI x11", phase_name),  32'h00000018, 32'h00000020, 1, 11, 32'h00000020, 1, 32'h0000001C);
      check_instr_step($sformatf("%s JALR x10", phase_name),  32'h0000001C, 32'h00000020, 1, 10, 32'h00000020, 1, 32'h00000020);
      check_instr_step($sformatf("%s BNE not taken", phase_name), 32'h00000020, 32'h00000000, 0, 0, 32'h00000000, 0, 32'h00000024);

      // ----- Vector setup checks -----
      check_instr_step($sformatf("%s VECTOR setup x24 = base A", phase_name), 32'h00000024, 32'd16, 1, 24, 32'd16, 1, 32'h00000028);
      check_instr_step($sformatf("%s VECTOR setup x25 = base B", phase_name), 32'h00000028, 32'd32, 1, 25, 32'd32, 1, 32'h0000002C);
      check_instr_step($sformatf("%s VECTOR setup x26 = base C", phase_name), 32'h0000002C, 32'd48, 1, 26, 32'd48, 1, 32'h00000030);
      check_instr_step($sformatf("%s VECTOR A value", phase_name),            32'h00000030, 32'd5,  1, 20, 32'd5,  1, 32'h00000034);
      check_instr_step($sformatf("%s VECTOR store A0", phase_name),           32'h00000034, 32'd0,  0, 0,  32'd0,  0, 32'h00000038);
      check_instr_step($sformatf("%s VECTOR store A1", phase_name),           32'h00000038, 32'd0,  0, 0,  32'd0,  0, 32'h0000003C);
      check_instr_step($sformatf("%s VECTOR store A2", phase_name),           32'h0000003C, 32'd0,  0, 0,  32'd0,  0, 32'h00000040);
      check_instr_step($sformatf("%s VECTOR store A3", phase_name),           32'h00000040, 32'd0,  0, 0,  32'd0,  0, 32'h00000044);
      check_instr_step($sformatf("%s VECTOR B value", phase_name),            32'h00000044, 32'd2,  1, 20, 32'd2,  1, 32'h00000048);
      check_instr_step($sformatf("%s VECTOR store B0", phase_name),           32'h00000048, 32'd0,  0, 0,  32'd0,  0, 32'h0000004C);
      check_instr_step($sformatf("%s VECTOR store B1", phase_name),           32'h0000004C, 32'd0,  0, 0,  32'd0,  0, 32'h00000050);
      check_instr_step($sformatf("%s VECTOR store B2", phase_name),           32'h00000050, 32'd0,  0, 0,  32'd0,  0, 32'h00000054);
      check_instr_step($sformatf("%s VECTOR store B3", phase_name),           32'h00000054, 32'd0,  0, 0,  32'd0,  0, 32'h00000058);

      check_instr_step($sformatf("%s VSETVLI x5, x6, e32, m1, ta, ma", phase_name),
                       32'h00000058, 32'd4, 1, 5, 32'd4, 1, 32'h0000005C);

      // ----- Vector instruction checks (vl = 4) -----
      check_vector_step($sformatf("%s VLE32 v1, (x24)", phase_name),
                        32'h0000005C, 32'h00000060, 1, 1, {32'd5, 32'd5, 32'd5, 32'd5});
      check_vector_step($sformatf("%s VLE32 v2, (x25)", phase_name),
                        32'h00000060, 32'h00000064, 1, 2, {32'd2, 32'd2, 32'd2, 32'd2});

      check_vector_step($sformatf("%s VADD.VV v3, v1, v2", phase_name),
                        32'h00000064, 32'h00000068, 1, 3, {32'd7, 32'd7, 32'd7, 32'd7});
      check_vector_step($sformatf("%s VSE32 add result", phase_name),
                        32'h00000068, 32'h0000006C, 0, 0, 128'd0);

      check_vector_step($sformatf("%s VSUB.VV v3, v1, v2", phase_name),
                        32'h0000006C, 32'h00000070, 1, 3, {32'd3, 32'd3, 32'd3, 32'd3});
      check_vector_step($sformatf("%s VAND.VV v3, v1, v2", phase_name),
                        32'h00000070, 32'h00000074, 1, 3, {32'd0, 32'd0, 32'd0, 32'd0});
      check_vector_step($sformatf("%s VOR.VV v3, v1, v2", phase_name),
                        32'h00000074, 32'h00000078, 1, 3, {32'd7, 32'd7, 32'd7, 32'd7});
    end
  endtask

  task automatic apply_reset(input bit debug_mode_value);
    begin
      @(negedge clk);
      rst               = 1'b1;
      load_mode         = 1'b0;
      debug_stream_mode = debug_mode_value;
      instr_byte_valid  = 1'b0;
      instr_byte_in     = 8'h00;

      repeat (4) @(negedge clk);
      rst = 1'b0;
      @(negedge clk);
    end
  endtask

  initial begin
    `ifdef FSDB
      $fsdbDumpfile("waveform.fsdb");
      $fsdbDumpvars(0, core_tb_short);
      $fsdbDumpMDA();
    `else
      $dumpfile("waveform.fsdb");
      $dumpvars(0, core_tb_short);
    `endif

    fail_count                     = 0;
    stream_check_enable            = 1'b0;
    unexpected_normal_stream_count = 0;
    clear_stream_monitor_state();

    rst               = 1'b1;
    load_mode         = 1'b0;
    debug_stream_mode = 1'b0;
    instr_byte_in     = 8'h00;
    instr_byte_valid  = 1'b0;

    $display("==================================================");
    $display("PHASE 1: DEBUG MODE 1 - STREAM CHECK");
    $display("==================================================");

    apply_reset(1'b1);
    load_test_program();

    clear_stream_monitor_state();
    setup_expected_debug_stream();
    stream_check_enable = 1'b1;

    run_core_instruction_checks("DEBUG1");
    check_stream_sequence();

    stream_check_enable = 1'b0;

    $display("==================================================");
    $display("PHASE 2: DEBUG MODE 2 - RESET REPEAT STREAM CHECK");
    $display("==================================================");

    clear_stream_monitor_state();
    apply_reset(1'b1);
    load_test_program();

    setup_expected_debug_stream();
    stream_check_enable = 1'b1;

    run_core_instruction_checks("DEBUG2");
    check_stream_sequence();

    stream_check_enable = 1'b0;

    $display("==================================================");
    $display("PHASE 3: NORMAL MODE AFTER RESET");
    $display("==================================================");

    clear_stream_monitor_state();
    apply_reset(1'b0);
    load_test_program();

    stream_check_enable = 1'b0;
    run_core_instruction_checks("NORMAL");

    repeat (8) @(posedge clk);
    #1;

    if (unexpected_normal_stream_count == 0) begin
      $display("NORMAL mode stream_out idle PASS");
    end else begin
      $error("NORMAL mode stream_out idle FAIL: %0d unexpected valid/X pulse(s)",
             unexpected_normal_stream_count);
    end

    $display("--------------------------------------------------");
    if (fail_count == 0) begin
      $display("ALL CORE TESTS PASSED");
    end else begin
      $display("CORE TESTS FAILED: %0d failure(s)", fail_count);
    end
    $display("--------------------------------------------------");

    #20;
    $finish;
  end

endmodule
