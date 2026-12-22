`timescale 1ns/1ps
`default_nettype none
// 固定种子 xorshift32 便于复现。用字节数组建模，独立于 DUT 的字数组和地址位切片。
module tb_dmem_random;
    reg clk, re, we;
    reg [31:0] addr, wdata;
    wire [31:0] rdata;
    reg [7:0] golden [0:1023];
    reg [31:0] seed, state, choice, last_ok, expected;
    integer n, j, errors, checks, valid_count, bad_align, outside;
    integer only_read, only_write, both, idle;
    reg valid;
    dmem dut (.clk(clk),.re(re),.we(we),.addr(addr),.wdata(wdata),.rdata(rdata));
    initial clk=0;
    always #10 clk=~clk;

    function [31:0] advance;
        input [31:0] s;
        reg [31:0] x;
        begin
            x = s ^ (s << 13);
            x = x ^ (x >> 17);
            advance = x ^ (x << 5);
        end
    endfunction

    function [31:0] read_model;
        input integer a;
        begin
            read_model = {golden[a+3],golden[a+2],golden[a+1],golden[a]};
        end
    endfunction

    task compare_data;
        input [31:0] got, want;
        input integer stage;
        begin
            checks=checks+1;
            if (got !== want) begin
                errors=errors+1;
                if (errors<=5)
                    $display("MISMATCH seed=%0d op=%0d stage=%0d addr=%h re=%b we=%b data=%h exp=%h got=%h",
                             seed,n,stage,addr,re,we,wdata,want,got);
            end
        end
    endtask

    initial begin
        if (!$value$plusargs("SEED=%d",seed)) seed=20261215;
        if (seed==0) $fatal(1,"SEED must not be zero");
        state=seed;
        addr=0; wdata=0; last_ok=0; re=0; we=0;
        errors=0; checks=0; valid_count=0; bad_align=0; outside=0;
        only_read=0; only_write=0; both=0; idle=0;
        for (j=0; j<1024; j=j+1) golden[j]=0;
        for (n=1; n<=10000; n=n+1) begin
            @(negedge clk);
            #1;
            state=advance(state);
            choice=state;
            // 读、写为主，并覆盖同址同时读写和空闲。
            case (choice[2:0])
                0: begin re=0; we=0; idle=idle+1; end
                1: begin re=1; we=1; both=both+1; end
                2,3,4: begin re=1; we=0; only_read=only_read+1; end
                default: begin re=0; we=1; only_write=only_write+1; end
            endcase
            state=advance(state);
            case (choice[5:3])
                0: addr=last_ok;
                1: addr=(state%256)*4 + 1 + (choice[15:8]%3);
                2: addr=state | 32'h0000_0400;
                3: addr=choice[6] ? 32'h3fc : 0;
                default: addr=(state%256)*4;
            endcase
            state=advance(state);
            wdata=state;
            valid=(addr<1024 && addr%4==0);
            if (addr>=1024) outside=outside+1;
            else if (addr%4!=0) bad_align=bad_align+1;
            else begin
                valid_count=valid_count+1;
                last_ok=addr;
            end
            // 阶段 0、1 分别检查上升沿前、后的输出。
            #1;
            expected=0;
            if (valid && re) expected=read_model(addr);
            compare_data(rdata,expected,0);
            @(posedge clk);
            if (valid && we) begin
                {golden[addr+3],golden[addr+2],golden[addr+1],golden[addr]}=wdata;
                if (re) expected=wdata;
            end
            #1;
            compare_data(rdata,expected,1);
            // 阶段 2 核对全片，能捕捉非法写回绕或写坏其他单元。
            for (j=0; j<256; j=j+1) begin
                if (dut.mem[j] !== read_model(4*j)) begin
                    if (errors<5) $display("MISMATCH word=%0d",j);
                    compare_data(dut.mem[j],read_model(4*j),2);
                end else checks=checks+1;
            end
        end
        $display("RANDOM seed=%0d operations=10000 checks=%0d errors=%0d",seed,checks,errors);
        $display("COUNT valid=%0d unaligned=%0d out_of_range=%0d", valid_count,bad_align,outside);
        $display("COUNT read_only=%0d write_only=%0d simultaneous=%0d idle=%0d",only_read,only_write,both,idle);
        if (errors==0 && checks==2580000 && valid_count && bad_align && outside &&
            only_read && only_write && both && idle) begin
            $display("RESULT: PASS");
            $finish;
        end else begin
            $display("RESULT: FAIL");
            $fatal(1,"tb_dmem_random failed");
        end
    end
endmodule
`default_nettype wire
