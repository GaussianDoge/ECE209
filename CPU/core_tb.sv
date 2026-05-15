`timescale 1ns/1ps

module core_tb;

  localparam int IMEM_WORDS     = 256;
  localparam int DATA_MEM_BYTES = 1024;

  logic        clk;
  logic        rst;
  logic        load_mode;
  logic        cpu_en;

  logic [7:0]  instr_byte_in;
  logic        instr_byte_valid;
  logic        instr_byte_ready;

  logic [31:0] write_back_data;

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

      .instr_byte_in    (instr_byte_in),
      .instr_byte_valid (instr_byte_valid),
      .instr_byte_ready (instr_byte_ready),

      .write_back_data  (write_back_data)
  );

  initial begin
    clk = 1'b0;
    forever #5ns clk = ~clk;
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
      // Wait a little after the previous posedge/negedge so gate/unit-delay
      // combinational logic has time to settle before sampling write_back_data.
      #1;

      $display("--------------------------------------------------");
      $display("[%0t] Checking %s", $time, instr_name);
`ifdef RTL_SIM
      $display("PC before = 0x%08h, write_back_data = 0x%08h",
               dut.u_core.pc, write_back_data);

      expect_equal({instr_name, " PC before"}, dut.u_core.pc, expected_pc_before);
`else
      $display("write_back_data = 0x%08h", write_back_data);
`endif

      // This is a real top-level output, so it is safe for RTL and sim-syn.
      if (check_wb) begin
        expect_equal({instr_name, " write_back_data"},
                     write_back_data,
                     expected_wb_data);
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

  initial begin
    `ifdef FSDB
      $fsdbDumpfile("waveform.fsdb");
      $fsdbDumpvars(0, core_tb);
      $fsdbDumpMDA();
    `else
      $dumpfile("waveform.fsdb");
      $dumpvars(0, core_tb);
    `endif

    fail_count       = 0;

    rst              = 1'b1;
    load_mode        = 1'b0;
    instr_byte_in    = 8'h00;
    instr_byte_valid = 1'b0;

    repeat (4) @(negedge clk);
    rst = 1'b0;

    @(negedge clk);
    load_mode = 1'b1;

    $display("[%0t] Start loading instructions: rst=%b load_mode=%b cpu_en=%b",
             $time, rst, load_mode, cpu_en);

    load_instruction(enc_u(20'h00012, 5'd1, OPC_LUI));                  // 0x00
    load_instruction(enc_i(12'h034, 5'd1, F3_ADDI, 5'd1, OPC_OP_IMM));  // 0x04
    load_instruction(enc_i(12'h00F, 5'd0, F3_ORI, 5'd2, OPC_OP_IMM));   // 0x08
    load_instruction(enc_i(12'd20, 5'd2, F3_SLTIU, 5'd3, OPC_OP_IMM));  // 0x0C

    load_instruction(enc_r(F7_AND, 5'd2, 5'd1, F3_AND, 5'd4));          // 0x10
    load_instruction(enc_r(F7_SUB, 5'd3, 5'd2, F3_SUB, 5'd5));          // 0x14
    load_instruction(enc_r(F7_SRA, 5'd3, 5'd5, F3_SRA, 5'd6));          // 0x18

    load_instruction(enc_s(12'd0, 5'd6, 5'd0, F3_SW));                  // 0x1C
    load_instruction(enc_i(12'd0, 5'd0, F3_LW, 5'd7, OPC_LOAD));        // 0x20

    load_instruction(enc_s(12'd4, 5'd1, 5'd0, F3_SH));                  // 0x24
    load_instruction(enc_i(12'd4, 5'd0, F3_LBU, 5'd8, OPC_LOAD));       // 0x28

    load_instruction(enc_b(13'sd8, 5'd6, 5'd8, F3_BNE));                // 0x2C
    load_instruction(enc_i(12'd99, 5'd0, F3_ADDI, 5'd9, OPC_OP_IMM));   // 0x30 skipped
    load_instruction(enc_i(12'd55, 5'd0, F3_ADDI, 5'd9, OPC_OP_IMM));   // 0x34

    load_instruction(enc_i(12'd68, 5'd0, F3_ADDI, 5'd11, OPC_OP_IMM));  // 0x38
    load_instruction(enc_i(12'd0, 5'd11, F3_JALR, 5'd10, OPC_JALR));    // 0x3C
    load_instruction(enc_i(12'd77, 5'd0, F3_ADDI, 5'd12, OPC_OP_IMM));  // 0x40 skipped
    load_instruction(enc_i(12'd88, 5'd0, F3_ADDI, 5'd13, OPC_OP_IMM));  // 0x44

    load_instruction(enc_b(-13'sd4, 5'd0, 5'd0, F3_BNE));               // 0x48 not taken
    load_instruction(enc_i(12'd99, 5'd0, F3_ADDI, 5'd14, OPC_OP_IMM));  // 0x4C

    load_instruction(enc_i(12'd0, 5'd0, F3_ADDI, 5'd0, OPC_OP_IMM));    // 0x50 NOP

    @(negedge clk);
    instr_byte_valid = 1'b0;
    instr_byte_in    = 8'h00;

    @(negedge clk);
    load_mode = 1'b0;

    @(negedge clk);

`ifdef RTL_SIM
    $display("[%0t] Start CPU run: rst=%b load_mode=%b cpu_en=%b pc=0x%08h",
             $time, rst, load_mode, cpu_en, dut.u_core.pc);
