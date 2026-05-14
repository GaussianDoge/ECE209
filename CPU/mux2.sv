module mux2 #(
    parameter mux_width= 32
)(   
    input logic [mux_width-1:0] a,b,
    input logic sel,
    output logic [mux_width-1:0] y
);
    
    assign y = sel ? b : a;
endmodule