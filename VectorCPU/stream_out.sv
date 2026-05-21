module stream_out (
    input  logic        clk,
    input  logic        rst,

    input  logic        debug_mode,
    input  logic        input_valid,
    input  logic [31:0] data_in,

    output logic [7:0]  stream_out_data,
    output logic        valid_out,
    output logic        busy
);
  //   cycle 0: data_i[7:0]
  //   cycle 1: data_i[15:8]
  //   cycle 2: data_i[23:16]
  //   cycle 3: data_i[31:24]

  logic [1:0]  byte_count;

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      stream_out_data <= 8'b0;
      byte_count <= 2'b00;
      busy <= 1'b0;
      valid_out <= 1'b0;
    end else if (input_valid && debug_mode || busy) begin
      unique case (byte_count)
        2'b00: begin
          stream_out_data <= data_in[7:0];
          byte_count <= 2'b01;
          busy <= 1'b1;
          valid_out <= 1'b1;
        end
        2'b01: begin
          stream_out_data <= data_in[15:8];
          byte_count <= 2'b10;
          busy <= 1'b1;
          valid_out <= 1'b1;
        end
        2'b10: begin
          stream_out_data <= data_in[23:16];
          byte_count <= 2'b11;
          busy <= 1'b1;
          valid_out <= 1'b1;
        end
        2'b11: begin
          stream_out_data <= data_in[31:24];
          byte_count <= 2'b00;
          busy <= 1'b0;
          valid_out <= 1'b1;
        end
      endcase
    end else begin
      stream_out_data <= 8'b0;
      byte_count <= 2'b00;
      busy <= 1'b0;
      valid_out <= 1'b0;
    end
  end
endmodule
