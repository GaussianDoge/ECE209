module chip_top #(
    parameter int IMEM_WORDS     = 256,
    parameter int DATA_MEM_BYTES = 1024
) (
    inout  wire         VDD,
    inout  wire         VSS,

    input  logic        clk,
    input  logic        rst,
    input  logic        load_mode,
    input  logic        cpu_en,

    input  logic [7:0]  instr_byte_in,
    input  logic        instr_byte_valid,
    output logic        instr_byte_ready,

    output logic [31:0] write_back_data
);

  core #(
      .IMEM_WORDS     (IMEM_WORDS),
      .DATA_MEM_BYTES (DATA_MEM_BYTES)
  ) u_core (
      .clk              (clk),
      .rst              (rst),
      .load_mode        (load_mode),
      .cpu_en           (cpu_en),

      .instr_byte_in    (instr_byte_in),
      .instr_byte_valid (instr_byte_valid),
      .instr_byte_ready (instr_byte_ready),

      .write_back_data  (write_back_data)
  );

endmodule
