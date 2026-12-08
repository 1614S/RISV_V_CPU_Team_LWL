`timescale 1ns/1ps
`default_nettype none

module tb_dmem;
    reg         clk;
    reg         re;
    reg         we;
    reg  [31:0] addr;
    reg  [31:0] wdata;
    wire [31:0] rdata;
    integer errors;
    integer checks;

    dmem dut (
        .clk   (clk),
        .re    (re),
        .we    (we),
        .addr  (addr),
        .wdata (wdata),
        .rdata (rdata)
    );

    initial clk = 1'b0;
    always #10 clk = ~clk;  // 测试平台时钟周期为 20 ns，不属于被测 RTL。

    task check_rdata;
        input [31:0] expected;
        input [8*64-1:0] description;
        begin
            #1;  // 等待组合逻辑的输出稳定后再检查。
            checks = checks + 1;
            if (rdata !== expected) begin
                errors = errors + 1;
                $display("FAIL %0s: rdata=%h expected=%h", description, rdata, expected);
            end else begin
                $display("PASS %0s", description);
            end
        end
    endtask

    task check_mem;
        input [7:0] index;
        input [31:0] expected;
        input [8*64-1:0] description;
        begin
            #1;  // 等待非阻塞赋值完成后再观察结果。
            checks = checks + 1;
            if (dut.mem[index] !== expected) begin
                errors = errors + 1;
                $display("FAIL %0s: mem[%0d]=%h expected=%h",
                         description, index, dut.mem[index], expected);
            end else begin
                $display("PASS %0s", description);
            end
        end
    endtask

    task write_word;
        input [31:0] address;
        input [31:0] data;
        begin
            @(negedge clk);  // 在下一个上升沿到来前设置测试输入。
            addr  = address;
            wdata = data;
            re    = 1'b0;
            we    = 1'b1;
            @(posedge clk);
            #1;
            we = 1'b0;
        end
    endtask

    task expect_read;
        input [31:0] address;
        input [31:0] expected;
        input [8*64-1:0] description;
        begin
            @(negedge clk);
            addr = address;
            re   = 1'b1;
            we   = 1'b0;
            check_rdata(expected, description);
        end
    endtask

    initial begin
        re = 1'b0;
        we = 1'b0;
        addr = 32'b0;
        wdata = 32'b0;
        errors = 0;
        checks = 0;

        // 检查初始数据为 0，且读取不需要等待时钟边沿。
        expect_read(32'h0000_0100, 32'h0000_0000, "initial value is zero");

        // 0x100 是字节地址，对应的存储字下标为 0x100/4 = 64。
        write_word(32'h0000_0100, 32'h0000_002A);
        check_mem(8'd64, 32'h0000_002A, "sw writes word 64");
        expect_read(32'h0000_0100, 32'h0000_002A, "lw reads written word");

        @(negedge clk);
        re = 1'b0;
        check_rdata(32'b0, "re=0 returns zero");

        // we=0 时，即使 wdata 改变也不能写入存储器。
        @(negedge clk);
        addr = 32'h0000_0100;
        wdata = 32'hFFFF_FFFF;
        we = 1'b0;
        @(posedge clk);
        check_mem(8'd64, 32'h0000_002A, "we=0 preserves old word");

        // 相邻的两个字地址应对应两个不同的存储位置。
        write_word(32'h0000_0104, 32'h1234_5678);
        expect_read(32'h0000_0104, 32'h1234_5678, "adjacent word read");
        expect_read(32'h0000_0100, 32'h0000_002A, "adjacent write did not overwrite prior word");

        // 不经过时钟边沿，连续改变两次读取地址。
        @(negedge clk);
        re = 1'b1;
        we = 1'b0;
        addr = 32'h0000_0100;
        check_rdata(32'h0000_002A, "asynchronous read at 0x100");
        addr = 32'h0000_0104;
        check_rdata(32'h1234_5678, "asynchronous read at 0x104");

        // 让 we 在连续两个时钟上升沿期间保持高电平。
        @(negedge clk);
        re = 1'b0;
        we = 1'b1;
        addr = 32'h0000_0108;
        wdata = 32'h1111_1111;
        @(posedge clk);
        check_mem(8'd66, 32'h1111_1111, "first continuous write");
        @(negedge clk);
        addr = 32'h0000_010C;
        wdata = 32'h2222_2222;
        @(posedge clk);
        check_mem(8'd67, 32'h2222_2222, "second continuous write");
        we = 1'b0;

        // 1 KiB 范围内最后一个对齐地址为 0x3FC。
        write_word(32'h0000_03FC, 32'hCAFE_BABE);
        expect_read(32'h0000_03FC, 32'hCAFE_BABE, "last valid word");

        // 未对齐写入应被忽略，未对齐读取应返回 0。
        write_word(32'h0000_0101, 32'hDEAD_BEEF);
        check_mem(8'd64, 32'h0000_002A, "unaligned write ignored");
        expect_read(32'h0000_0101, 32'b0, "unaligned read returns zero");

        // 0x400 已越界，不能回绕到 mem[0]。
        write_word(32'h0000_0000, 32'h1357_9BDF);
        write_word(32'h0000_0400, 32'hDEAD_BEEF);
        check_mem(8'd0, 32'h1357_9BDF, "out-of-range write ignored");
        expect_read(32'h0000_0400, 32'b0, "out-of-range read returns zero");

        // re 和 we 同时为高时，在时钟上升沿前应读到旧值。
        // 时钟上升沿写入后，读取输出应显示新值。
        @(negedge clk);
        addr  = 32'h0000_0100;
        wdata = 32'h0000_0063;
        re    = 1'b1;
        we    = 1'b1;
        check_rdata(32'h0000_002A, "same-address read before write edge");
        @(posedge clk);
        check_rdata(32'h0000_0063, "same-address read after write edge");
        we = 1'b0;

        if (errors == 0)
            $display("TB_DMEM PASS: %0d checks", checks);
        else
            $display("TB_DMEM FAIL: %0d of %0d checks failed", errors, checks);
        $finish;
    end
endmodule

`default_nettype wire
