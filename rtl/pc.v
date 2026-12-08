`timescale 1ns / 1ps

module pc (
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] pc_next,
    output reg  [31:0] pc
);
    // 按照文档要求：高有效同步复位
    always @(posedge clk) begin
        if (rst) begin
            pc <= 32'h00000000; 
        end else begin
            pc <= pc_next;      
        end
    end
endmodule
