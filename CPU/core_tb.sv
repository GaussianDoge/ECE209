`timescale 1ns/1ps

// Gate-safe notes:
// - By default, this TB does NOT peek into the synthesized regfile array.
// - The normal-mode write-back checker samples the shallow chip_top internal nets
//   dut.write_back_valid / dut.write_back_data. These usually survive if chip_top
//   hierarchy/nets are preserved. If your gate netlist renames/removes them,
//   expose write_back_valid/write_back_data as chip_top output ports.
// - Define RTL_REGFILE_CHECK only for RTL simulation if you want final x-register checks.

`ifndef TB_WB_VALID_PATH
  `define TB_WB_VALID_PATH dut.write_back_valid
`endif

`ifndef TB_WB_DATA_PATH
  `define TB_WB_DATA_PATH dut.write_back_data
`endif

module core_tb;

  localparam int IMEM_WORDS     = 256;
  localparam int DATA_MEM_BYTES = 1024;

  logic        clk;
  logic        rst;
  logic        load_mode;
  logic        cpu_en;
  logic        debug_stream_mode;

  logic [7:0]  instr_byte_in;
  logic        instr_byte_valid;
  logic [7:0]  stream_data_out;
  logic        stream_valid_out;

  supply1 VDD;
  supply0 VSS;

  int unsigned fail_count;

  // Debug stream checker state
  logic [31:0] expected_stream_words[$];
  string       expected_stream_instrs[$];
  logic [31:0] stream_word_build;
  int unsigned stream_byte_index;
  int unsigned stream_word_index;
  bit          stream_check_enable;

  // Normal-mode write-back checker state.
  // In normal mode, write_back_data is only meaningful when write_back_valid is high.
  logic [31:0] expected_wb_words[$];
  string       expected_wb_instrs[$];
  int unsigned normal_wb_index;
  bit          normal_wb_check_enable;

  chip_top #(
    .IMEM_WORDS     (IMEM_WORDS),
    .DATA_MEM_BYTES (DATA_MEM_BYTES)
  ) dut (
    .VDD               (VDD),
    .VSS               (VSS),
    .clk               (clk),
    .rst               (rst),
    .load_mode         (load_mode),
    .cpu_en            (cpu_en),
    .debug_stream_mode (debug_stream_mode),
    .instr_byte_in     (instr_byte_in),
    .instr_byte_valid  (instr_byte_valid),
    .stream_data_out   (stream_data_out),
    .stream_valid_out  (stream_valid_out)
  );

  initial begin
    clk = 1'b0;
    forever #5ns clk = ~clk;
  end

  // ------------------------------------------------------------
  // RISC-V instruction encoding helpers
  // ------------------------------------------------------------
  localparam logic [6:0] OPC_LUI    = 7'b0110111;
  localparam logic [6:0] OPC_OP_IMM = 7'b0010011;
  localparam logic [6:0] OPC_OP_R   = 7'b0110011;
  localparam logic [6:0] OPC_LOAD   = 7'b0000011;
  localparam logic [6:0] OPC_STORE  = 7'b0100011;
  localparam logic [6:0] OPC_BRANCH = 7'b1100011;
  localparam logic [6:0] OPC_JALR   = 7'b1100111;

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

  function automatic logic [31:0] enc_r(
    input logic [6:0] funct7,
    input logic [4:0] rs2,
    input logic [4:0] rs1,
    input logic [2:0] funct3,
    input logic [4:0] rd
  );
    enc_r = {funct7, rs2, rs1, funct3, rd, OPC_OP_R};
  endfunction

  function automatic logic [31:0] enc_i(
    input logic [11:0] imm,
    input logic [4:0]  rs1,
    input logic [2:0]  funct3,
    input logic [4:0]  rd,
    input logic [6:0]  opcode
  );
    enc_i = {imm, rs1, funct3, rd, opcode};
  endfunction

  function automatic logic [31:0] enc_s(
    input logic [11:0] imm,
    input logic [4:0]  rs2,
    input logic [4:0]  rs1,
    input logic [2:0]  funct3
  );
    enc_s = {imm[11:5], rs2, rs1, funct3, imm[4:0], OPC_STORE};
  endfunction

  function automatic logic [31:0] enc_b(
    input logic signed [12:0] imm,
    input logic [4:0]         rs2,
    input logic [4:0]         rs1,
    input logic [2:0]         funct3
  );
    enc_b = {imm[12], imm[10:5], rs2, rs1, funct3, imm[4:1], imm[11], OPC_BRANCH};
  endfunction

  function automatic logic [31:0] enc_u(
    input logic [19:0] imm20,
    input logic [4:0]  rd,
    input logic [6:0]  opcode
  );
    enc_u = {imm20, rd, opcode};
  endfunction

  // ------------------------------------------------------------
  // Generic checks
  // ------------------------------------------------------------
  task automatic expect_equal32(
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

  task automatic expect_equal1(
    input string name,
    input logic  got,
    input logic  expected
  );
    begin
      if (got !== expected) begin
        $error("%s FAIL: got %b, expected %b", name, got, expected);
        fail_count++;
      end else begin
        $display("%s PASS: %b", name, got);
      end
    end
  endtask

`ifdef RTL_REGFILE_CHECK
  function automatic logic [31:0] read_reg(input int unsigned reg_index);
    begin
      if (reg_index == 0) begin
        read_reg = 32'b0;
      end else begin
        // RTL-only hierarchical check. Do not enable RTL_REGFILE_CHECK in gate-level sim;
        // synthesis can flatten/rename this array.
        read_reg = dut.u_core.u_regfile.regs[reg_index];
      end
    end
  endfunction
