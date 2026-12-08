module imem (
    input  wire [31:0] addr,     // 来自 pc 的地址
    output wire [31:0] instr     // 吐出来的指令
);
    // 定义一个 256 深度的存储器
    reg [31:0] mem [0:255]; 

    // 初始化加载机器码文件
    initial begin
        // 假设你的 test.mem 放在了工程根目录下的 program 文件夹里
        $readmemh("D:/vivado project/project_1/program/test.mem", mem); 
    end

    // 组合逻辑读指令，addr[9:2] 相当于除以4
    assign instr = mem[addr[9:2]]; 
endmodule