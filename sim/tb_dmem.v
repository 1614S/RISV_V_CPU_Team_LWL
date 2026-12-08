`default_nettype none

// 1 KiB 数据存储器：共 256 个字，每个字 32 位。
// 地址按字节编址；仅支持按 4 字节对齐的 lw/sw 访问。
module dmem (
    input  wire        clk,
    input  wire        re,
    input  wire        we,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    output wire [31:0] rdata
);
    // 保持数组名称和规模不变；整机测试通过 u_dmem.mem[i] 观察数据。
    reg [31:0] mem [0:255];

    wire in_range = (addr[31:10] == 22'b0);
    wire aligned  = (addr[1:0] == 2'b00);

    // 异步读取：未使能或地址无效时返回 0。
    assign rdata = (re && in_range && aligned)
                 ? mem[addr[9:2]]
                 : 32'b0;

    integer i;
    initial begin
        for (i = 0; i < 256; i = i + 1)
            mem[i] = 32'b0;
    end

    // 同步写入：仅在时钟上升沿写入；无效地址不会改变存储内容。
    always @(posedge clk) begin
        if (we && in_range && aligned)
            mem[addr[9:2]] <= wdata;
    end
endmodule

`default_nettype wire
