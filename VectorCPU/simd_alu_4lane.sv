module simd_alu_4lane (
    input  logic [2:0]   op,
    input  logic [2:0]   vl,
    input  logic         tail_agnostic,

    input  logic [127:0] vs2_vec,
    input  logic [127:0] vs1_vec,
    input  logic [127:0] old_vd_vec,

    output logic [127:0] vd_vec
);
  import sc_pkg::*;

  logic [31:0] vs2_0, vs2_1, vs2_2, vs2_3;
  logic [31:0] vs1_0, vs1_1, vs1_2, vs1_3;
  logic [31:0] y0, y1, y2, y3;

  assign vs2_0 = vs2_vec[31:0];
  assign vs2_1 = vs2_vec[63:32];
  assign vs2_2 = vs2_vec[95:64];
  assign vs2_3 = vs2_vec[127:96];

  assign vs1_0 = vs1_vec[31:0];
  assign vs1_1 = vs1_vec[63:32];
  assign vs1_2 = vs1_vec[95:64];
  assign vs1_3 = vs1_vec[127:96];

  always_comb begin
    y0 = 32'd0;
    y1 = 32'd0;
    y2 = 32'd0;
    y3 = 32'd0;

    unique case (op)
      VEC_ALU_ADD: begin
        y0 = vs2_0 + vs1_0;
        y1 = vs2_1 + vs1_1;
        y2 = vs2_2 + vs1_2;
        y3 = vs2_3 + vs1_3;
      end

      VEC_ALU_SUB: begin
        y0 = vs2_0 - vs1_0;
        y1 = vs2_1 - vs1_1;
        y2 = vs2_2 - vs1_2;
        y3 = vs2_3 - vs1_3;
      end

      VEC_ALU_AND: begin
        y0 = vs2_0 & vs1_0;
        y1 = vs2_1 & vs1_1;
        y2 = vs2_2 & vs1_2;
        y3 = vs2_3 & vs1_3;
      end

      VEC_ALU_OR: begin
        y0 = vs2_0 | vs1_0;
        y1 = vs2_1 | vs1_1;
        y2 = vs2_2 | vs1_2;
        y3 = vs2_3 | vs1_3;
      end

      default: begin
        y0 = 32'd0;
        y1 = 32'd0;
        y2 = 32'd0;
        y3 = 32'd0;
      end
    endcase
  end

  // Tail policy for inactive lanes:
  //   tail_agnostic = 0 (tu): keep old destination lane value.
  //   tail_agnostic = 1 (ta): write all 1s to inactive tail lanes.
  // RVV allows agnostic lanes to be overwritten; all 1s is a simple deterministic choice.
  always_comb begin
    vd_vec = old_vd_vec;

    if (vl > 3'd0) begin
      vd_vec[31:0] = y0;
    end else if (tail_agnostic) begin
      vd_vec[31:0] = 32'hFFFF_FFFF;
    end

    if (vl > 3'd1) begin
      vd_vec[63:32] = y1;
    end else if (tail_agnostic) begin
      vd_vec[63:32] = 32'hFFFF_FFFF;
    end

    if (vl > 3'd2) begin
      vd_vec[95:64] = y2;
    end else if (tail_agnostic) begin
      vd_vec[95:64] = 32'hFFFF_FFFF;
    end

    if (vl > 3'd3) begin
      vd_vec[127:96] = y3;
    end else if (tail_agnostic) begin
      vd_vec[127:96] = 32'hFFFF_FFFF;
    end
  end

endmodule
