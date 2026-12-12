// Test programs for the Vector CPU chip, shared by pcb_test_top (tests the
// real chip) and chip_emulator (the FPGA pretending to be the chip), so both
// load identical code. Generated from FPGA-Testing/vectors/<name>.json.
//   image(p):    32-word program, word 0 in bits [31:0]; unused words are
//                zero (an illegal instruction: the CPU halts there).
//   expected(p): the debug stream, 4 little-endian bytes per register write,
//                byte 0 in bits [7:0].
// PROGRAM: 0 = smoke_safe01, 1 = smoke, 2 = addi01, 3 = alu5, 4 = scalar_all, 5 = vector_all, 6 = mix_all
package chip_programs;
    localparam int MAX_EXPECTED_BYTES = 172;

    function automatic logic [1023:0] image(input int p);
        logic [1023:0] r;
        r = '0;
        case (p)
            0: begin  // smoke_safe01: addi x1,x0,77; ori x6,x1,0xb0; sltiu x7,x1,200
                r[32*0  +: 32] = 32'h04d00093;
                r[32*1  +: 32] = 32'h0b00e313;
                r[32*2  +: 32] = 32'h0c80b393;
            end
            1: begin  // smoke: addi x1,x0,45; ori x2,x1,0x50; sltiu x3,x1,100
                r[32*0  +: 32] = 32'h02d00093;
                r[32*1  +: 32] = 32'h0500e113;
                r[32*2  +: 32] = 32'h0640b193;
            end
            2: begin  // addi01: addi x1,x0,77
                r[32*0  +: 32] = 32'h04d00093;
            end
            3: begin  // alu5: addi x1,x0,77; addi x6,x0,50; sub x7,x1,x6; ori x8,x1,50; sltiu x9,x7,48
                r[32*0  +: 32] = 32'h04d00093;
                r[32*1  +: 32] = 32'h03200313;
                r[32*2  +: 32] = 32'h406083b3;
                r[32*3  +: 32] = 32'h0320e413;
                r[32*4  +: 32] = 32'h0303b493;
            end
            4: begin  // scalar_all: every scalar instruction
                r[32*0  +: 32] = 32'h000120b7;  // 0x00  lui   x1, 0x12        x1  = 0x00012000
                r[32*1  +: 32] = 32'h03408113;  // 0x04  addi  x2, x1, 0x34    x2  = 0x00012034
                r[32*2  +: 32] = 32'h05a06193;  // 0x08  ori   x3, x0, 0x5a    x3  = 0x5a
                r[32*3  +: 32] = 32'h0641b213;  // 0x0c  sltiu x4, x3, 100     x4  = 1 (0x5a < 100)
                r[32*4  +: 32] = 32'h0101b293;  // 0x10  sltiu x5, x3, 16      x5  = 0 (0x5a >= 16)
                r[32*5  +: 32] = 32'h00400313;  // 0x14  addi  x6, x0, 4       x6  = 4
                r[32*6  +: 32] = 32'h406183b3;  // 0x18  sub   x7, x3, x6      x7  = 0x56
                r[32*7  +: 32] = 32'h00317433;  // 0x1c  and   x8, x2, x3      x8  = 0x10
                r[32*8  +: 32] = 32'h406154b3;  // 0x20  sra   x9, x2, x6      x9  = 0x1203
                r[32*9  +: 32] = 32'h00202023;  // 0x24  sw    x2, 0(x0)       mem[0..3] = 34 20 01 00 (no stream)
                r[32*10 +: 32] = 32'h00002503;  // 0x28  lw    x10, 0(x0)      x10 = 0x00012034
                r[32*11 +: 32] = 32'h00104583;  // 0x2c  lbu   x11, 1(x0)      x11 = 0x20 (byte lane 1)
                r[32*12 +: 32] = 32'h00202223;  // 0x30  sw    x2, 4(x0)       mem[4..7] = 34 20 01 00 (no stream)
                r[32*13 +: 32] = 32'h00301223;  // 0x34  sh    x3, 4(x0)       mem[4..5] = 5a 00 (no stream)
                r[32*14 +: 32] = 32'h00402603;  // 0x38  lw    x12, 4(x0)      x12 = 0x0001005a (sh kept the upper half)
                r[32*15 +: 32] = 32'h00021463;  // 0x3c  bne   x4, x0, +8      taken: skips the next instruction
                r[32*16 +: 32] = 32'h06300693;  // 0x40  addi  x13, x0, 0x63   skipped (0x63 must never appear)
                r[32*17 +: 32] = 32'h00029463;  // 0x44  bne   x5, x0, +8      not taken
                r[32*18 +: 32] = 32'h02a00693;  // 0x48  addi  x13, x0, 0x2a   x13 = 0x2a
                r[32*19 +: 32] = 32'h05800713;  // 0x4c  addi  x14, x0, 0x58   x14 = 0x58 (jump target)
                r[32*20 +: 32] = 32'h000707e7;  // 0x50  jalr  x15, 0(x14)     x15 = 0x54, jump to 0x58
                r[32*21 +: 32] = 32'h06300813;  // 0x54  addi  x16, x0, 0x63   skipped
                r[32*22 +: 32] = 32'h01100013;  // 0x58  addi  x0, x0, 0x11    writes x0: no stream
                r[32*23 +: 32] = 32'h07f06893;  // 0x5c  ori   x17, x0, 0x7f   x17 = 0x7f (end marker)
            end
            5: begin  // vector_all: every vector instruction (minimal scalar setup)
                r[32*0  +: 32] = 32'h00300093;  // 0x00  addi  x1, x0, 0x03    setup: mem[0]  = 0x03
                r[32*1  +: 32] = 32'h00102023;  // 0x04  sw    x1, 0(x0)
                r[32*2  +: 32] = 32'h01500093;  // 0x08  addi  x1, x0, 0x15    setup: mem[4]  = 0x15
                r[32*3  +: 32] = 32'h00102223;  // 0x0c  sw    x1, 4(x0)
                r[32*4  +: 32] = 32'h02600093;  // 0x10  addi  x1, x0, 0x26    setup: mem[8]  = 0x26
                r[32*5  +: 32] = 32'h00102423;  // 0x14  sw    x1, 8(x0)
                r[32*6  +: 32] = 32'h03100093;  // 0x18  addi  x1, x0, 0x31    setup: mem[12] = 0x31
                r[32*7  +: 32] = 32'h00102623;  // 0x1c  sw    x1, 12(x0)
                r[32*8  +: 32] = 32'h04d00093;  // 0x20  addi  x1, x0, 0x4d    setup: mem[16] = 0x4d
                r[32*9  +: 32] = 32'h00102823;  // 0x24  sw    x1, 16(x0)
                r[32*10 +: 32] = 32'h00400113;  // 0x28  addi  x2, x0, 4       base of B
                r[32*11 +: 32] = 32'h02000193;  // 0x2c  addi  x3, x0, 32      base of C
                r[32*12 +: 32] = 32'h0d007257;  // 0x30  vsetvli x4, x0, e32,m1,ta,ma   vl = x4 = 4
                r[32*13 +: 32] = 32'h02006087;  // 0x34  vle32.v v1, (x0)      v1 = A = [03 15 26 31]
                r[32*14 +: 32] = 32'h02016107;  // 0x38  vle32.v v2, (x2)      v2 = B = [15 26 31 4d]
                r[32*15 +: 32] = 32'h022081d7;  // 0x3c  vadd.vv v3, v2, v1    v3 = B + A = [18 3b 57 7e]
                r[32*16 +: 32] = 32'h0201e1a7;  // 0x40  vse32.v v3, (x3)      mem[32..47] = v3 (no stream)
                r[32*17 +: 32] = 32'h0a208057;  // 0x44  vsub.vv v0, v2, v1    v0 = B - A = [12 11 0b 1c]
                r[32*18 +: 32] = 32'h262081d7;  // 0x48  vand.vv v3, v2, v1    v3 = B & A = [01 04 20 01]
                r[32*19 +: 32] = 32'h2a208057;  // 0x4c  vor.vv  v0, v2, v1    v0 = B | A = [17 37 37 7d]
                r[32*20 +: 32] = 32'h0201e187;  // 0x50  vle32.v v3, (x3)      read back C = [18 3b 57 7e]
            end
            6: begin  // mix_all: all 20 instructions, scalar and vector mixed
                r[32*0  +: 32] = 32'h000120b7;  // 0x00  lui   x1, 0x12        x1  = 0x00012000
                r[32*1  +: 32] = 32'h03408113;  // 0x04  addi  x2, x1, 0x34    x2  = 0x00012034 = a0
                r[32*2  +: 32] = 32'h00202023;  // 0x08  sw    x2, 0(x0)       mem[0]  = a0 (no stream)
                r[32*3  +: 32] = 32'h02a06193;  // 0x0c  ori   x3, x0, 0x2a    x3  = 0x2a = a3
                r[32*4  +: 32] = 32'h0301b213;  // 0x10  sltiu x4, x3, 0x30    x4  = 1 = a1 (0x2a < 0x30)
                r[32*5  +: 32] = 32'h00402223;  // 0x14  sw    x4, 4(x0)       mem[4]  = a1 (no stream)
                r[32*6  +: 32] = 32'h00202423;  // 0x18  sw    x2, 8(x0)       mem[8]  = 0x00012034 (no stream)
                r[32*7  +: 32] = 32'h00301423;  // 0x1c  sh    x3, 8(x0)       mem[8]  = 0x0001002a = a2: low half replaced (no stream)
                r[32*8  +: 32] = 32'h00302623;  // 0x20  sw    x3, 12(x0)      mem[12] = a3 (no stream)
                r[32*9  +: 32] = 32'h0d0072d7;  // 0x24  vsetvli x5, x0, e32,m1,ta,ma   vl = x5 = 4
                r[32*10 +: 32] = 32'h02006087;  // 0x28  vle32.v v1, (x0)      v1 = A = [00012034 1 0001002a 2a]
                r[32*11 +: 32] = 32'h02108157;  // 0x2c  vadd.vv v2, v1, v1    v2 = 2A = [00024068 2 00020054 54]
                r[32*12 +: 32] = 32'h01000313;  // 0x30  addi  x6, x0, 16      x6  = 16
                r[32*13 +: 32] = 32'h02036127;  // 0x34  vse32.v v2, (x6)      mem[16..31] = v2 (no stream)
                r[32*14 +: 32] = 32'h00800393;  // 0x38  addi  x7, x0, 8       x7  = 8
                r[32*15 +: 32] = 32'h0203e187;  // 0x3c  vle32.v v3, (x7)      v3 = mem[8..23] = [0001002a 2a 00024068 2] (sh, sw, vse32 data)
                r[32*16 +: 32] = 32'h2a308057;  // 0x40  vor.vv  v0, v3, v1    v0 = v3 | v1 = [0001203e 2b 0003406a 2a]
                r[32*17 +: 32] = 32'h00021463;  // 0x44  bne   x4, x0, +8      taken: skips the vadd
                r[32*18 +: 32] = 32'h023181d7;  // 0x48  vadd.vv v3, v3, v3    skipped (must not stream)
                r[32*19 +: 32] = 32'h0a008157;  // 0x4c  vsub.vv v2, v0, v1    v2 = v0 - v1 = [0a 2a 00024040 0]
                r[32*20 +: 32] = 32'h263081d7;  // 0x50  vand.vv v3, v3, v1    v3 = v3 & v1 = [00010020 0 28 2]
                r[32*21 +: 32] = 32'h01802403;  // 0x54  lw    x8, 24(x0)      x8  = 0x00020054 (written by vse32)
                r[32*22 +: 32] = 32'h01104483;  // 0x58  lbu   x9, 17(x0)      x9  = 0x40 (byte 1 of vse32's 00024068)
                r[32*23 +: 32] = 32'h40545533;  // 0x5c  sra   x10, x8, x5     x10 = 0x00002005 (shift by vl = 4)
                r[32*24 +: 32] = 32'h002475b3;  // 0x60  and   x11, x8, x2     x11 = 0x14
                r[32*25 +: 32] = 32'h40348633;  // 0x64  sub   x12, x9, x3     x12 = 0x16
                r[32*26 +: 32] = 32'h07400693;  // 0x68  addi  x13, x0, 0x74   x13 = 0x74 (jump target)
                r[32*27 +: 32] = 32'h00068767;  // 0x6c  jalr  x14, 0(x13)     x14 = 0x70, jump to 0x74
                r[32*28 +: 32] = 32'h0a108057;  // 0x70  vsub.vv v0, v1, v1    skipped (must not stream)
                r[32*29 +: 32] = 32'h02036007;  // 0x74  vle32.v v0, (x6)      v0 = mem[16..31] = [00024068 2 00020054 54]
                r[32*30 +: 32] = 32'h07f06793;  // 0x78  ori   x15, x0, 0x7f   x15 = 0x7f (end marker)
            end
            default: ;
        endcase
        return r;
    endfunction

    function automatic logic [8*MAX_EXPECTED_BYTES-1:0] expected(input int p);
        logic [8*MAX_EXPECTED_BYTES-1:0] r;
        r = '0;
        case (p)
            0: begin  // smoke_safe01
                r[32*0  +: 32] = 32'h0000004d; r[32*1  +: 32] = 32'h000000fd; r[32*2  +: 32] = 32'h00000001;
            end
            1: begin  // smoke
                r[32*0  +: 32] = 32'h0000002d; r[32*1  +: 32] = 32'h0000007d; r[32*2  +: 32] = 32'h00000001;
            end
            2: begin  // addi01
                r[32*0  +: 32] = 32'h0000004d;
            end
            3: begin  // alu5
                r[32*0  +: 32] = 32'h0000004d; r[32*1  +: 32] = 32'h00000032; r[32*2  +: 32] = 32'h0000001b; r[32*3  +: 32] = 32'h0000007f;
                r[32*4  +: 32] = 32'h00000001;
            end
            4: begin  // scalar_all
                r[32*0  +: 32] = 32'h00012000; r[32*1  +: 32] = 32'h00012034; r[32*2  +: 32] = 32'h0000005a; r[32*3  +: 32] = 32'h00000001;
                r[32*4  +: 32] = 32'h00000000; r[32*5  +: 32] = 32'h00000004; r[32*6  +: 32] = 32'h00000056; r[32*7  +: 32] = 32'h00000010;
                r[32*8  +: 32] = 32'h00001203; r[32*9  +: 32] = 32'h00012034; r[32*10 +: 32] = 32'h00000020; r[32*11 +: 32] = 32'h0001005a;
                r[32*12 +: 32] = 32'h0000002a; r[32*13 +: 32] = 32'h00000058; r[32*14 +: 32] = 32'h00000054; r[32*15 +: 32] = 32'h0000007f;
            end
            5: begin  // vector_all
                r[32*0  +: 32] = 32'h00000003; r[32*1  +: 32] = 32'h00000015; r[32*2  +: 32] = 32'h00000026; r[32*3  +: 32] = 32'h00000031;
                r[32*4  +: 32] = 32'h0000004d; r[32*5  +: 32] = 32'h00000004; r[32*6  +: 32] = 32'h00000020; r[32*7  +: 32] = 32'h00000004;
                r[32*8  +: 32] = 32'h00000003; r[32*9  +: 32] = 32'h00000015; r[32*10 +: 32] = 32'h00000026; r[32*11 +: 32] = 32'h00000031;
                r[32*12 +: 32] = 32'h00000015; r[32*13 +: 32] = 32'h00000026; r[32*14 +: 32] = 32'h00000031; r[32*15 +: 32] = 32'h0000004d;
                r[32*16 +: 32] = 32'h00000018; r[32*17 +: 32] = 32'h0000003b; r[32*18 +: 32] = 32'h00000057; r[32*19 +: 32] = 32'h0000007e;
                r[32*20 +: 32] = 32'h00000012; r[32*21 +: 32] = 32'h00000011; r[32*22 +: 32] = 32'h0000000b; r[32*23 +: 32] = 32'h0000001c;
                r[32*24 +: 32] = 32'h00000001; r[32*25 +: 32] = 32'h00000004; r[32*26 +: 32] = 32'h00000020; r[32*27 +: 32] = 32'h00000001;
                r[32*28 +: 32] = 32'h00000017; r[32*29 +: 32] = 32'h00000037; r[32*30 +: 32] = 32'h00000037; r[32*31 +: 32] = 32'h0000007d;
                r[32*32 +: 32] = 32'h00000018; r[32*33 +: 32] = 32'h0000003b; r[32*34 +: 32] = 32'h00000057; r[32*35 +: 32] = 32'h0000007e;
            end
            6: begin  // mix_all
                r[32*0  +: 32] = 32'h00012000; r[32*1  +: 32] = 32'h00012034; r[32*2  +: 32] = 32'h0000002a; r[32*3  +: 32] = 32'h00000001;
                r[32*4  +: 32] = 32'h00000004; r[32*5  +: 32] = 32'h00012034; r[32*6  +: 32] = 32'h00000001; r[32*7  +: 32] = 32'h0001002a;
                r[32*8  +: 32] = 32'h0000002a; r[32*9  +: 32] = 32'h00024068; r[32*10 +: 32] = 32'h00000002; r[32*11 +: 32] = 32'h00020054;
                r[32*12 +: 32] = 32'h00000054; r[32*13 +: 32] = 32'h00000010; r[32*14 +: 32] = 32'h00000008; r[32*15 +: 32] = 32'h0001002a;
                r[32*16 +: 32] = 32'h0000002a; r[32*17 +: 32] = 32'h00024068; r[32*18 +: 32] = 32'h00000002; r[32*19 +: 32] = 32'h0001203e;
                r[32*20 +: 32] = 32'h0000002b; r[32*21 +: 32] = 32'h0003406a; r[32*22 +: 32] = 32'h0000002a; r[32*23 +: 32] = 32'h0000000a;
                r[32*24 +: 32] = 32'h0000002a; r[32*25 +: 32] = 32'h00024040; r[32*26 +: 32] = 32'h00000000; r[32*27 +: 32] = 32'h00010020;
                r[32*28 +: 32] = 32'h00000000; r[32*29 +: 32] = 32'h00000028; r[32*30 +: 32] = 32'h00000002; r[32*31 +: 32] = 32'h00020054;
                r[32*32 +: 32] = 32'h00000040; r[32*33 +: 32] = 32'h00002005; r[32*34 +: 32] = 32'h00000014; r[32*35 +: 32] = 32'h00000016;
                r[32*36 +: 32] = 32'h00000074; r[32*37 +: 32] = 32'h00000070; r[32*38 +: 32] = 32'h00024068; r[32*39 +: 32] = 32'h00000002;
                r[32*40 +: 32] = 32'h00020054; r[32*41 +: 32] = 32'h00000054; r[32*42 +: 32] = 32'h0000007f;
            end
            default: ;
        endcase
        return r;
    endfunction

    function automatic int expected_bytes(input int p);
        case (p)
            0: return 12;  // smoke_safe01
            1: return 12;  // smoke
            2: return 4;  // addi01
            3: return 20;  // alu5
            4: return 64;  // scalar_all
            5: return 144;  // vector_all
            6: return 172;  // mix_all
            default: return 0;
        endcase
    endfunction
endpackage
