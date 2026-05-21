module instr_mem #(
    parameter int IMEM_WORDS = 256,
    localparam int IMEM_AW   = $clog2(IMEM_WORDS)
) (
    input  logic               clk,
    input  logic               rst,
    input  logic               wr_en,
    input  logic [IMEM_AW-1:0] wr_addr,
    input  logic [31:0]        wr_data,
    input  logic [31:0]        cpu_addr,
    output logic [31:0]        cpu_rdata
);
  logic [31:0] mem [0:IMEM_WORDS-1];

  always_ff @(posedge clk) begin
    if (rst) begin
      integer i;
      for (i = 0; i < IMEM_WORDS; i = i + 1) begin
        mem[i] <= 32'b0;
      end
    end else begin
      if (wr_en) begin
        mem[wr_addr] <= wr_data;
      end
    end
  end

  assign cpu_rdata = mem[cpu_addr[IMEM_AW+1:2]];
endmodule