`else
    $display("[%0t] Start CPU run: rst=%b load_mode=%b cpu_en=%b",
             $time, rst, load_mode, cpu_en);
`endif

    check_instr_step("LUI x1",
                     32'h00000000,
                     32'h00012000, 1,
                     1, 32'h00012000, 1,
                     32'h00000004);

    check_instr_step("ADDI x1",
                     32'h00000004,
                     32'h00012034, 1,
                     1, 32'h00012034, 1,
                     32'h00000008);

    check_instr_step("ORI x2",
                     32'h00000008,
                     32'h0000000F, 1,
                     2, 32'h0000000F, 1,
                     32'h0000000C);

    check_instr_step("SLTIU x3",
                     32'h0000000C,
                     32'h00000001, 1,
                     3, 32'h00000001, 1,
                     32'h00000010);

    check_instr_step("AND x4",
                     32'h00000010,
                     32'h00000004, 1,
                     4, 32'h00000004, 1,
                     32'h00000014);

    check_instr_step("SUB x5",
                     32'h00000014,
                     32'h0000000E, 1,
                     5, 32'h0000000E, 1,
                     32'h00000018);

    check_instr_step("SRA x6",
                     32'h00000018,
                     32'h00000007, 1,
                     6, 32'h00000007, 1,
                     32'h0000001C);

    check_instr_step("SW x6, 0(x0)",
                     32'h0000001C,
                     32'h00000000, 0,
                     0, 32'h00000000, 0,
                     32'h00000020);

    check_instr_step("LW x7",
                     32'h00000020,
                     32'h00000007, 1,
                     7, 32'h00000007, 1,
                     32'h00000024);

    check_instr_step("SH x1, 4(x0)",
                     32'h00000024,
                     32'h00000004, 0,
                     0, 32'h00000000, 0,
                     32'h00000028);

    check_instr_step("LBU x8",
                     32'h00000028,
                     32'h00000034, 1,
                     8, 32'h00000034, 1,
                     32'h0000002C);

    check_instr_step("BNE taken",
                     32'h0000002C,
                     32'h0000002D, 0,
                     0, 32'h00000000, 0,
                     32'h00000034);

    check_instr_step("ADDI x9 = 55",
                     32'h00000034,
                     32'h00000037, 1,
                     9, 32'h00000037, 1,
                     32'h00000038);

    check_instr_step("ADDI x11 = 68",
                     32'h00000038,
                     32'h00000044, 1,
                     11, 32'h00000044, 1,
                     32'h0000003C);

    check_instr_step("JALR x10",
                     32'h0000003C,
                     32'h00000040, 1,
                     10, 32'h00000040, 1,
                     32'h00000044);

    check_instr_step("ADDI x13 = 88",
                     32'h00000044,
                     32'h00000058, 1,
                     13, 32'h00000058, 1,
                     32'h00000048);

    check_instr_step("BNE not taken",
                     32'h00000048,
                     32'h00000000, 0,
                     0, 32'h00000000, 0,
                     32'h0000004C);

    check_instr_step("ADDI x14 = 99",
                     32'h0000004C,
                     32'h00000063, 1,
                     14, 32'h00000063, 1,
                     32'h00000050);

    check_instr_step("NOP",
                     32'h00000050,
                     32'h00000000, 1,
                     0, 32'h00000000, 1,
                     32'h00000054);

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