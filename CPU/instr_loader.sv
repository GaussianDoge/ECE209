module instr_loader #(
    parameter int IMEM_WORDS = 256,
    localparam int IMEM_AW   = $clog2(IMEM_WORDS)
) (
    input  logic               clk,
    input  logic               rst,
    input  logic               load_mode,
    input  logic [7:0]         in_data,
    input  logic               in_valid,
    output logic               in_ready,
    output logic               imem_we_o,
    output logic [IMEM_AW-1:0] imem_waddr_o,
    output logic [31:0]        imem_wdata_o
);
  logic [1:0] byte_count_q;
  logic [7:0] b0_q, b1_q, b2_q;
  logic [IMEM_AW-1:0] word_addr_q;
  logic load_mode_q;

  assign in_ready = load_mode;

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      byte_count_q <= 2'd0;
      b0_q         <= 8'b0;
      b1_q         <= 8'b0;
      b2_q         <= 8'b0;
      word_addr_q  <= '0;
      load_mode_q  <= 1'b0;
      imem_we_o    <= 1'b0;
      imem_waddr_o <= '0;
      imem_wdata_o <= 32'b0;
    end else begin
      load_mode_q <= load_mode;
      imem_we_o   <= 1'b0;

      if (load_mode && !load_mode_q) begin
        byte_count_q <= 2'd0;
        word_addr_q  <= '0;
      end else if (load_mode && in_valid) begin
        unique case (byte_count_q)
          2'd0: begin
            b0_q <= in_data;
            byte_count_q <= 2'd1;
          end
          2'd1: begin
            b1_q <= in_data;
            byte_count_q <= 2'd2;
          end
          2'd2: begin
            b2_q <= in_data;
            byte_count_q <= 2'd3;
          end
          default: begin
            imem_we_o    <= 1'b1;
            imem_waddr_o <= word_addr_q;
            imem_wdata_o <= {in_data, b2_q, b1_q, b0_q};
            word_addr_q  <= word_addr_q + 1'b1;
            byte_count_q <= 2'd0;
          end
        endcase
      end
    end
  end
endmodule