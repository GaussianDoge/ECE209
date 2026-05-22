module data_memory #(
    parameter int DATA_MEM_BYTES = 1024,
    localparam int DATA_MEM_ADDR_WIDTH = $clog2(DATA_MEM_BYTES)
) (
    input  logic        clk,
    input  logic        rst,

    input  logic        data_mem_req,
    input  logic        data_mem_write_en,
    input  logic [1:0]  data_mem_access_size,
    input  logic [31:0] data_mem_addr,
    input  logic [31:0] data_mem_write_data,
    output logic [31:0] data_mem_read_data
);
  import sc_pkg::*;

  logic [7:0] byte_memory [0:DATA_MEM_BYTES-1];

  logic [31:0] word_aligned_addr;

  assign word_aligned_addr = {data_mem_addr[31:2], 2'b00};

  function automatic logic addr_in_data_mem_range(input logic [31:0] byte_addr);
    addr_in_data_mem_range = (byte_addr < DATA_MEM_BYTES);
  endfunction

  function automatic logic [7:0] read_data_byte(input logic [31:0] byte_addr);
    if (addr_in_data_mem_range(byte_addr)) begin
      read_data_byte = byte_memory[byte_addr[DATA_MEM_ADDR_WIDTH-1:0]];
    end else begin
      read_data_byte = 8'b0;
    end
  endfunction

  task automatic write_data_byte(input logic [31:0] byte_addr, input logic [7:0] byte_value);
    if (addr_in_data_mem_range(byte_addr)) begin
      byte_memory[byte_addr[DATA_MEM_ADDR_WIDTH-1:0]] <= byte_value;
    end
  endtask

  always_comb begin
    if (data_mem_req && !data_mem_write_en) begin
      data_mem_read_data = {
        read_data_byte(word_aligned_addr + 32'd3),
        read_data_byte(word_aligned_addr + 32'd2),
        read_data_byte(word_aligned_addr + 32'd1),
        read_data_byte(word_aligned_addr + 32'd0)
      };
    end else begin
      data_mem_read_data = 32'b0;
    end
  end

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      // Memory contents are intentionally not reset.
      // If deterministic simulation data is needed, initialize it from the testbench.
    end else if (data_mem_req && data_mem_write_en) begin
      unique case (data_mem_access_size)
        MSIZE_H: begin
          // Little-endian SH:
          // lower address gets lower byte.
          // Assumes data_mem_addr[0] == 1'b0.
          write_data_byte(data_mem_addr + 32'd0, data_mem_write_data[7:0]);
          write_data_byte(data_mem_addr + 32'd1, data_mem_write_data[15:8]);
        end

        MSIZE_W: begin
          // Little-endian SW:
          // lowest address gets data[7:0], highest address gets data[31:24].
          // Assumes data_mem_addr[1:0] == 2'b00.
          write_data_byte(data_mem_addr + 32'd0, data_mem_write_data[7:0]);
          write_data_byte(data_mem_addr + 32'd1, data_mem_write_data[15:8]);
          write_data_byte(data_mem_addr + 32'd2, data_mem_write_data[23:16]);
          write_data_byte(data_mem_addr + 32'd3, data_mem_write_data[31:24]);
        end

        default: begin
        end
      endcase
    end
  end
endmodule