`timescale 1ns / 1ps
// sim/tb_alu.v  —— ALU 自测（自动 PASS/FAIL）

module tb_alu;
    reg  [31:0] a, b;
    reg  [2:0]  alu_op;
    wire [31:0] result;
    wire        zero;

    // 编码，和 rtl/alu.v 对齐
    localparam ALU_ADD = 3'b000,
               ALU_SUB = 3'b001,
               ALU_AND = 3'b010,
               ALU_OR  = 3'b011;

    alu u_alu (.a(a), .b(b), .alu_op(alu_op), .result(result), .zero(zero));

    // ===== 自动判分要用的三个计数器 =====
    integer total = 0, pass = 0, fail = 0;

    // ===== 核心：施加激励->等一拍->比对期望->打印 PASS/FAIL =====
    task check;
        input [31:0] ta, tb;
        input [2:0]  top;
        input [31:0] exp_res;
        input        exp_zero;
        begin
            a = ta; b = tb; alu_op = top;
            #10;
            total = total + 1;
            if (result === exp_res && zero === exp_zero) begin
                pass = pass + 1;
                $display("[PASS] #%0d op=%b a=%0h b=%0h -> res=%0h zero=%b",
                         total, top, ta, tb, result, zero);
            end else begin
                fail = fail + 1;
                $display("[FAIL] #%0d op=%b a=%0h b=%0h -> res=%0h zero=%b, expect res=%0h zero=%b",
                         total, top, ta, tb, result, zero, exp_res, exp_zero);
            end
        end
    endtask

    initial begin
        // ---- 加，同时验证 0xFFFFFFFF+1 回绕 ----
        check(32'd1,        32'd1,        ALU_ADD, 32'd2,        1'b0);
        check(32'hFFFFFFFF, 32'd1,        ALU_ADD, 32'd0,        1'b1);
        // ---- 减，同时验证负数/相等 ----
        check(32'd1,        32'd1,        ALU_SUB, 32'd0,        1'b1);
        check(32'hFFFFFFFF, 32'hFFFFFFFF, ALU_SUB, 32'd0,        1'b1);
        // ---- 与，全一/全零 ----
        check(32'd3,        32'd5,        ALU_AND, 32'd1,        1'b0);
        check(32'b0,        32'b0,        ALU_AND, 32'd0,        1'b1);
        check(32'hFFFFFFFF, 32'hFFFFFFFF, ALU_AND, 32'hFFFFFFFF, 1'b0);
        check(32'hFFFFFFFF, 32'b0,        ALU_AND, 32'd0,        1'b1);
        // ---- 或 ----
        check(32'd3,        32'd5,        ALU_OR,  32'd7,        1'b0);
        check(32'b0,        32'b0,        ALU_OR,  32'd0,        1'b1);
        check(32'hFFFFFFFF, 32'hFFFFFFFF, ALU_OR,  32'hFFFFFFFF, 1'b0);
        check(32'hFFFFFFFF, 32'b0,        ALU_OR,  32'hFFFFFFFF, 1'b0);

        // ---- 汇总 ----
        $display("====================================");
        $display(" ALU TB Done: total=%0d  PASS=%0d  FAIL=%0d", total, pass, fail);
        $display("====================================");
        if (fail == 0) $display("*** ALL TESTS PASSED ***");
        else           $display("*** SOME TESTS FAILED ***");

        $finish;   // 原来是 $stop，改成 $finish 跑完自动结束
    end
endmodule