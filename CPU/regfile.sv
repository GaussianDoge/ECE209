module regfile (
    input  logic        clk,
    input  logic        rst,
    input  logic [4:0]  rs1_addr,
    input  logic [4:0]  rs2_addr,
    input  logic [4:0]  rd_addr,
    input  logic [31:0] rd_wdata,
    input  logic        rd_write_enable,
    output logic [31:0] rs1_rdata,
    output logic [31:0] rs2_rdata,
    output logic        write_back_valid
);
  logic [31:0] regs [31:0];
  integer i;

  always_ff @(posedge clk or posedge rst) begin
    write_back_valid <= 1'b0;
    if (rst) begin
      for (i = 0; i < 32; i = i + 1) begin
        regs[i] <= 32'b0;
      end
      write_back_valid <= 1'b0;
    end else begin
        if (rd_write_enable) begin
            regs[rd_addr] <= rd_wdata;
            write_back_valid <= 1'b1;
        end
    end
  end

  assign rs1_rdata = (rs1_addr == 5'd0) ? 32'b0 : regs[rs1_addr];
  assign rs2_rdata = (rs2_addr == 5'd0) ? 32'b0 : regs[rs2_addr];
endmodule