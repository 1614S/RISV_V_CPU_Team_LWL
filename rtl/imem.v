`timescale 1ns / 1ps

// 注意这里的 parameter，我们把它改成你的真实路径
module imem #(
    parameter INIT_FILE = "program/test_program.hex" 
)(
    input  wire [31:0] addr,
    output wire [31:0] instr
);
    reg [31:0] mem [0:255];
    integer i;

    initial begin
        // 1. 先清零，消灭所有红叉
        for (i = 0; i < 256; i = i + 1) 
            mem[i] = 32'b0; 
            
        // 2. 再读取你的机器码
        $readmemh(INIT_FILE, mem);
    end

    // 3. 地址保护：最大地址是 0x3FF (1023)，超过就输出 0
    assign instr = (addr < 32'h0000_0400) ? mem[addr[9:2]] : 32'b0;
    
endmodule
