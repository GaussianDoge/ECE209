`timescale 1ns/1ps

module core_tb;

  localparam int IMEM_WORDS     = 256;
  localparam int DATA_MEM_BYTES = 1024;

  /*
  |     PC | Hex instruction | Assembly             | Expected behavior                            |
  | -----: | --------------: | -------------------- | -------------------------------------------- |
  | `0x00` |      `000120b7` | `LUI x1, 0x00012`    | `x1 = 0x00012000`                            |
  | `0x04` |      `03408093` | `ADDI x1, x1, 0x034` | `x1 = 0x00012034`                            |
  | `0x08` |      `00f06113` | `ORI x2, x0, 0x00F`  | `x2 = 0x0000000F`                            |
  | `0x0C` |      `01413193` | `SLTIU x3, x2, 20`   | `x3 = 1`                                     |
  | `0x10` |      `0020f233` | `AND x4, x1, x2`     | `x4 = 4`                                     |
  | `0x14` |      `403102b3` | `SUB x5, x2, x3`     | `x5 = 14`                                    |
  | `0x18` |      `4032d333` | `SRA x6, x5, x3`     | `x6 = 7`                                     |
  | `0x1C` |      `00602023` | `SW x6, 0(x0)`       | `mem[0] = 7`                                 |
  | `0x20` |      `00002383` | `LW x7, 0(x0)`       | `x7 = 7`                                     |
  | `0x24` |      `00101223` | `SH x1, 4(x0)`       | `mem[4] = 0x2034`                            |
  | `0x28` |      `00404403` | `LBU x8, 4(x0)`      | `x8 = 0x34`                                  |
  | `0x2C` |      `00641463` | `BNE x8, x6, +8`     | taken, skip `0x30`                           |
  | `0x30` |      `06300493` | `ADDI x9, x0, 99`    | skipped                                      |
  | `0x34` |      `03700493` | `ADDI x9, x0, 55`    | `x9 = 55`                                    |
  | `0x38` |      `04400593` | `ADDI x11, x0, 68`   | `x11 = 68`                                   |
  | `0x3C` |      `00058567` | `JALR x10, 0(x11)`   | `x10 = 0x40`, jump to `0x44`                 |
  | `0x40` |      `04d00613` | `ADDI x12, x0, 77`   | skipped                                      |
  | `0x44` |      `05800693` | `ADDI x13, x0, 88`   | `x13 = 88`                                   |
  | `0x48` |      `fe001ee3` | `BNE x0, x0, -4`     | not taken                                    |
  | `0x4C` |      `06300713` | `ADDI x14, x0, 99`   | `x14 = 99`                                   |
  | `0x50` |      `00200793` | `ADDI x15, x0, 2`    | outer counter `x15 = 2`                      |
  | `0x54` |      `00000913` | `ADDI x18, x0, 0`    | accumulator `x18 = 0`                        |
  | `0x58` |      `00300813` | `ADDI x16, x0, 3`    | inner counter `x16 = 3`                      |
  | `0x5C` |      `00190913` | `ADDI x18, x18, 1`   | accumulator increments                       |
  | `0x60` |      `fff80813` | `ADDI x16, x16, -1`  | inner counter decrements                     |
  | `0x64` |      `fe081ce3` | `BNE x16, x0, -8`    | jump back to `0x5C` while inner counter != 0 |
  | `0x68` |      `fff78793` | `ADDI x15, x15, -1`  | outer counter decrements                     |
  | `0x6C` |      `fe0796e3` | `BNE x15, x0, -20`   | jump back to `0x58` while outer counter != 0 |
  | `0x70` |      `00090993` | `ADDI x19, x18, 0`   | copy final result: `x19 = 6`                 |
  | `0x74` |      `00000013` | `ADDI x0, x0, 0`     | final NOP                                    |
  */
  localparam int unsigned NESTED_OUTER_ITERS = 2;
  localparam int unsigned NESTED_INNER_ITERS = 3;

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
  // This avoids races against DUT nonblocking assignments and gives gate-delay
  // simulation one full stream cycle before the checker samples the byte.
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
        // Check the byte that was observed on the previous clk cycle.
        if (stream_valid_d1) begin
          check_stream_byte_next_cycle(stream_data_d1);
        end
      end else begin
        // Normal mode should not produce any debug stream output.
        // Check the previous-cycle sampled valid so this uses the same
        // one-cycle-delayed timing as the debug stream checker.
        if (stream_valid_d1 !== 1'b0) begin
          $error("stream_out unexpected valid while debug_stream_mode is disabled: valid=%b data=0x%02h",
                 stream_valid_d1, stream_data_d1);
          fail_count++;
          unexpected_normal_stream_count++;
        end
      end

      // Save the current stream output. It will be checked on the next
      // clk cycle.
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

  // Internal register-file reads are valid only in RTL simulation.
  // In sim-syn/sim-par, synthesis may rename/flatten u_regfile.regs, so do not
  // compile any cross-module reference to that RTL array unless RTL_SIM is set.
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
      // Do not use a fixed small delay here. In debug mode, every streamed
      // writeback stalls the CPU for several shared-clock cycles, so the TB can
      // reach this task before the CPU has finished the whole program. Wait until
      // the stream monitor has checked all expected words, or timeout if the DUT
      // stops producing stream data.
      timeout_cycles = 0;
      while ((stream_word_index < expected_stream_words.size()) &&
             (timeout_cycles < 2000)) begin
        @(posedge clk);
        timeout_cycles++;
      end

      // The monitor checks valid/data one clock late, so give it one final edge
      // plus a small sampling delay before checking the final counters.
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

  // In debug stream mode, a writeback instruction starts a 4-byte stream
  // transaction and chip_top stalls the CPU while stream_out is busy.
  // For RTL simulation, wait until that stall is gone before checking/executing
  // the next instruction. For gate-level/synth simulation we cannot rely on
  // hierarchical signal names, so stream output is the main correctness check.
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

      // Wait a little after the previous posedge/negedge so gate/unit-delay
      // combinational logic has time to settle before sampling write_back_data.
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

      // Direct write_back_data is no longer a chip_top output.
      // For RTL, check it hierarchically; for sim-syn/sim-par, rely on stream_out.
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
`else
      // In synthesized simulation, do not read dut.u_core.pc or
      // dut.u_core.u_regfile.regs. Those are not guaranteed to exist after synthesis.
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

  task automatic load_test_program();
    begin
      @(negedge clk);
      load_mode = 1'b1;

      $display("[%0t] Start loading instructions: rst=%b load_mode=%b cpu_en=%b debug_stream_mode=%b",
               $time, rst, load_mode, cpu_en, debug_stream_mode);

      // --------------------------------------------------------------------
      // Original directed test program.
      // This section tests arithmetic/logical ops, load/store, branch taken,
      // branch not taken, JALR skip, and x0 no-write behavior.
      // --------------------------------------------------------------------
      load_instruction(enc_u(20'h00012, 5'd1, OPC_LUI));                  // 0x00: x1  = 0x00012000
      load_instruction(enc_i(12'h034, 5'd1, F3_ADDI, 5'd1, OPC_OP_IMM));  // 0x04: x1  = 0x00012034
      load_instruction(enc_i(12'h00F, 5'd0, F3_ORI, 5'd2, OPC_OP_IMM));   // 0x08: x2  = 0x0000000F
      load_instruction(enc_i(12'd20, 5'd2, F3_SLTIU, 5'd3, OPC_OP_IMM));  // 0x0C: x3  = 1

      load_instruction(enc_r(F7_AND, 5'd2, 5'd1, F3_AND, 5'd4));          // 0x10: x4  = x1 & x2 = 4
      load_instruction(enc_r(F7_SUB, 5'd3, 5'd2, F3_SUB, 5'd5));          // 0x14: x5  = x2 - x3 = 14
      load_instruction(enc_r(F7_SRA, 5'd3, 5'd5, F3_SRA, 5'd6));          // 0x18: x6  = x5 >>> x3 = 7

      load_instruction(enc_s(12'd0, 5'd6, 5'd0, F3_SW));                  // 0x1C: mem[0] = x6
      load_instruction(enc_i(12'd0, 5'd0, F3_LW, 5'd7, OPC_LOAD));        // 0x20: x7 = mem[0] = 7

      load_instruction(enc_s(12'd4, 5'd1, 5'd0, F3_SH));                  // 0x24: mem[4] = x1[15:0]
      load_instruction(enc_i(12'd4, 5'd0, F3_LBU, 5'd8, OPC_LOAD));       // 0x28: x8 = mem[4] byte = 0x34

      load_instruction(enc_b(13'sd8, 5'd6, 5'd8, F3_BNE));                // 0x2C: taken, skip 0x30
      load_instruction(enc_i(12'd99, 5'd0, F3_ADDI, 5'd9, OPC_OP_IMM));   // 0x30: skipped
      load_instruction(enc_i(12'd55, 5'd0, F3_ADDI, 5'd9, OPC_OP_IMM));   // 0x34: x9 = 55

      load_instruction(enc_i(12'd68, 5'd0, F3_ADDI, 5'd11, OPC_OP_IMM));  // 0x38: x11 = 68
      load_instruction(enc_i(12'd0, 5'd11, F3_JALR, 5'd10, OPC_JALR));    // 0x3C: x10 = 0x40, jump 0x44
      load_instruction(enc_i(12'd77, 5'd0, F3_ADDI, 5'd12, OPC_OP_IMM));  // 0x40: skipped
      load_instruction(enc_i(12'd88, 5'd0, F3_ADDI, 5'd13, OPC_OP_IMM));  // 0x44: x13 = 88

      load_instruction(enc_b(-13'sd4, 5'd0, 5'd0, F3_BNE));               // 0x48: not taken
      load_instruction(enc_i(12'd99, 5'd0, F3_ADDI, 5'd14, OPC_OP_IMM));  // 0x4C: x14 = 99

      // --------------------------------------------------------------------
      // Added nested-loop test.
      //   x15 = outer counter = 2
      //   x18 = accumulator = 0
      // outer_loop:
      //   x16 = inner counter = 3
      // inner_loop:
      //   x18 = x18 + 1
      //   x16 = x16 - 1
      //   if (x16 != 0) goto inner_loop
      //   x15 = x15 - 1
      //   if (x15 != 0) goto outer_loop
      //   x19 = x18
      // Expected final state: x15 = 0, x16 = 0, x18 = 6, x19 = 6.
      // --------------------------------------------------------------------
      load_instruction(enc_i(12'd2,    5'd0,  F3_ADDI, 5'd15, OPC_OP_IMM)); // 0x50: x15 = 2 outer counter
      load_instruction(enc_i(12'd0,    5'd0,  F3_ADDI, 5'd18, OPC_OP_IMM)); // 0x54: x18 = 0 accumulator
      load_instruction(enc_i(12'd3,    5'd0,  F3_ADDI, 5'd16, OPC_OP_IMM)); // 0x58: x16 = 3 inner counter
      load_instruction(enc_i(12'd1,    5'd18, F3_ADDI, 5'd18, OPC_OP_IMM)); // 0x5C: x18++
      load_instruction(enc_i(12'hFFF,  5'd16, F3_ADDI, 5'd16, OPC_OP_IMM)); // 0x60: x16--
      load_instruction(enc_b(-13'sd8,  5'd0,  5'd16, F3_BNE));              // 0x64: if x16 != 0, jump 0x5C
      load_instruction(enc_i(12'hFFF,  5'd15, F3_ADDI, 5'd15, OPC_OP_IMM)); // 0x68: x15--
      load_instruction(enc_b(-13'sd20, 5'd0,  5'd15, F3_BNE));              // 0x6C: if x15 != 0, jump 0x58
      load_instruction(enc_i(12'd0,    5'd18, F3_ADDI, 5'd19, OPC_OP_IMM)); // 0x70: x19 = x18 = 6

      load_instruction(enc_i(12'd0, 5'd0, F3_ADDI, 5'd0, OPC_OP_IMM));      // 0x74: NOP

      @(negedge clk);
      instr_byte_valid = 1'b0;
      instr_byte_in    = 8'h00;

      @(negedge clk);
      load_mode = 1'b0;

      @(negedge clk);
    end
  endtask

  task automatic setup_expected_debug_stream();
    logic [31:0] loop_counter;
    logic [31:0] loop_accum;
    int unsigned iter;
    begin
      expected_stream_words.delete();

      // Original expected stream_out sequence.
      // Only instructions that write a non-x0 destination register appear here.
      expect_stream_word(32'h00012000); // PC 0x00: LUI x1
      expect_stream_word(32'h00012034); // PC 0x04: ADDI x1
      expect_stream_word(32'h0000000F); // PC 0x08: ORI x2
      expect_stream_word(32'h00000001); // PC 0x0C: SLTIU x3
      expect_stream_word(32'h00000004); // PC 0x10: AND x4
      expect_stream_word(32'h0000000E); // PC 0x14: SUB x5
      expect_stream_word(32'h00000007); // PC 0x18: SRA x6
      expect_stream_word(32'h00000007); // PC 0x20: LW x7
      expect_stream_word(32'h00000034); // PC 0x28: LBU x8
      expect_stream_word(32'h00000037); // PC 0x34: ADDI x9 = 55
      expect_stream_word(32'h00000044); // PC 0x38: ADDI x11 = 68
      expect_stream_word(32'h00000040); // PC 0x3C: JALR x10 = PC + 4
      expect_stream_word(32'h00000058); // PC 0x44: ADDI x13 = 88
      expect_stream_word(32'h00000063); // PC 0x4C: ADDI x14 = 99

      // Nested-loop expected writebacks.
      loop_counter = NESTED_OUTER_ITERS;
      loop_accum   = 32'd0;
      expect_stream_word(loop_counter); // PC 0x50: ADDI x15,x0,2 outer counter
      expect_stream_word(loop_accum);   // PC 0x54: ADDI x18,x0,0 accumulator

      for (int unsigned outer = 0; outer < NESTED_OUTER_ITERS; outer++) begin
        logic [31:0] inner_counter;
        inner_counter = NESTED_INNER_ITERS;
        expect_stream_word(inner_counter); // PC 0x58: ADDI x16,x0,3 inner counter

        for (int unsigned inner = 0; inner < NESTED_INNER_ITERS; inner++) begin
          loop_accum++;
          expect_stream_word(loop_accum); // PC 0x5C: ADDI x18,x18,1

          inner_counter--;
          expect_stream_word(inner_counter); // PC 0x60: ADDI x16,x16,-1
        end

        loop_counter--;
        expect_stream_word(loop_counter); // PC 0x68: ADDI x15,x15,-1
      end

      expect_stream_word(loop_accum); // PC 0x70: ADDI x19,x18,0 final nested-loop result = 6
    end
  endtask

  task automatic run_core_instruction_checks(input string phase_name);
    logic [31:0] loop_counter;
    logic [31:0] loop_accum;
    logic [31:0] expected_branch_pc;
    int unsigned iter;
    begin
`ifdef RTL_SIM
      $display("[%0t] Start CPU run (%s): rst=%b load_mode=%b cpu_en=%b debug_stream_mode=%b pc=0x%08h",
               $time, phase_name, rst, load_mode, cpu_en, debug_stream_mode, dut.u_core.pc);
`else
      $display("[%0t] Start CPU run (%s): rst=%b load_mode=%b cpu_en=%b debug_stream_mode=%b",
               $time, phase_name, rst, load_mode, cpu_en, debug_stream_mode);
`endif

      // Original directed checks.
      check_instr_step($sformatf("%s LUI x1", phase_name), 32'h00000000, 32'h00012000, 1, 1, 32'h00012000, 1, 32'h00000004);
      check_instr_step($sformatf("%s ADDI x1", phase_name), 32'h00000004, 32'h00012034, 1, 1, 32'h00012034, 1, 32'h00000008);
      check_instr_step($sformatf("%s ORI x2", phase_name), 32'h00000008, 32'h0000000F, 1, 2, 32'h0000000F, 1, 32'h0000000C);
      check_instr_step($sformatf("%s SLTIU x3", phase_name), 32'h0000000C, 32'h00000001, 1, 3, 32'h00000001, 1, 32'h00000010);
      check_instr_step($sformatf("%s AND x4", phase_name), 32'h00000010, 32'h00000004, 1, 4, 32'h00000004, 1, 32'h00000014);
      check_instr_step($sformatf("%s SUB x5", phase_name), 32'h00000014, 32'h0000000E, 1, 5, 32'h0000000E, 1, 32'h00000018);
      check_instr_step($sformatf("%s SRA x6", phase_name), 32'h00000018, 32'h00000007, 1, 6, 32'h00000007, 1, 32'h0000001C);
      check_instr_step($sformatf("%s SW x6, 0(x0)", phase_name), 32'h0000001C, 32'h00000000, 0, 0, 32'h00000000, 0, 32'h00000020);
      check_instr_step($sformatf("%s LW x7", phase_name), 32'h00000020, 32'h00000007, 1, 7, 32'h00000007, 1, 32'h00000024);
      check_instr_step($sformatf("%s SH x1, 4(x0)", phase_name), 32'h00000024, 32'h00000004, 0, 0, 32'h00000000, 0, 32'h00000028);
      check_instr_step($sformatf("%s LBU x8", phase_name), 32'h00000028, 32'h00000034, 1, 8, 32'h00000034, 1, 32'h0000002C);
      check_instr_step($sformatf("%s BNE taken", phase_name), 32'h0000002C, 32'h0000002D, 0, 0, 32'h00000000, 0, 32'h00000034);
      check_instr_step($sformatf("%s ADDI x9 = 55", phase_name), 32'h00000034, 32'h00000037, 1, 9, 32'h00000037, 1, 32'h00000038);
      check_instr_step($sformatf("%s ADDI x11 = 68", phase_name), 32'h00000038, 32'h00000044, 1, 11, 32'h00000044, 1, 32'h0000003C);
      check_instr_step($sformatf("%s JALR x10", phase_name), 32'h0000003C, 32'h00000040, 1, 10, 32'h00000040, 1, 32'h00000044);
      check_instr_step($sformatf("%s ADDI x13 = 88", phase_name), 32'h00000044, 32'h00000058, 1, 13, 32'h00000058, 1, 32'h00000048);
      check_instr_step($sformatf("%s BNE not taken", phase_name), 32'h00000048, 32'h00000000, 0, 0, 32'h00000000, 0, 32'h0000004C);
      check_instr_step($sformatf("%s ADDI x14 = 99", phase_name), 32'h0000004C, 32'h00000063, 1, 14, 32'h00000063, 1, 32'h00000050);

      // Nested backward loop: outer loop runs NESTED_OUTER_ITERS times;
      // inner loop runs NESTED_INNER_ITERS times per outer iteration.
      loop_counter = NESTED_OUTER_ITERS;
      loop_accum   = 32'd0;

      check_instr_step($sformatf("%s NESTED init outer x15 = %0d", phase_name, NESTED_OUTER_ITERS),
                       32'h00000050, loop_counter, 1, 15, loop_counter, 1, 32'h00000054);
      check_instr_step($sformatf("%s NESTED init accumulator x18 = 0", phase_name),
                       32'h00000054, loop_accum, 1, 18, loop_accum, 1, 32'h00000058);

      for (int unsigned outer = 0; outer < NESTED_OUTER_ITERS; outer++) begin
        logic [31:0] inner_counter;
        inner_counter = NESTED_INNER_ITERS;

        check_instr_step($sformatf("%s NESTED outer %0d init inner x16 = %0d", phase_name, outer + 1, NESTED_INNER_ITERS),
                         32'h00000058, inner_counter, 1, 16, inner_counter, 1, 32'h0000005C);

        for (int unsigned inner = 0; inner < NESTED_INNER_ITERS; inner++) begin
          loop_accum++;
          check_instr_step($sformatf("%s NESTED outer %0d inner %0d ADDI x18++", phase_name, outer + 1, inner + 1),
                           32'h0000005C, loop_accum, 1, 18, loop_accum, 1, 32'h00000060);

          inner_counter--;
          check_instr_step($sformatf("%s NESTED outer %0d inner %0d ADDI x16--", phase_name, outer + 1, inner + 1),
                           32'h00000060, inner_counter, 1, 16, inner_counter, 1, 32'h00000064);

          expected_branch_pc = (inner_counter != 0) ? 32'h0000005C : 32'h00000068;
          check_instr_step($sformatf("%s NESTED outer %0d inner %0d BNE-inner %s", phase_name, outer + 1, inner + 1,
                                    (inner_counter != 0) ? "taken" : "not taken"),
                           32'h00000064, 32'h00000000, 0, 0, 32'h00000000, 0, expected_branch_pc);
        end

        loop_counter--;
        check_instr_step($sformatf("%s NESTED outer %0d ADDI x15--", phase_name, outer + 1),
                         32'h00000068, loop_counter, 1, 15, loop_counter, 1, 32'h0000006C);

        expected_branch_pc = (loop_counter != 0) ? 32'h00000058 : 32'h00000070;
        check_instr_step($sformatf("%s NESTED outer %0d BNE-outer %s", phase_name, outer + 1,
                                  (loop_counter != 0) ? "taken" : "not taken"),
                         32'h0000006C, 32'h00000000, 0, 0, 32'h00000000, 0, expected_branch_pc);
      end

      check_instr_step($sformatf("%s NESTED final copy x19 = x18", phase_name),
                       32'h00000070, loop_accum, 1, 19, loop_accum, 1, 32'h00000074);

      check_instr_step($sformatf("%s final NOP", phase_name),
                       32'h00000074, 32'h00000000, 0, 0, 32'h00000000, 1, 32'h00000078);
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
      $fsdbDumpvars(0, core_tb);
      $fsdbDumpMDA();
    `else
      $dumpfile("waveform.fsdb");
      $dumpvars(0, core_tb);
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
    $display("PHASE 1: DEBUG STREAM MODE");
    $display("==================================================");

    apply_reset(1'b1);
    load_test_program();

    clear_stream_monitor_state();
    setup_expected_debug_stream();
    stream_check_enable = 1'b1;

    run_core_instruction_checks("DEBUG");
    check_stream_sequence();

    stream_check_enable = 1'b0;

    $display("==================================================");
    $display("PHASE 2: NORMAL MODE AFTER RESET");
    $display("==================================================");

    clear_stream_monitor_state();
    apply_reset(1'b0);
    load_test_program();

    // In normal mode, debug_stream_mode is 0. The CPU should execute the same
    // program after reset, but stream_out should remain idle.
    stream_check_enable = 1'b0;
    run_core_instruction_checks("NORMAL");

    // Let any accidentally generated stream valid pulse become visible to the
    // one-cycle-delayed checker.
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