`endif

  // ------------------------------------------------------------
  // Program loading
  // ------------------------------------------------------------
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

  task automatic load_test_program();
    begin
      cpu_en = 1'b0;

      @(negedge clk);
      load_mode        = 1'b1;
      instr_byte_valid = 1'b0;
      instr_byte_in    = 8'h00;

      $display("[%0t] Loading test program", $time);

      load_instruction(enc_u(20'h00012, 5'd1, OPC_LUI));                  // 0x00: x1  = 0x00012000
      load_instruction(enc_i(12'h034, 5'd1, F3_ADDI, 5'd1, OPC_OP_IMM));  // 0x04: x1  = 0x00012034
      load_instruction(enc_i(12'h00F, 5'd0, F3_ORI, 5'd2, OPC_OP_IMM));   // 0x08: x2  = 0x0000000f
      load_instruction(enc_i(12'd20, 5'd2, F3_SLTIU, 5'd3, OPC_OP_IMM));  // 0x0c: x3  = 1
      load_instruction(enc_r(F7_AND, 5'd2, 5'd1, F3_AND, 5'd4));          // 0x10: x4  = 4
      load_instruction(enc_r(F7_SUB, 5'd3, 5'd2, F3_SUB, 5'd5));          // 0x14: x5  = 14
      load_instruction(enc_r(F7_SRA, 5'd3, 5'd5, F3_SRA, 5'd6));          // 0x18: x6  = 7
      load_instruction(enc_s(12'd0, 5'd6, 5'd0, F3_SW));                  // 0x1c: mem[0] = x6
      load_instruction(enc_i(12'd0, 5'd0, F3_LW, 5'd7, OPC_LOAD));        // 0x20: x7  = 7
      load_instruction(enc_s(12'd4, 5'd1, 5'd0, F3_SH));                  // 0x24: mem[4] = x1[15:0]
      load_instruction(enc_i(12'd4, 5'd0, F3_LBU, 5'd8, OPC_LOAD));       // 0x28: x8  = 0x34
      load_instruction(enc_b(13'sd8, 5'd6, 5'd8, F3_BNE));                // 0x2c: branch to 0x34
      load_instruction(enc_i(12'd99, 5'd0, F3_ADDI, 5'd9, OPC_OP_IMM));   // 0x30: skipped
      load_instruction(enc_i(12'd55, 5'd0, F3_ADDI, 5'd9, OPC_OP_IMM));   // 0x34: x9  = 55
      load_instruction(enc_i(12'd68, 5'd0, F3_ADDI, 5'd11, OPC_OP_IMM));  // 0x38: x11 = 68
      load_instruction(enc_i(12'd0, 5'd11, F3_JALR, 5'd10, OPC_JALR));    // 0x3c: x10 = 0x40, jump 0x44
      load_instruction(enc_i(12'd77, 5'd0, F3_ADDI, 5'd12, OPC_OP_IMM));  // 0x40: skipped
      load_instruction(enc_i(12'd88, 5'd0, F3_ADDI, 5'd13, OPC_OP_IMM));  // 0x44: x13 = 88
      load_instruction(enc_b(-13'sd4, 5'd0, 5'd0, F3_BNE));               // 0x48: not taken
      load_instruction(enc_i(12'd99, 5'd0, F3_ADDI, 5'd14, OPC_OP_IMM));  // 0x4c: x14 = 99
      load_instruction(enc_i(12'd0, 5'd0, F3_ADDI, 5'd0, OPC_OP_IMM));    // 0x50: NOP

      @(negedge clk);
      instr_byte_valid = 1'b0;
      instr_byte_in    = 8'h00;
      load_mode        = 1'b0;
      cpu_en           = 1'b1;

      // Give the core one enable cycle to leave its internal init state.
      // This task returns on the negedge before the first real instruction executes.
      @(negedge clk);
    end
  endtask

  // ------------------------------------------------------------
  // Reset
  // ------------------------------------------------------------
  task automatic apply_reset(input logic debug_mode_value);
    begin
      @(negedge clk);
      rst               = 1'b1;
      load_mode         = 1'b0;
      cpu_en            = 1'b0;
      debug_stream_mode = debug_mode_value;
      instr_byte_valid  = 1'b0;
      instr_byte_in     = 8'h00;

      repeat (4) @(negedge clk);
      rst = 1'b0;
      @(negedge clk);
    end
  endtask

  // ------------------------------------------------------------
  // DEBUG MODE: check stream_out only
  // ------------------------------------------------------------
  task automatic clear_stream_checker();
    begin
      expected_stream_words.delete();
      expected_stream_instrs.delete();
      stream_word_build   = 32'b0;
      stream_byte_index   = 0;
      stream_word_index   = 0;
      stream_check_enable = 1'b0;
    end
  endtask

  task automatic expect_stream_word(
    input logic [31:0] expected_word,
    input string       instr_desc
  );
    begin
      expected_stream_words.push_back(expected_word);
      expected_stream_instrs.push_back(instr_desc);
    end
  endtask

  task automatic setup_expected_debug_stream();
    begin
      expected_stream_words.delete();
      expected_stream_instrs.delete();

      // Little-endian stream order is checked byte-by-byte:
      // data[7:0], data[15:8], data[23:16], data[31:24].
      expect_stream_word(32'h00012000, "PC 0x00: LUI x1 -> x1 = 0x00012000");
      expect_stream_word(32'h00012034, "PC 0x04: ADDI x1,x1,0x034 -> x1 = 0x00012034");
      expect_stream_word(32'h0000000F, "PC 0x08: ORI x2,x0,0x00F -> x2 = 0x0000000F");
      expect_stream_word(32'h00000001, "PC 0x0C: SLTIU x3,x2,20 -> x3 = 1");
      expect_stream_word(32'h00000004, "PC 0x10: AND x4,x1,x2 -> x4 = 4");
      expect_stream_word(32'h0000000E, "PC 0x14: SUB x5,x2,x3 -> x5 = 14");
      expect_stream_word(32'h00000007, "PC 0x18: SRA x6,x5,x3 -> x6 = 7");
      expect_stream_word(32'h00000007, "PC 0x20: LW x7,0(x0) -> x7 = 7");
      expect_stream_word(32'h00000034, "PC 0x28: LBU x8,4(x0) -> x8 = 0x34");
      expect_stream_word(32'h00000037, "PC 0x34: ADDI x9,x0,55 -> x9 = 55");
      expect_stream_word(32'h00000044, "PC 0x38: ADDI x11,x0,68 -> x11 = 68");
      expect_stream_word(32'h00000040, "PC 0x3C: JALR x10,0(x11) -> x10 = 0x40, jump 0x44");
      expect_stream_word(32'h00000058, "PC 0x44: ADDI x13,x0,88 -> x13 = 88");
      expect_stream_word(32'h00000063, "PC 0x4C: ADDI x14,x0,99 -> x14 = 99");
    end
  endtask

  task automatic check_stream_byte(input logic [7:0] actual_byte);
    logic [31:0] expected_word;
    logic [7:0]  expected_byte;
    string       instr_desc;
    begin
      if (stream_word_index >= expected_stream_words.size()) begin
        $error("DEBUG stream_out extra byte: word[%0d] byte[%0d] got 0x%02h",
               stream_word_index, stream_byte_index, actual_byte);
        fail_count++;
      end else begin
        expected_word = expected_stream_words[stream_word_index];
        instr_desc    = expected_stream_instrs[stream_word_index];
        expected_byte = expected_word[8*stream_byte_index +: 8];

        if (actual_byte !== expected_byte) begin
          $error("DEBUG stream_out byte FAIL: word[%0d] byte[%0d] instr=(%s) got 0x%02h, expected 0x%02h",
                 stream_word_index, stream_byte_index, instr_desc, actual_byte, expected_byte);
          fail_count++;
        end else begin
          $display("DEBUG stream_out byte PASS: word[%0d] byte[%0d] instr=(%s) = 0x%02h",
                   stream_word_index, stream_byte_index, instr_desc, actual_byte);
        end

        stream_word_build[8*stream_byte_index +: 8] = actual_byte;

        if (stream_byte_index == 3) begin
          expect_equal32($sformatf("DEBUG stream_out word[%0d] instr=(%s)",
                                    stream_word_index, instr_desc),
                         stream_word_build,
                         expected_word);
          stream_word_build = 32'b0;
          stream_byte_index = 0;
          stream_word_index++;
        end else begin
          stream_byte_index++;
        end
      end
    end
  endtask

  // Sample stream_out at negedge. This gives stream_out_data and stream_valid_out
  // half a clock cycle to settle after the DUT updates them on posedge.
  always @(negedge clk) begin
    if (!rst && !load_mode) begin
      if (stream_check_enable && debug_stream_mode) begin
        if (stream_valid_out === 1'b1) begin
          check_stream_byte(stream_data_out);
        end else if (stream_valid_out === 1'bx || stream_valid_out === 1'bz) begin
          $error("DEBUG stream_valid_out is unknown/high-Z");
          fail_count++;
        end
      end

      if (!debug_stream_mode) begin
        if (stream_valid_out !== 1'b0) begin
          $error("NORMAL mode stream_out should be idle, got valid=%b data=0x%02h",
                 stream_valid_out, stream_data_out);
          fail_count++;
        end
      end
    end
  end

  task automatic run_debug_stream_test();
    int unsigned timeout_cycles;
    begin
      $display("==================================================");
      $display("PHASE 1: debug_stream_mode = 1, checking stream_out");
      $display("==================================================");

      clear_stream_checker();
      apply_reset(1'b1);
      load_test_program();
      setup_expected_debug_stream();

      $display("DEBUG stream_out expected instruction/result list:");
      foreach (expected_stream_words[i]) begin
        $display("  word[%0d] 0x%08h  %s",
                 i, expected_stream_words[i], expected_stream_instrs[i]);
      end

      stream_check_enable = 1'b1;

      timeout_cycles = 0;
      while ((stream_word_index < expected_stream_words.size()) &&
             (timeout_cycles < 5000)) begin
        @(posedge clk);
        timeout_cycles++;
      end

      // Stop the CPU before it runs into uninitialized instruction memory.
      @(negedge clk);
      cpu_en = 1'b0;

      // Let the final valid pulse drop.
      repeat (2) @(negedge clk);

      if (timeout_cycles >= 5000) begin
        $error("DEBUG stream_out timeout: checked %0d word(s), expected %0d word(s)",
               stream_word_index, expected_stream_words.size());
        fail_count++;
      end

      if (stream_byte_index != 0) begin
        $error("DEBUG stream_out ended with incomplete word: captured %0d byte(s)",
               stream_byte_index);
        fail_count++;
      end

      if (stream_word_index != expected_stream_words.size()) begin
        $error("DEBUG stream_out word count FAIL: got %0d, expected %0d",
               stream_word_index, expected_stream_words.size());
        fail_count++;
      end else begin
        $display("DEBUG stream_out word count PASS: %0d word(s)", stream_word_index);
      end

      stream_check_enable = 1'b0;
    end
  endtask

  // ------------------------------------------------------------
  // NORMAL MODE: check write_back_data only when write_back_valid is high
  // ------------------------------------------------------------
  task automatic clear_normal_wb_checker();
    begin
      expected_wb_words.delete();
      expected_wb_instrs.delete();
      normal_wb_index        = 0;
      normal_wb_check_enable = 1'b0;
    end
  endtask

  task automatic expect_wb_word(
    input logic [31:0] expected_word,
    input string       instr_desc
  );
    begin
      expected_wb_words.push_back(expected_word);
      expected_wb_instrs.push_back(instr_desc);
    end
  endtask

  task automatic setup_expected_normal_wb();
    begin
      expected_wb_words.delete();
      expected_wb_instrs.delete();

      // Only instructions that really write rd should generate write_back_valid.
      // Stores, branches, and ADDI x0 are intentionally not listed here.
      expect_wb_word(32'h00012000, "PC 0x00: LUI x1 -> x1 = 0x00012000");
      expect_wb_word(32'h00012034, "PC 0x04: ADDI x1,x1,0x034 -> x1 = 0x00012034");
      expect_wb_word(32'h0000000F, "PC 0x08: ORI x2,x0,0x00F -> x2 = 0x0000000F");
      expect_wb_word(32'h00000001, "PC 0x0C: SLTIU x3,x2,20 -> x3 = 1");
      expect_wb_word(32'h00000004, "PC 0x10: AND x4,x1,x2 -> x4 = 4");
      expect_wb_word(32'h0000000E, "PC 0x14: SUB x5,x2,x3 -> x5 = 14");
      expect_wb_word(32'h00000007, "PC 0x18: SRA x6,x5,x3 -> x6 = 7");
      expect_wb_word(32'h00000007, "PC 0x20: LW x7,0(x0) -> x7 = 7");
      expect_wb_word(32'h00000034, "PC 0x28: LBU x8,4(x0) -> x8 = 0x34");
      expect_wb_word(32'h00000037, "PC 0x34: ADDI x9,x0,55 -> x9 = 55");
      expect_wb_word(32'h00000044, "PC 0x38: ADDI x11,x0,68 -> x11 = 68");
      expect_wb_word(32'h00000040, "PC 0x3C: JALR x10,0(x11) -> x10 = 0x40, jump 0x44");
      expect_wb_word(32'h00000058, "PC 0x44: ADDI x13,x0,88 -> x13 = 88");
      expect_wb_word(32'h00000063, "PC 0x4C: ADDI x14,x0,99 -> x14 = 99");
    end
  endtask

  task automatic check_normal_wb_pulse(input logic [31:0] actual_wb_data);
    logic [31:0] expected_word;
    string       instr_desc;
    begin
      if (normal_wb_index >= expected_wb_words.size()) begin
        $error("NORMAL write_back extra valid pulse: wb_index[%0d] got 0x%08h",
               normal_wb_index, actual_wb_data);
        fail_count++;
      end else begin
        expected_word = expected_wb_words[normal_wb_index];
        instr_desc    = expected_wb_instrs[normal_wb_index];

        if (actual_wb_data !== expected_word) begin
          $error("NORMAL write_back_data FAIL: wb_index[%0d] instr=(%s) got 0x%08h, expected 0x%08h",
                 normal_wb_index, instr_desc, actual_wb_data, expected_word);
          fail_count++;
        end else begin
          $display("NORMAL write_back_data PASS: wb_index[%0d] instr=(%s) = 0x%08h",
                   normal_wb_index, instr_desc, actual_wb_data);
        end

        normal_wb_index++;
      end
    end
  endtask

  // Sample core write_back_data on negedge after the posedge that asserts
  // write_back_valid. This avoids checking write_back_data while it is invalid
  // or before nonblocking assignments have updated.
  always @(negedge clk) begin
    if (!rst && !load_mode && !debug_stream_mode && normal_wb_check_enable) begin
      if (`TB_WB_VALID_PATH === 1'b1) begin
        check_normal_wb_pulse(`TB_WB_DATA_PATH);
      end else if (`TB_WB_VALID_PATH === 1'bx ||
                   `TB_WB_VALID_PATH === 1'bz) begin
        $error("NORMAL write_back_valid is unknown/high-Z");
        fail_count++;
      end
    end
  end

  task automatic check_final_regs();
    begin
`ifdef RTL_REGFILE_CHECK
      $display("--------------------------------------------------");
      $display("Checking final register values after normal-mode run");

      expect_equal32("x0 final",  read_reg(0),  32'h00000000);
      expect_equal32("x1 final",  read_reg(1),  32'h00012034);
      expect_equal32("x2 final",  read_reg(2),  32'h0000000F);
      expect_equal32("x3 final",  read_reg(3),  32'h00000001);
      expect_equal32("x4 final",  read_reg(4),  32'h00000004);
      expect_equal32("x5 final",  read_reg(5),  32'h0000000E);
      expect_equal32("x6 final",  read_reg(6),  32'h00000007);
      expect_equal32("x7 final",  read_reg(7),  32'h00000007);
      expect_equal32("x8 final",  read_reg(8),  32'h00000034);
      expect_equal32("x9 final",  read_reg(9),  32'h00000037);
      expect_equal32("x10 final", read_reg(10), 32'h00000040);
      expect_equal32("x11 final", read_reg(11), 32'h00000044);
      expect_equal32("x12 final skipped", read_reg(12), 32'h00000000);
      expect_equal32("x13 final", read_reg(13), 32'h00000058);
      expect_equal32("x14 final", read_reg(14), 32'h00000063);
`else
      $display("--------------------------------------------------");
      $display("Skipping final register-file checks: RTL_REGFILE_CHECK is not defined.");
      $display("This is expected for gate-level simulation because synthesized reg arrays are renamed/flattened.");
`endif
    end
  endtask

  task automatic run_normal_wb_test();
    int unsigned timeout_cycles;
    begin
      $display("==================================================");
      $display("PHASE 2: debug_stream_mode = 0, checking write_back_data only when write_back_valid is high");
      $display("Normal WB check path: `TB_WB_VALID_PATH / `TB_WB_DATA_PATH");
      $display("==================================================");

      clear_stream_checker();
      clear_normal_wb_checker();
      apply_reset(1'b0);
      load_test_program();
      setup_expected_normal_wb();

      $display("NORMAL expected write_back_valid/write_back_data list:");
      foreach (expected_wb_words[i]) begin
        $display("  wb_index[%0d] 0x%08h  %s",
                 i, expected_wb_words[i], expected_wb_instrs[i]);
      end

      normal_wb_check_enable = 1'b1;

      timeout_cycles = 0;
      while ((normal_wb_index < expected_wb_words.size()) &&
             (timeout_cycles < 5000)) begin
        @(posedge clk);
        timeout_cycles++;
      end

      // Stop the CPU before it runs into uninitialized instruction memory.
      @(negedge clk);
      cpu_en = 1'b0;

      // Let final registered values settle for one more half cycle.
      repeat (2) @(negedge clk);

      if (timeout_cycles >= 5000) begin
        $error("NORMAL write_back timeout: checked %0d valid pulse(s), expected %0d",
               normal_wb_index, expected_wb_words.size());
        fail_count++;
      end

      if (normal_wb_index != expected_wb_words.size()) begin
        $error("NORMAL write_back count FAIL: got %0d, expected %0d",
               normal_wb_index, expected_wb_words.size());
        fail_count++;
      end else begin
        $display("NORMAL write_back count PASS: %0d valid pulse(s)", normal_wb_index);
      end

      normal_wb_check_enable = 1'b0;
      check_final_regs();
    end
  endtask

  // ------------------------------------------------------------
  // Main test
  // ------------------------------------------------------------
  initial begin
    $fsdbDumpfile("waveform.fsdb");
    $fsdbDumpvars(0, core_tb);
    $fsdbDumpMDA();

    fail_count          = 0;
    rst                 = 1'b1;
    load_mode           = 1'b0;
    cpu_en              = 1'b0;
    debug_stream_mode   = 1'b0;
    instr_byte_in       = 8'h00;
    instr_byte_valid    = 1'b0;
    clear_stream_checker();
    clear_normal_wb_checker();

    run_debug_stream_test();
    run_normal_wb_test();

    $display("--------------------------------------------------");
    if (fail_count == 0) begin
      $display("ALL TESTS PASSED");
    end else begin
      $display("TESTS FAILED: %0d failure(s)", fail_count);
    end
    $display("--------------------------------------------------");

    #20;
    $finish;
  end

endmodule
