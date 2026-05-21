package sc_pkg;
  localparam logic [6:0] OPC_LUI    = 7'b0110111;
  localparam logic [6:0] OPC_OP_IMM = 7'b0010011;
  localparam logic [6:0] OPC_OP_R   = 7'b0110011;
  localparam logic [6:0] OPC_LOAD   = 7'b0000011;
  localparam logic [6:0] OPC_STORE  = 7'b0100011;
  localparam logic [6:0] OPC_BRANCH = 7'b1100011;
  localparam logic [6:0] OPC_JALR   = 7'b1100111;

  // RISC-V Vector extension opcodes
  localparam logic [6:0] OPC_VLOAD  = 7'b0000111; // LOAD-FP major opcode
  localparam logic [6:0] OPC_VSTORE = 7'b0100111; // STORE-FP major opcode
  localparam logic [6:0] OPC_VECTOR = 7'b1010111; // OP-V major opcode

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

  localparam logic [2:0] ALU_ADD  = 3'd0;
  localparam logic [2:0] ALU_SUB  = 3'd1;
  localparam logic [2:0] ALU_AND  = 3'd2;
  localparam logic [2:0] ALU_OR   = 3'd3;
  localparam logic [2:0] ALU_SLTU = 3'd4;
  localparam logic [2:0] ALU_SRA  = 3'd5;
  localparam logic [2:0] ALU_PASS = 3'd6;

  localparam logic [2:0] ALU_OP_ADD    = 3'd0; // 000: load/store/JALR address add
  localparam logic [2:0] ALU_OP_SUB    = 3'd1; // 001: BNE compare uses subtraction
  localparam logic [2:0] ALU_OP_R_TYPE = 3'd2; // 010: decode R-type using funct7/funct3
  localparam logic [2:0] ALU_OP_I_TYPE = 3'd3; // 011: decode I-type using funct3
  localparam logic [2:0] ALU_OP_U_TYPE = 3'd4; // 100: LUI pass immediate

  localparam logic [1:0] WB_ALU = 2'd0;
  localparam logic [1:0] WB_MEM = 2'd1;
  localparam logic [1:0] WB_PC4 = 2'd2;

  localparam logic [1:0] IMM_I = 2'd0;
  localparam logic [1:0] IMM_S = 2'd1;
  localparam logic [1:0] IMM_B = 2'd2;
  localparam logic [1:0] IMM_U = 2'd3;

  localparam logic [1:0] MSIZE_B = 2'd0;
  localparam logic [1:0] MSIZE_H = 2'd1;
  localparam logic [1:0] MSIZE_W = 2'd2;

  // Simplified vector operation enum.
  typedef enum logic [3:0] {
    VEC_NONE    = 4'd0,
    VEC_ILLEGAL = 4'd1,
    VEC_SET_VLI = 4'd2,
    VEC_LOAD32  = 4'd3,
    VEC_STORE32 = 4'd4,
    VEC_ADD_VV  = 4'd5,
    VEC_SUB_VV  = 4'd6,
    VEC_AND_VV  = 4'd7,
    VEC_OR_VV   = 4'd8
  } vec_op_e;

  // Vector funct3 encodings under OP-V.
  localparam logic [2:0] V_F3_OPIVV = 3'b000;
  localparam logic [2:0] V_F3_CFG   = 3'b111;

  // Vector funct6 encodings
  localparam logic [5:0] V_F6_ADD = 6'b000000;
  localparam logic [5:0] V_F6_SUB = 6'b000010;
  localparam logic [5:0] V_F6_AND = 6'b001001;
  localparam logic [5:0] V_F6_OR  = 6'b001010;

  // Vector load/store fields for vle32.v/vse32.v.
  localparam logic [2:0] V_WIDTH_32 = 3'b110;
  localparam logic [1:0] V_MOP_UNIT = 2'b00;
  localparam logic [4:0] V_LSUMOP_UNIT = 5'b00000;
  localparam logic [2:0] V_NF_ONE = 3'b000;

  // vtype fields accepted by this simplified core: e32, m1.
  // vtype immediate bits in vsetvli:
  //   zimm[2:0] = vlmul, zimm[5:3] = vsew, zimm[6] = vta, zimm[7] = vma.
  localparam logic [2:0] V_VSEW_E32 = 3'b010;
  localparam logic [2:0] V_VLMUL_M1 = 3'b000;

  // Vector SIMD ALU operation encodings.
  localparam logic [2:0] VEC_ALU_ADD = 3'd0;
  localparam logic [2:0] VEC_ALU_SUB = 3'd1;
  localparam logic [2:0] VEC_ALU_AND = 3'd2;
  localparam logic [2:0] VEC_ALU_OR  = 3'd3;
endpackage
