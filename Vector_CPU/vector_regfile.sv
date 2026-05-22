module vector_regfile #(
    parameter int VREG_COUNT = 4
) (
    input  logic        clk,
    input  logic        rst,

    input  logic [4:0]  rs1_addr_i,
    input  logic [4:0]  rs2_addr_i,
    input  logic [4:0]  rd_addr_i,

    output logic [127:0] rs1_vec_o,
    output logic [127:0] rs2_vec_o,
    output logic [127:0] rd_vec_o,

    input  logic        write_enable_i,
    input  logic [4:0]  write_addr_i,
    input  logic [127:0] write_data_i
);

  logic [127:0] vreg [0:VREG_COUNT-1];
  integer i;

  function automatic logic [127:0] read_vreg(input logic [4:0] addr);
    if (addr < VREG_COUNT) begin
      read_vreg = vreg[addr[1:0]];
    end else begin
      read_vreg = 128'd0;
    end
  endfunction

  always_comb begin
    rs1_vec_o = read_vreg(rs1_addr_i);
    rs2_vec_o = read_vreg(rs2_addr_i);
    rd_vec_o  = read_vreg(rd_addr_i);
  end

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      for (i = 0; i < VREG_COUNT; i = i + 1) begin
        vreg[i] <= 128'd0;
      end
    end else if (write_enable_i && (write_addr_i < VREG_COUNT)) begin
      vreg[write_addr_i[1:0]] <= write_data_i;
    end
  end
endmodule
