`timescale 1ns / 1ps
module DataMemory #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 8,
    parameter DEPTH      = 256
)(
    input  wire                   clk,
    input  wire                   mem_write,
    input  wire                   mem_read,
    input  wire [ADDR_WIDTH-1:0]  address,
    input  wire [DATA_WIDTH-1:0]  write_data,
    output wire [DATA_WIDTH-1:0]  read_data
);

    reg [DATA_WIDTH-1:0] memory [0:DEPTH-1];

    integer i;
initial begin
        for (i = 0; i < DEPTH; i = i + 1) begin
            memory[i] = i[DATA_WIDTH-1:0]; // Initializes location with its own address
        end
    end
    always @(posedge clk) begin
        if (mem_write) begin
            memory[address] <= write_data;
        end
    end

    // Continuous read to avoid Z/X propagation in cache filling
    assign read_data = memory[address];

endmodule