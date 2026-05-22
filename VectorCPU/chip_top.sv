module chip_top #(
    parameter int IMEM_WORDS     = 32,
    parameter int DATA_MEM_BYTES = 64
) (
    inout  wire         VDD,
    inout  wire         VSS,

    input  logic        clk,
    input  logic        rst,
    input  logic        load_mode,
    input  logic        cpu_en,

    input  logic        debug_stream_mode,

    input  logic [7:0]  instr_byte_in,
    input  logic        instr_byte_valid,

    output logic [7:0]  stream_data_out,
    output logic        stream_valid_out
);
/*
VLEN = 128
SEW  = 32 only
LMUL = 1 only
v0-v3 only
4-lane 32-bit SIMD ALU
unmasked vector instructions only
*/

  logic [31:0] write_back_data;
  logic        write_back_valid;

  logic        stream_busy;

  logic        debug_stream_stall;
  logic        core_cpu_en;

  // Stall the CPU while stream_out
  // stream_done is high during the final byte, so the CPU can resume on the
  assign debug_stream_stall = debug_stream_mode && (write_back_valid || stream_busy);

  assign core_cpu_en = cpu_en && !load_mode && !debug_stream_stall;

  core #(
      .IMEM_WORDS     (IMEM_WORDS),
      .DATA_MEM_BYTES (DATA_MEM_BYTES)
  ) u_core (
      .clk              (clk),
      .rst              (rst),
      .load_mode        (load_mode),
      .cpu_en           (core_cpu_en),
      .debug_stream_mode(debug_stream_mode),

      .instr_byte_in    (instr_byte_in),
      .instr_byte_valid (instr_byte_valid),

      .illegal_insn     (),
      .write_back_data  (write_back_data),
      .write_back_valid (write_back_valid)
  );

  stream_out u_stream_out (
      .clk            (clk),
      .rst            (rst),
      .debug_mode     (debug_stream_mode),
      .input_valid    (write_back_valid),
      .data_in        (write_back_data),
      .stream_out_data (stream_data_out),
      .valid_out      (stream_valid_out),
      .busy           (stream_busy)
  );

endmodule
