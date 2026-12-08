`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/12/03 10:47:26
// Design Name: 
// Module Name: tb_alu
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module tb_alu;

    reg [31:0] a,b;
    reg [2:0] alu_op;
    wire [31:0] result;
    wire        zero;
    
alu uut(
    .a(a),
    .b(b),
    .alu_op(alu_op),
    .result(result),
    .zero(zero)
);

initial begin
    //加,同时验证0xFFFFFFFF+1回绕
    a = 32'd1;
    b = 32'd1;
    alu_op = 3'b000;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect 2) zero=%b",
    $time, a, b, result, zero );
    a = 32'hFFFFFFFF;
    b = 32'd1;
    alu_op = 3'b000;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect 0) zero=%b",
    $time, a, b, result, zero );
    
    //减，同时验证负数减法
    a = 32'd1;
    b = 32'd1;
    alu_op = 3'b001;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect 0) zero=%b",
    $time, a, b, result, zero );
    a = 32'hFFFFFFFF;
    b = 32'hFFFFFFFF;
    alu_op = 3'b001;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect 0) zero=%b",
    $time, a, b, result, zero );
    
    //与，全一全零
    a = 32'd3;
    b = 32'd5;
    alu_op = 3'b010;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect 1) zero=%b",
    $time, a, b, result, zero );
    a = 32'b0;
    b = 32'b0;
    alu_op = 3'b010;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect 0) zero=%b",
    $time, a, b, result, zero );
    a = 32'hFFFFFFFF;
    b = 32'hFFFFFFFF;
    alu_op = 3'b010;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect FFFFFFFF) zero=%b",
    $time, a, b, result, zero );
    a = 32'hFFFFFFFF;
    b = 32'b0;
    alu_op = 3'b010;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect 0) zero=%b",
    $time, a, b, result, zero );
    
    //或
    a = 32'd3;
    b = 32'd5;
    alu_op = 3'b011;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect 7) zero=%b",
    $time, a, b, result, zero );
    a = 32'b0;
    b = 32'b0;
    alu_op = 3'b011;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect 0) zero=%b",
    $time, a, b, result, zero );
    a = 32'hFFFFFFFF;
    b = 32'hFFFFFFFF;
    alu_op = 3'b011;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect FFFFFFFF) zero=%b",
    $time, a, b, result, zero );
    a = 32'hFFFFFFFF;
    b = 32'b0;
    alu_op = 3'b011;
    #10;
    $display("t=%0t a=%0d b=%0d result=%0d(expect FFFFFFFF) zero=%b",
    $time, a, b, result, zero );
    $stop;
    end
endmodule
