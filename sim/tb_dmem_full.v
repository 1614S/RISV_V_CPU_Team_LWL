`timescale 1ns/1ps
`default_nettype none

// 独立的模块仿真顶层。先写完整片，再读完整片，避免漏掉地址互相覆盖的问题。
module tb_dmem_full;
    reg clk, re, we;
    reg [31:0] addr, wdata;
    wire [31:0] rdata;
    integer i, pass_id, checks, errors, reads, writes;
    reg [255:0] seen_read, seen_write;
    reg [3:0] offsets, enables;
    dmem dut (.clk(clk), .re(re), .we(we), .addr(addr), .wdata(wdata), .rdata(rdata));

    initial clk = 0;
    always #10 clk = ~clk;

    function [31:0] pattern;
        input integer phase;
        input integer idx;
        begin
            case (phase)
                0: pattern = 32'hA53C_0000 + idx; // 每个地址保存不同的值
                1: pattern = 32'hFFFF_FFFF;
                2: pattern = 32'h0000_0000;
                3: pattern = 32'hAAAA_AAAA;
                default: pattern = 32'h5555_5555;
            endcase
        end
    endfunction

    task compare_data;
        input [31:0] actual, expected;
        input [8*24-1:0] label_text;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                if (errors <= 5)
                    $display("MISMATCH %0s phase=%0d addr=%h re=%b we=%b exp=%h got=%h",
                             label_text, pass_id, addr, re, we, expected, actual);
            end
        end
    endtask

    // 在下降沿之后再驱动，确保误用下降沿写入的变异体也能稳定复现。
    task access_word;
        input [31:0] a;
        input rd, wr;
        input [31:0] data_in, before_value, after_value;
        begin
            @(negedge clk);
            #1;
            addr = a;
            re = rd;
            we = wr;
            wdata = data_in;
            offsets[a % 4] = 1;
            enables[{rd,wr}] = 1;
            if (a < 1024 && a % 4 == 0) begin
                if (rd) seen_read[a/4] = 1;
                if (wr) seen_write[a/4] = 1;
            end
            #1;
            compare_data(rdata, before_value, "before_edge");
            @(posedge clk);
            #1;
            compare_data(rdata, after_value, "after_edge");
        end
    endtask

    initial begin
        re=0; we=0; addr=0; wdata=0;
        errors=0; checks=0; reads=0; writes=0;
        seen_read=0; seen_write=0; offsets=0; enables=0;
        pass_id=-1;
        for (i=0; i<256; i=i+1)
            access_word(4*i, 1, 0, 0, 0, 0);

        for (pass_id=0; pass_id<5; pass_id=pass_id+1) begin
            for (i=0; i<256; i=i+1) begin
                access_word(4*i, 0, 1, pattern(pass_id,i), 0, 0);
                compare_data(dut.mem[i], pattern(pass_id,i), "physical_index");
            end
            for (i=255; i>=0; i=i-1)
                access_word(4*i, 1, 0, 0, pattern(pass_id,i), pattern(pass_id,i));
        end

        // 0x100 中已有 55555555，禁写时不能改，读写同时有效时先旧后新。
        access_word(256, 0, 0, 32'hDEAD_BEEF, 0, 0);
        access_word(256, 1, 1, 42, 32'h5555_5555, 42);
        for (i=1; i<=3; i=i+1) begin
            access_word(256+i, 1, 1, 32'hDEAD_BEEF, 0, 0);
            access_word(256, 1, 0, 0, 42, 42);
        end
        // 越界写不能回绕至首字、末字；最后再比对全片以排查误写。
        access_word(32'h400, 1, 1, 1, 0, 0);
        access_word(32'hFFFF_FFFC, 1, 1, 2, 0, 0);
        for (i=0; i<256; i=i+1) begin
            compare_data(dut.mem[i], (i==64) ? 32'd42 : 32'h5555_5555, "final_memory");
            reads=reads+seen_read[i];
            writes=writes+seen_write[i];
        end
        $display("COVERAGE read_words=%0d/256 write_words=%0d/256 offsets=%b enables=%b",
                 reads, writes, offsets, enables);
        $display("FULL checks=%0d errors=%0d", checks, errors);
        if (errors==0 && reads==256 && writes==256 && offsets==4'hF && enables==4'hF) begin
            $display("RESULT: PASS");
            $finish;
        end else begin
            $display("RESULT: FAIL");
            $fatal(1, "tb_dmem_full failed");
        end
    end
endmodule
`default_nettype wire
