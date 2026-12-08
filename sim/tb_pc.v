`timescale 1ns / 1ps

module tb_pc();
    reg clk;
    reg rst;
    wire [31:0] pc_out;
    wire [31:0] instr_out;
    
    // 修复了第 11 行的语法错误，先声明再赋值
    wire [31:0] next_pc;           
    assign next_pc = pc_out + 4; 

    // 左边是 pc.v 里的引脚名，右边是你自己连的线名
    pc u_pc (
        .clk(clk),
        .rst(rst),
        .pc_next(next_pc),
        .pc(pc_out)
    );

    imem u_imem (
        .addr(pc_out),
        .instr(instr_out)
    );

    initial begin
        clk = 0;
        forever #10 clk = ~clk;
    end

    initial begin
        rst = 1;
        #25;
        rst = 0;
        #100;
        $finish;
    end
endmodule