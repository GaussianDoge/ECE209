`timescale 1ns/1ps

module core_tb;

  localparam int IMEM_WORDS     = 128;
  localparam int DATA_MEM_BYTES = 64;

  /*
|      PC | Hex instruction | Assembly                          | Expected behavior                    |
| ------: | --------------: | --------------------------------- | ------------------------------------ |
|  `0x00` |      `000120b7` | `LUI x1, 0x00012`                 | `x1 = 0x00012000`                    |
|  `0x04` |      `03408093` | `ADDI x1, x1, 0x034`              | `x1 = 0x00012034`                    |
|  `0x08` |      `00f06113` | `ORI x2, x0, 0x00F`               | `x2 = 0x0000000F`                    |
|  `0x0C` |      `01413193` | `SLTIU x3, x2, 20`                | `x3 = 1`                             |
|  `0x10` |      `0020f233` | `AND x4, x1, x2`                  | `x4 = 4`                             |
|  `0x14` |      `403102b3` | `SUB x5, x2, x3`                  | `x5 = 14`                            |
|  `0x18` |      `4032d333` | `SRA x6, x5, x3`                  | `x6 = 7`                             |
|  `0x1C` |      `00602023` | `SW x6, 0(x0)`                    | `mem[0] = 7`                         |
|  `0x20` |      `00002383` | `LW x7, 0(x0)`                    | `x7 = 7`                             |
|  `0x24` |      `00101223` | `SH x1, 4(x0)`                    | `mem[4] = 0x2034`                    |
|  `0x28` |      `00404403` | `LBU x8, 4(x0)`                   | `x8 = 0x34`                          |
|  `0x2C` |      `00641463` | `BNE x8, x6, +8`                  | taken, skip `0x30`                   |
|  `0x30` |      `06300493` | `ADDI x9, x0, 99`                 | skipped                              |
|  `0x34` |      `03700493` | `ADDI x9, x0, 55`                 | `x9 = 55`                            |
|  `0x38` |      `04400593` | `ADDI x11, x0, 68`                | `x11 = 68`                           |
|  `0x3C` |      `00058567` | `JALR x10, 0(x11)`                | `x10 = 0x40`, jump to `0x44`         |
|  `0x40` |      `04d00613` | `ADDI x12, x0, 77`                | skipped                              |
|  `0x44` |      `05800693` | `ADDI x13, x0, 88`                | `x13 = 88`                           |
|  `0x48` |      `fe001ee3` | `BNE x0, x0, -4`                  | not taken                            |
|  `0x4C` |      `06300713` | `ADDI x14, x0, 99`                | `x14 = 99`                           |
|  `0x50` |      `00200793` | `ADDI x15, x0, 2`                 | outer counter `x15 = 2`              |
|  `0x54` |      `00000913` | `ADDI x18, x0, 0`                 | accumulator `x18 = 0`                |
|  `0x58` |      `00300813` | `ADDI x16, x0, 3`                 | inner counter `x16 = 3`              |
|  `0x5C` |      `00190913` | `ADDI x18, x18, 1`                | accumulator increments               |
|  `0x60` |      `fff80813` | `ADDI x16, x16, -1`               | inner counter decrements             |
|  `0x64` |      `fe081ce3` | `BNE x16, x0, -8`                 | jump back to `0x5C` while `x16 != 0` |
|  `0x68` |      `fff78793` | `ADDI x15, x15, -1`               | outer counter decrements             |
|  `0x6C` |      `fe0796e3` | `BNE x15, x0, -20`                | jump back to `0x58` while `x15 != 0` |
|  `0x70` |      `00090993` | `ADDI x19, x18, 0`                | `x19 = x18 = 6`                      |
|  `0x74` |      `00000013` | `ADDI x0, x0, 0`                  | NOP before vector program            |
|  `0x78` |      `01000c13` | `ADDI x24, x0, 16`                | `x24 = base A = 0x10`                |
|  `0x7C` |      `02000c93` | `ADDI x25, x0, 32`                | `x25 = base B = 0x20`                |
|  `0x80` |      `03000d13` | `ADDI x26, x0, 48`                | `x26 = base C = 0x30`                |
|  `0x84` |      `00400313` | `ADDI x6, x0, 4`                  | `x6 = AVL = 4`                       |
|  `0x88` |      `00100a13` | `ADDI x20, x0, 1`                 | `x20 = 1`                            |
|  `0x8C` |      `014c2023` | `SW x20, 0(x24)`                  | `A[0] = 1`                           |
|  `0x90` |      `00200a13` | `ADDI x20, x0, 2`                 | `x20 = 2`                            |
|  `0x94` |      `014c2223` | `SW x20, 4(x24)`                  | `A[1] = 2`                           |
|  `0x98` |      `00300a13` | `ADDI x20, x0, 3`                 | `x20 = 3`                            |
|  `0x9C` |      `014c2423` | `SW x20, 8(x24)`                  | `A[2] = 3`                           |
|  `0xA0` |      `00400a13` | `ADDI x20, x0, 4`                 | `x20 = 4`                            |
|  `0xA4` |      `014c2623` | `SW x20, 12(x24)`                 | `A[3] = 4`                           |
|  `0xA8` |      `00a00a13` | `ADDI x20, x0, 10`                | `x20 = 10`                           |
|  `0xAC` |      `014ca023` | `SW x20, 0(x25)`                  | `B[0] = 10`                          |
|  `0xB0` |      `01400a13` | `ADDI x20, x0, 20`                | `x20 = 20`                           |
|  `0xB4` |      `014ca223` | `SW x20, 4(x25)`                  | `B[1] = 20`                          |
|  `0xB8` |      `01e00a13` | `ADDI x20, x0, 30`                | `x20 = 30`                           |
|  `0xBC` |      `014ca423` | `SW x20, 8(x25)`                  | `B[2] = 30`                          |
|  `0xC0` |      `02800a13` | `ADDI x20, x0, 40`                | `x20 = 40`                           |
|  `0xC4` |      `014ca623` | `SW x20, 12(x25)`                 | `B[3] = 40`                          |
|  `0xC8` |      `0d0372d7` | `VSETVLI x5, x6, e32, m1, ta, ma` | `vl = min(x6, 4) = 4`, `x5 = 4`      |
|  `0xCC` |      `020c6087` | `VLE32.V v1, (x24)`               | `v1 = A = [1, 2, 3, 4]`              |
|  `0xD0` |      `020ce107` | `VLE32.V v2, (x25)`               | `v2 = B = [10, 20, 30, 40]`          |
|  `0xD4` |      `021101d7` | `VADD.VV v3, v1, v2`              | `v3 = [11, 22, 33, 44]`              |
|  `0xD8` |      `020d61a7` | `VSE32.V v3, (x26)`               | `C = [11, 22, 33, 44]`               |
|  `0xDC` |      `000d2a83` | `LW x21, 0(x26)`                  | `x21 = C[0] = 11`                    |
|  `0xE0` |      `004d2b03` | `LW x22, 4(x26)`                  | `x22 = C[1] = 22`                    |
|  `0xE4` |      `008d2b83` | `LW x23, 8(x26)`                  | `x23 = C[2] = 33`                    |
|  `0xE8` |      `00cd2a03` | `LW x20, 12(x26)`                 | `x20 = C[3] = 44`                    |
|  `0xEC` |      `001a8a93` | `ADDI x21, x21, 1`                | scalar mix: `x21 = 12`               |
|  `0xF0` |      `0a2081d7` | `VSUB.VV v3, v2, v1`              | `v3 = [9, 18, 27, 36]`               |
|  `0xF4` |      `020d61a7` | `VSE32.V v3, (x26)`               | `C = [9, 18, 27, 36]`                |
|  `0xF8` |      `000d2a83` | `LW x21, 0(x26)`                  | `x21 = C[0] = 9`                     |
|  `0xFC` |      `004d2b03` | `LW x22, 4(x26)`                  | `x22 = C[1] = 18`                    |
| `0x100` |      `008d2b83` | `LW x23, 8(x26)`                  | `x23 = C[2] = 27`                    |
| `0x104` |      `00cd2a03` | `LW x20, 12(x26)`                 | `x20 = C[3] = 36`                    |
| `0x108` |      `261101d7` | `VAND.VV v3, v1, v2`              | `v3 = [0, 0, 2, 0]`                  |
| `0x10C` |      `020d61a7` | `VSE32.V v3, (x26)`               | `C = [0, 0, 2, 0]`                   |
| `0x110` |      `000d2a83` | `LW x21, 0(x26)`                  | `x21 = C[0] = 0`                     |
| `0x114` |      `004d2b03` | `LW x22, 4(x26)`                  | `x22 = C[1] = 0`                     |
| `0x118` |      `008d2b83` | `LW x23, 8(x26)`                  | `x23 = C[2] = 2`                     |
| `0x11C` |      `00cd2a03` | `LW x20, 12(x26)`                 | `x20 = C[3] = 0`                     |
| `0x120` |      `2a1101d7` | `VOR.VV v3, v1, v2`               | `v3 = [11, 22, 31, 44]`              |
| `0x124` |      `020d61a7` | `VSE32.V v3, (x26)`               | `C = [11, 22, 31, 44]`               |
| `0x128` |      `000d2a83` | `LW x21, 0(x26)`                  | `x21 = C[0] = 11`                    |
| `0x12C` |      `004d2b03` | `LW x22, 4(x26)`                  | `x22 = C[1] = 22`                    |
| `0x130` |      `008d2b83` | `LW x23, 8(x26)`                  | `x23 = C[2] = 31`                    |
| `0x134` |      `00cd2a03` | `LW x20, 12(x26)`                 | `x20 = C[3] = 44`                    |
| `0x138` |      `00000013` | `ADDI x0, x0, 0`                  | final NOP                            |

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
    // vsetvli rd, rs1, vtypei
    enc_vsetvli = {1'b0, vtype_zimm, rs1, V_F3_CFG, rd, OPC_VECTOR};
  endfunction

  function automatic logic [31:0] enc_vle32 (
      input logic [4:0] vd,
      input logic [4:0] rs1
  );
    // vle32.v vd, (rs1), unmasked, unit-stride, nf=1
    enc_vle32 = {3'b000, 1'b0, 2'b00, 1'b1, 5'b00000, rs1, V_WIDTH_32, vd, OPC_VLOAD};
  endfunction

  function automatic logic [31:0] enc_vse32 (
      input logic [4:0] vs3,
      input logic [4:0] rs1
  );
    // vse32.v vs3, (rs1), unmasked, unit-stride, nf=1
    enc_vse32 = {3'b000, 1'b0, 2'b00, 1'b1, 5'b00000, rs1, V_WIDTH_32, vs3, OPC_VSTORE};
  endfunction

  function automatic logic [31:0] enc_vv (
      input logic [5:0] funct6,
      input logic [4:0] vd,
      input logic [4:0] vs2,
      input logic [4:0] vs1
  );
    // OPIVV form: instruction syntax is vd, vs2, vs1.
    // vm=1 means unmasked.
    enc_vv = {funct6, 1'b1, vs2, vs1, V_F3_OPIVV, vd, OPC_VECTOR};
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
      // In non-RTL simulations, wait a conservative number of cycles so the
      // stream monitor has time to observe vector writebacks.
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

      load_instruction(enc_i(12'd0, 5'd0, F3_ADDI, 5'd0, OPC_OP_IMM));      // 0x74: scalar NOP before vector program

      // --------------------------------------------------------------------
      // Mixed scalar/vector program.
      // Memory map, DATA_MEM_BYTES = 64:
      //   0x10 - 0x1F : vector A = [1, 2, 3, 4]
      //   0x20 - 0x2F : vector B = [10, 20, 30, 40]
      //   0x30 - 0x3F : vector C result / scratch
      // --------------------------------------------------------------------
      load_instruction(enc_i(12'd16, 5'd0, F3_ADDI, 5'd24, OPC_OP_IMM));     // 0x78: x24 = base A
      load_instruction(enc_i(12'd32, 5'd0, F3_ADDI, 5'd25, OPC_OP_IMM));     // 0x7C: x25 = base B
      load_instruction(enc_i(12'd48, 5'd0, F3_ADDI, 5'd26, OPC_OP_IMM));     // 0x80: x26 = base C
      load_instruction(enc_i(12'd4,  5'd0, F3_ADDI, 5'd6,  OPC_OP_IMM));     // 0x84: x6  = AVL = 4

      load_instruction(enc_i(12'd1,  5'd0,  F3_ADDI, 5'd20, OPC_OP_IMM));    // 0x88: A[0] value
      load_instruction(enc_s(12'd0,  5'd20, 5'd24, F3_SW));                  // 0x8C: A[0] = 1
      load_instruction(enc_i(12'd2,  5'd0,  F3_ADDI, 5'd20, OPC_OP_IMM));    // 0x90: A[1] value
      load_instruction(enc_s(12'd4,  5'd20, 5'd24, F3_SW));                  // 0x94: A[1] = 2
      load_instruction(enc_i(12'd3,  5'd0,  F3_ADDI, 5'd20, OPC_OP_IMM));    // 0x98: A[2] value
      load_instruction(enc_s(12'd8,  5'd20, 5'd24, F3_SW));                  // 0x9C: A[2] = 3
      load_instruction(enc_i(12'd4,  5'd0,  F3_ADDI, 5'd20, OPC_OP_IMM));    // 0xA0: A[3] value
      load_instruction(enc_s(12'd12, 5'd20, 5'd24, F3_SW));                  // 0xA4: A[3] = 4

      load_instruction(enc_i(12'd10, 5'd0,  F3_ADDI, 5'd20, OPC_OP_IMM));    // 0xA8: B[0] value
      load_instruction(enc_s(12'd0,  5'd20, 5'd25, F3_SW));                  // 0xAC: B[0] = 10
      load_instruction(enc_i(12'd20, 5'd0,  F3_ADDI, 5'd20, OPC_OP_IMM));    // 0xB0: B[1] value
      load_instruction(enc_s(12'd4,  5'd20, 5'd25, F3_SW));                  // 0xB4: B[1] = 20
      load_instruction(enc_i(12'd30, 5'd0,  F3_ADDI, 5'd20, OPC_OP_IMM));    // 0xB8: B[2] value
      load_instruction(enc_s(12'd8,  5'd20, 5'd25, F3_SW));                  // 0xBC: B[2] = 30
      load_instruction(enc_i(12'd40, 5'd0,  F3_ADDI, 5'd20, OPC_OP_IMM));    // 0xC0: B[3] value
      load_instruction(enc_s(12'd12, 5'd20, 5'd25, F3_SW));                  // 0xC4: B[3] = 40

      load_instruction(enc_vsetvli(5'd5, 5'd6, VTYPE_E32_M1_TA_MA));         // 0xC8: vl = min(x6, 4), x5 = 4

      load_instruction(enc_vle32(5'd1, 5'd24));                              // 0xCC: v1 = A
      load_instruction(enc_vle32(5'd2, 5'd25));                              // 0xD0: v2 = B

      load_instruction(enc_vv(V_F6_ADD, 5'd3, 5'd1, 5'd2));                  // 0xD4: v3 = v1 + v2
      load_instruction(enc_vse32(5'd3, 5'd26));                              // 0xD8: C = v3
      load_instruction(enc_i(12'd0,  5'd26, F3_LW, 5'd21, OPC_LOAD));        // 0xDC: x21 = C[0] = 11
      load_instruction(enc_i(12'd4,  5'd26, F3_LW, 5'd22, OPC_LOAD));        // 0xE0: x22 = C[1] = 22
      load_instruction(enc_i(12'd8,  5'd26, F3_LW, 5'd23, OPC_LOAD));        // 0xE4: x23 = C[2] = 33
      load_instruction(enc_i(12'd12, 5'd26, F3_LW, 5'd20, OPC_LOAD));        // 0xE8: x20 = C[3] = 44

      load_instruction(enc_i(12'd1,  5'd21, F3_ADDI, 5'd21, OPC_OP_IMM));    // 0xEC: scalar mix, x21 = 12

      load_instruction(enc_vv(V_F6_SUB, 5'd3, 5'd2, 5'd1));                  // 0xF0: v3 = v2 - v1
      load_instruction(enc_vse32(5'd3, 5'd26));                              // 0xF4: C = v3
      load_instruction(enc_i(12'd0,  5'd26, F3_LW, 5'd21, OPC_LOAD));        // 0xF8: x21 = 9
      load_instruction(enc_i(12'd4,  5'd26, F3_LW, 5'd22, OPC_LOAD));        // 0xFC: x22 = 18
      load_instruction(enc_i(12'd8,  5'd26, F3_LW, 5'd23, OPC_LOAD));        // 0x100: x23 = 27
      load_instruction(enc_i(12'd12, 5'd26, F3_LW, 5'd20, OPC_LOAD));        // 0x104: x20 = 36

      load_instruction(enc_vv(V_F6_AND, 5'd3, 5'd1, 5'd2));                  // 0x108: v3 = v1 & v2
      load_instruction(enc_vse32(5'd3, 5'd26));                              // 0x10C: C = v3
      load_instruction(enc_i(12'd0,  5'd26, F3_LW, 5'd21, OPC_LOAD));        // 0x110: x21 = 0
      load_instruction(enc_i(12'd4,  5'd26, F3_LW, 5'd22, OPC_LOAD));        // 0x114: x22 = 0
      load_instruction(enc_i(12'd8,  5'd26, F3_LW, 5'd23, OPC_LOAD));        // 0x118: x23 = 2
      load_instruction(enc_i(12'd12, 5'd26, F3_LW, 5'd20, OPC_LOAD));        // 0x11C: x20 = 0

      load_instruction(enc_vv(V_F6_OR, 5'd3, 5'd1, 5'd2));                   // 0x120: v3 = v1 | v2
      load_instruction(enc_vse32(5'd3, 5'd26));                              // 0x124: C = v3
      load_instruction(enc_i(12'd0,  5'd26, F3_LW, 5'd21, OPC_LOAD));        // 0x128: x21 = 11
      load_instruction(enc_i(12'd4,  5'd26, F3_LW, 5'd22, OPC_LOAD));        // 0x12C: x22 = 22
      load_instruction(enc_i(12'd8,  5'd26, F3_LW, 5'd23, OPC_LOAD));        // 0x130: x23 = 31
      load_instruction(enc_i(12'd12, 5'd26, F3_LW, 5'd20, OPC_LOAD));        // 0x134: x20 = 44

      load_instruction(enc_i(12'd0, 5'd0, F3_ADDI, 5'd0, OPC_OP_IMM));       // 0x138: final NOP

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

      // Mixed scalar/vector expected writeback stream.
      expect_stream_word(32'd16); // 0x78: x24 = base A
      expect_stream_word(32'd32); // 0x7C: x25 = base B
      expect_stream_word(32'd48); // 0x80: x26 = base C
      expect_stream_word(32'd4);  // 0x84: x6  = AVL

      expect_stream_word(32'd1);  // 0x88: A[0] scalar setup
      expect_stream_word(32'd2);  // 0x90: A[1] scalar setup
      expect_stream_word(32'd3);  // 0x98: A[2] scalar setup
      expect_stream_word(32'd4);  // 0xA0: A[3] scalar setup

      expect_stream_word(32'd10); // 0xA8: B[0] scalar setup
      expect_stream_word(32'd20); // 0xB0: B[1] scalar setup
      expect_stream_word(32'd30); // 0xB8: B[2] scalar setup
      expect_stream_word(32'd40); // 0xC0: B[3] scalar setup

      expect_stream_word(32'd4);  // 0xC8: vsetvli writes x5 = vl

      // Vector loads stream each 32-bit loaded element.
      expect_stream_word(32'd1);
      expect_stream_word(32'd2);
      expect_stream_word(32'd3);
      expect_stream_word(32'd4);

      expect_stream_word(32'd10);
      expect_stream_word(32'd20);
      expect_stream_word(32'd30);
      expect_stream_word(32'd40);

      // vadd.vv result stream.
      expect_stream_word(32'd11);
      expect_stream_word(32'd22);
      expect_stream_word(32'd33);
      expect_stream_word(32'd44);

      // Scalar loads after vector store.
      expect_stream_word(32'd11);
      expect_stream_word(32'd22);
      expect_stream_word(32'd33);
      expect_stream_word(32'd44);

      // Mixed scalar op after vector ops.
      expect_stream_word(32'd12);

      // vsub.vv result stream and scalar readback.
      expect_stream_word(32'd9);
      expect_stream_word(32'd18);
      expect_stream_word(32'd27);
      expect_stream_word(32'd36);
      expect_stream_word(32'd9);
      expect_stream_word(32'd18);
      expect_stream_word(32'd27);
      expect_stream_word(32'd36);

      // vand.vv result stream and scalar readback.
      expect_stream_word(32'd0);
      expect_stream_word(32'd0);
      expect_stream_word(32'd2);
      expect_stream_word(32'd0);
      expect_stream_word(32'd0);
      expect_stream_word(32'd0);
      expect_stream_word(32'd2);
      expect_stream_word(32'd0);

      // vor.vv result stream and scalar readback.
      expect_stream_word(32'd11);
      expect_stream_word(32'd22);
      expect_stream_word(32'd31);
      expect_stream_word(32'd44);
      expect_stream_word(32'd11);
      expect_stream_word(32'd22);
      expect_stream_word(32'd31);
      expect_stream_word(32'd44);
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

      check_instr_step($sformatf("%s scalar NOP before vector program", phase_name),
                       32'h00000074, 32'h00000000, 0, 0, 32'h00000000, 1, 32'h00000078);

      // Mixed scalar/vector checks.
      check_instr_step($sformatf("%s VECTOR setup x24 = base A", phase_name),
                       32'h00000078, 32'd16, 1, 24, 32'd16, 1, 32'h0000007C);
      check_instr_step($sformatf("%s VECTOR setup x25 = base B", phase_name),
                       32'h0000007C, 32'd32, 1, 25, 32'd32, 1, 32'h00000080);
      check_instr_step($sformatf("%s VECTOR setup x26 = base C", phase_name),
                       32'h00000080, 32'd48, 1, 26, 32'd48, 1, 32'h00000084);
      check_instr_step($sformatf("%s VECTOR setup AVL x6 = 4", phase_name),
                       32'h00000084, 32'd4, 1, 6, 32'd4, 1, 32'h00000088);

      check_instr_step($sformatf("%s VECTOR A0 scalar value", phase_name),
                       32'h00000088, 32'd1, 1, 20, 32'd1, 1, 32'h0000008C);
      check_instr_step($sformatf("%s VECTOR store A0", phase_name),
                       32'h0000008C, 32'd0, 0, 0, 32'd0, 0, 32'h00000090);
      check_instr_step($sformatf("%s VECTOR A1 scalar value", phase_name),
                       32'h00000090, 32'd2, 1, 20, 32'd2, 1, 32'h00000094);
      check_instr_step($sformatf("%s VECTOR store A1", phase_name),
                       32'h00000094, 32'd0, 0, 0, 32'd0, 0, 32'h00000098);
      check_instr_step($sformatf("%s VECTOR A2 scalar value", phase_name),
                       32'h00000098, 32'd3, 1, 20, 32'd3, 1, 32'h0000009C);
      check_instr_step($sformatf("%s VECTOR store A2", phase_name),
                       32'h0000009C, 32'd0, 0, 0, 32'd0, 0, 32'h000000A0);
      check_instr_step($sformatf("%s VECTOR A3 scalar value", phase_name),
                       32'h000000A0, 32'd4, 1, 20, 32'd4, 1, 32'h000000A4);
      check_instr_step($sformatf("%s VECTOR store A3", phase_name),
                       32'h000000A4, 32'd0, 0, 0, 32'd0, 0, 32'h000000A8);

      check_instr_step($sformatf("%s VECTOR B0 scalar value", phase_name),
                       32'h000000A8, 32'd10, 1, 20, 32'd10, 1, 32'h000000AC);
      check_instr_step($sformatf("%s VECTOR store B0", phase_name),
                       32'h000000AC, 32'd0, 0, 0, 32'd0, 0, 32'h000000B0);
      check_instr_step($sformatf("%s VECTOR B1 scalar value", phase_name),
                       32'h000000B0, 32'd20, 1, 20, 32'd20, 1, 32'h000000B4);
      check_instr_step($sformatf("%s VECTOR store B1", phase_name),
                       32'h000000B4, 32'd0, 0, 0, 32'd0, 0, 32'h000000B8);
      check_instr_step($sformatf("%s VECTOR B2 scalar value", phase_name),
                       32'h000000B8, 32'd30, 1, 20, 32'd30, 1, 32'h000000BC);
      check_instr_step($sformatf("%s VECTOR store B2", phase_name),
                       32'h000000BC, 32'd0, 0, 0, 32'd0, 0, 32'h000000C0);
      check_instr_step($sformatf("%s VECTOR B3 scalar value", phase_name),
                       32'h000000C0, 32'd40, 1, 20, 32'd40, 1, 32'h000000C4);
      check_instr_step($sformatf("%s VECTOR store B3", phase_name),
                       32'h000000C4, 32'd0, 0, 0, 32'd0, 0, 32'h000000C8);

      check_instr_step($sformatf("%s VSETVLI x5, x6, e32, m1, ta, ma", phase_name),
                       32'h000000C8, 32'd4, 1, 5, 32'd4, 1, 32'h000000CC);

      check_vector_step($sformatf("%s VLE32 v1, (x24)", phase_name),
                        32'h000000CC, 32'h000000D0, 1, 1,
                        {32'd4, 32'd3, 32'd2, 32'd1});

      check_vector_step($sformatf("%s VLE32 v2, (x25)", phase_name),
                        32'h000000D0, 32'h000000D4, 1, 2,
                        {32'd40, 32'd30, 32'd20, 32'd10});

      check_vector_step($sformatf("%s VADD.VV v3, v1, v2", phase_name),
                        32'h000000D4, 32'h000000D8, 1, 3,
                        {32'd44, 32'd33, 32'd22, 32'd11});

      check_vector_step($sformatf("%s VSE32 add result", phase_name),
                        32'h000000D8, 32'h000000DC, 0, 0, 128'd0);

      check_instr_step($sformatf("%s VECTOR ADD read C0", phase_name),
                       32'h000000DC, 32'd11, 1, 21, 32'd11, 1, 32'h000000E0);
      check_instr_step($sformatf("%s VECTOR ADD read C1", phase_name),
                       32'h000000E0, 32'd22, 1, 22, 32'd22, 1, 32'h000000E4);
      check_instr_step($sformatf("%s VECTOR ADD read C2", phase_name),
                       32'h000000E4, 32'd33, 1, 23, 32'd33, 1, 32'h000000E8);
      check_instr_step($sformatf("%s VECTOR ADD read C3", phase_name),
                       32'h000000E8, 32'd44, 1, 20, 32'd44, 1, 32'h000000EC);

      check_instr_step($sformatf("%s scalar mixed ADDI after vector", phase_name),
                       32'h000000EC, 32'd12, 1, 21, 32'd12, 1, 32'h000000F0);

      check_vector_step($sformatf("%s VSUB.VV v3, v2, v1", phase_name),
                        32'h000000F0, 32'h000000F4, 1, 3,
                        {32'd36, 32'd27, 32'd18, 32'd9});

      check_vector_step($sformatf("%s VSE32 sub result", phase_name),
                        32'h000000F4, 32'h000000F8, 0, 0, 128'd0);

      check_instr_step($sformatf("%s VECTOR SUB read C0", phase_name),
                       32'h000000F8, 32'd9, 1, 21, 32'd9, 1, 32'h000000FC);
      check_instr_step($sformatf("%s VECTOR SUB read C1", phase_name),
                       32'h000000FC, 32'd18, 1, 22, 32'd18, 1, 32'h00000100);
      check_instr_step($sformatf("%s VECTOR SUB read C2", phase_name),
                       32'h00000100, 32'd27, 1, 23, 32'd27, 1, 32'h00000104);
      check_instr_step($sformatf("%s VECTOR SUB read C3", phase_name),
                       32'h00000104, 32'd36, 1, 20, 32'd36, 1, 32'h00000108);

      check_vector_step($sformatf("%s VAND.VV v3, v1, v2", phase_name),
                        32'h00000108, 32'h0000010C, 1, 3,
                        {32'd0, 32'd2, 32'd0, 32'd0});

      check_vector_step($sformatf("%s VSE32 and result", phase_name),
                        32'h0000010C, 32'h00000110, 0, 0, 128'd0);

      check_instr_step($sformatf("%s VECTOR AND read C0", phase_name),
                       32'h00000110, 32'd0, 1, 21, 32'd0, 1, 32'h00000114);
      check_instr_step($sformatf("%s VECTOR AND read C1", phase_name),
                       32'h00000114, 32'd0, 1, 22, 32'd0, 1, 32'h00000118);
      check_instr_step($sformatf("%s VECTOR AND read C2", phase_name),
                       32'h00000118, 32'd2, 1, 23, 32'd2, 1, 32'h0000011C);
      check_instr_step($sformatf("%s VECTOR AND read C3", phase_name),
                       32'h0000011C, 32'd0, 1, 20, 32'd0, 1, 32'h00000120);

      check_vector_step($sformatf("%s VOR.VV v3, v1, v2", phase_name),
                        32'h00000120, 32'h00000124, 1, 3,
                        {32'd44, 32'd31, 32'd22, 32'd11});

      check_vector_step($sformatf("%s VSE32 or result", phase_name),
                        32'h00000124, 32'h00000128, 0, 0, 128'd0);

      check_instr_step($sformatf("%s VECTOR OR read C0", phase_name),
                       32'h00000128, 32'd11, 1, 21, 32'd11, 1, 32'h0000012C);
      check_instr_step($sformatf("%s VECTOR OR read C1", phase_name),
                       32'h0000012C, 32'd22, 1, 22, 32'd22, 1, 32'h00000130);
      check_instr_step($sformatf("%s VECTOR OR read C2", phase_name),
                       32'h00000130, 32'd31, 1, 23, 32'd31, 1, 32'h00000134);
      check_instr_step($sformatf("%s VECTOR OR read C3", phase_name),
                       32'h00000134, 32'd44, 1, 20, 32'd44, 1, 32'h00000138);

      check_instr_step($sformatf("%s final vector-program NOP", phase_name),
                       32'h00000138, 32'h00000000, 0, 0, 32'h00000000, 1, 32'h0000013C);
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

    // In normal mode, debug_stream_mode is 0. The CPU should execute the same
    // mixed scalar/vector program after reset, but stream_out should remain idle.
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
