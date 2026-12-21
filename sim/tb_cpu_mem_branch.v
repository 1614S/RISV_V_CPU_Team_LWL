`timescale 1ns/1ps
`default_nettype none
// =============================================================================
// tb_cpu_mem_branch.v  ——  #6 的第二轮联调定向 TB
//   覆盖：sw / lw / beq(跳与不跳) / bne(跳与不跳) / jal(正、负偏移) / 停机
//   依赖：tb_cpu_mem_branch.hex（本 TB 配套程序）
//   约定：遵循《RISC-V 单周期 CPU 架构与模块接口定义 v1.0》
//         - rst 高有效、同步复位；时钟周期 20 ns
//         - 固定实例名：u_pc/u_imem/u_control/u_regfile/u_immgen/
//                       u_opmux/u_alu/u_dmem/u_wbmux/u_next_pc
//         - 观察点：dut.u_regfile.regs[]、dut.u_dmem.mem[]、dut.u_pc.pc
//   程序最终期望（共 17 条动态指令）：
//     x1=0x3c, x5=0x100, x6=0x2a, x7=0x2a, x8=1, x9=2,
//     x10=0, x11=5, x12=0, x13=7, x14=0, x15=0
//     DMEM[0x100]=0x2a, 最终 PC=0x4c, illegal=0
//   程序最后一行固定为 0000006f（jal x0, 0），符合接口 v1.0 第 2.5 节。
// =============================================================================
module tb_cpu_mem_branch;

    reg         clk;
    reg         rst;
    wire [31:0] pc;
    wire [31:0] instr;
    wire        illegal;
    wire [31:0] mmio_out;

    cpu dut (
        .clk      (clk),
        .rst      (rst),
        .pc       (pc),
        .instr    (instr),
        .illegal  (illegal),
        .mmio_out (mmio_out)
    );

    // 本 TB 使用专用定向程序（相对仿真运行目录）
    defparam dut.u_imem.INIT_FILE = "program/tb_cpu_mem_branch.hex";

    // -------------------------------------------------------------------------
    // 时钟：20 ns（50 MHz），仅用于行为仿真
    // -------------------------------------------------------------------------
    initial clk = 1'b0;
    always #10 clk = ~clk;

    integer errors;
    integer cycle;
    integer k;

    reg [31:0] exp_pc   [0:16];
    reg [31:0] exp_inst [0:16];

    // -------------------------------------------------------------------------
    // 检查任务：失败时打印 周期 / PC / 指令 / 信号名 / 期望 / 实际
    // -------------------------------------------------------------------------
    task check32;
        input [8*20-1:0] name;
        input [31:0]     exp;
        input [31:0]     act;
        begin
            if (exp !== act) begin
                errors = errors + 1;
                $display("ERROR cycle=%0d pc=%08h instr=%08h signal=%0s exp=%08h act=%08h",
                         cycle, pc, instr, name, exp, act);
            end
        end
    endtask

    task check1;
        input [8*20-1:0] name;
        input            exp;
        input            act;
        begin
            if (exp !== act) begin
                errors = errors + 1;
                $display("ERROR cycle=%0d pc=%08h instr=%08h signal=%0s exp=%0b act=%0b",
                         cycle, pc, instr, name, exp, act);
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // 周期计数器（上升沿计数）
    // -------------------------------------------------------------------------
    initial begin
        cycle = 0;
        forever @(posedge clk) cycle = cycle + 1;
    end

    // -------------------------------------------------------------------------
    // 主测试流程
    // -------------------------------------------------------------------------
    initial begin
        errors = 0;
        rst    = 1'b1;

        // 实际执行的 PC 序列（negedge 采样顺序）：
        // 0x1c/0x2c 被跳过；0x44 被跳过；0x48 负跳 -> 0x3c 落地 -> 0x4c 停机
        exp_pc[0]  = 32'h0000_0000;
        exp_pc[1]  = 32'h0000_0004;
        exp_pc[2]  = 32'h0000_0008;
        exp_pc[3]  = 32'h0000_000c;
        exp_pc[4]  = 32'h0000_0010;
        exp_pc[5]  = 32'h0000_0014;
        exp_pc[6]  = 32'h0000_0018;
        exp_pc[7]  = 32'h0000_0020;
        exp_pc[8]  = 32'h0000_0024;
        exp_pc[9]  = 32'h0000_0028;
        exp_pc[10] = 32'h0000_0030;
        exp_pc[11] = 32'h0000_0034;
        exp_pc[12] = 32'h0000_0038;
        exp_pc[13] = 32'h0000_0040;
        exp_pc[14] = 32'h0000_0048;
        exp_pc[15] = 32'h0000_003c;
        exp_pc[16] = 32'h0000_004c;

        // 与 exp_pc 一一对应的取指结果
        exp_inst[0]  = 32'h10000293; // addi x5, x0, 0x100
        exp_inst[1]  = 32'h02a00313; // addi x6, x0, 0x2a
        exp_inst[2]  = 32'h0062a023; // sw   x6, 0(x5)
        exp_inst[3]  = 32'h0002a383; // lw   x7, 0(x5)
        exp_inst[4]  = 32'h00100413; // addi x8, x0, 1
        exp_inst[5]  = 32'h00200493; // addi x9, x0, 2
        exp_inst[6]  = 32'h00840463; // beq  x8, x8, +8      (taken)
        exp_inst[7]  = 32'h00940463; // beq  x8, x9, +8      (not taken)
        exp_inst[8]  = 32'h00500593; // addi x11, x0, 5
        exp_inst[9]  = 32'h00941463; // bne  x8, x9, +8      (taken)
        exp_inst[10] = 32'h00841463; // bne  x8, x8, +8      (not taken)
        exp_inst[11] = 32'h00700693; // addi x13, x0, 7
        exp_inst[12] = 32'h008000ef; // jal  x1, +8          (x1 = 0x3c)
        exp_inst[13] = 32'h0080006f; // jal  x0, +8          (skip 0x44)
        exp_inst[14] = 32'hff5ff06f; // jal  x0, -12         (negative, -> 0x3c)
        exp_inst[15] = 32'h0100006f; // jal  x0, +16         (landing pad, -> 0x4c)
        exp_inst[16] = 32'h0000006f; // jal  x0, 0           (halt, last word)

        // 复位：保持 2 个上升沿，在下降沿撤销
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        // 逐拍检查（negedge 采样：组合逻辑已稳定，寄存器已完成上一拍写入）
        for (k = 0; k < 17; k = k + 1) begin

            check32("pc",      exp_pc[k],   pc);
            check32("instr",   exp_inst[k], instr);
            check1 ("illegal", 1'b0,        illegal);
            check32("pc_next", (k == 16) ? 32'h0000_004C : exp_pc[k+1],
                               dut.u_next_pc.pc_next);
            check32("pc_plus4", pc + 32'd4, dut.u_next_pc.pc_plus4);

            // 按当前 PC 检查控制信号与中间结果
            case (exp_pc[k])

                // ---------------- sw x6, 0(x5) ----------------
                32'h0000_0008: begin
                    check1 ("mem_write", 1'b1, dut.u_control.mem_write);
                    check1 ("mem_read",  1'b0, dut.u_control.mem_read);
                    check1 ("reg_write", 1'b0, dut.u_control.reg_write);
                    check1 ("branch",    1'b0, dut.u_control.branch);
                    check1 ("jump",      1'b0, dut.u_control.jump);
                    check32("dm_addr",   32'h0000_0100, dut.u_dmem.addr);
                    check32("dm_wdata",  32'h0000_002a, dut.u_dmem.wdata);
                end

                // ---------------- lw x7, 0(x5) ----------------
                32'h0000_000c: begin
                    check1 ("mem_read",  1'b1, dut.u_control.mem_read);
                    check1 ("mem_write", 1'b0, dut.u_control.mem_write);
                    check1 ("reg_write", 1'b1, dut.u_control.reg_write);
                    check32("wb_sel",    32'h0000_0001, {30'b0, dut.u_control.wb_sel});
                    check32("dm_addr",   32'h0000_0100, dut.u_dmem.addr);
                    check32("dm_rdata",  32'h0000_002a, dut.u_dmem.rdata);
                    check32("wb_data",   32'h0000_002a, dut.u_wbmux.wb_data);
                    // sw 已在上一个上升沿完成写入
                    check32("dmem[0x100]", 32'h0000_002a, dut.u_dmem.mem[64]);
                end

                // ---------------- lw 写回后的 x7 ----------------
                32'h0000_0010: begin
                    check32("x7", 32'h0000_002a, dut.u_regfile.regs[7]);
                end

                // ---------------- beq 相等（跳） ----------------
                32'h0000_0018: begin
                    check1 ("branch",    1'b1, dut.u_control.branch);
                    check1 ("branch_ne", 1'b0, dut.u_control.branch_ne);
                    check1 ("zero",      1'b1, dut.u_alu.zero);
                    check1 ("reg_write", 1'b0, dut.u_control.reg_write);
                end

                // ---------------- beq 不等（不跳），0x1c 被跳过 ----------------
                32'h0000_0020: begin
                    check1 ("branch",    1'b1, dut.u_control.branch);
                    check1 ("branch_ne", 1'b0, dut.u_control.branch_ne);
                    check1 ("zero",      1'b0, dut.u_alu.zero);
                    check1 ("reg_write", 1'b0, dut.u_control.reg_write);
                    check32("x10",       32'h0000_0000, dut.u_regfile.regs[10]);
                end

                // ---------------- bne 不等（跳），0x2c 被跳过 ----------------
                32'h0000_0028: begin
                    check32("x11", 32'h0000_0005, dut.u_regfile.regs[11]);
                    check1 ("branch",    1'b1, dut.u_control.branch);
                    check1 ("branch_ne", 1'b1, dut.u_control.branch_ne);
                    check1 ("zero",      1'b0, dut.u_alu.zero);
                end

                // ---------------- bne 相等（不跳） ----------------
                32'h0000_0030: begin
                    check1 ("branch",    1'b1, dut.u_control.branch);
                    check1 ("branch_ne", 1'b1, dut.u_control.branch_ne);
                    check1 ("zero",      1'b1, dut.u_alu.zero);
                    check32("x12",       32'h0000_0000, dut.u_regfile.regs[12]);
                end

                // ---------------- jal x1, +8（且 bne 不跳后 x13=7） ----------------
                32'h0000_0038: begin
                    check32("x13", 32'h0000_0007, dut.u_regfile.regs[13]);
                    check1 ("jump",    1'b1, dut.u_control.jump);
                    check1 ("branch",  1'b0, dut.u_control.branch);
                    check32("wb_sel",  32'h0000_0002, {30'b0, dut.u_control.wb_sel});
                    check32("pc_plus4", 32'h0000_003c, dut.u_next_pc.pc_plus4);
                    check32("wb_data", 32'h0000_003c, dut.u_wbmux.wb_data);
                end

                // ---------------- jal x1 写回后 x1=0x3c ----------------
                32'h0000_0040: begin
                    check32("x1", 32'h0000_003c, dut.u_regfile.regs[1]);
                    check1 ("jump", 1'b1, dut.u_control.jump);
                    check1 ("branch", 1'b0, dut.u_control.branch);
                end

                // ---------------- 负跳转落地垫：jal x0, +16 → 0x4c ----------------
                32'h0000_003c: begin
                    check32("x14", 32'h0000_0000, dut.u_regfile.regs[14]);
                    check1 ("jump", 1'b1, dut.u_control.jump);
                    check1 ("branch", 1'b0, dut.u_control.branch);
                    check32("wb_sel", 32'h0000_0002, {30'b0, dut.u_control.wb_sel});
                end

                // ---------------- jal x0, -12：负偏移跳回 0x3c ----------------
                32'h0000_0048: begin
                    check32("x14", 32'h0000_0000, dut.u_regfile.regs[14]);
                    check32("x15", 32'h0000_0000, dut.u_regfile.regs[15]);
                    check1 ("jump", 1'b1, dut.u_control.jump);
                    check1 ("branch", 1'b0, dut.u_control.branch);
                    check32("wb_sel", 32'h0000_0002, {30'b0, dut.u_control.wb_sel});
                end

                // ---------------- 最后停在 jal x0, 0（程序最后一行） ----------------
                32'h0000_004c: begin
                    check32("x14", 32'h0000_0000, dut.u_regfile.regs[14]);
                    check32("x15", 32'h0000_0000, dut.u_regfile.regs[15]);
                    check1 ("jump", 1'b1, dut.u_control.jump);
                    check1 ("branch", 1'b0, dut.u_control.branch);
                    check32("wb_sel", 32'h0000_0002, {30'b0, dut.u_control.wb_sel});
                end

                default: ;
            endcase

            if (k < 16)
                @(negedge clk);
        end

        // 停机检测：instr == 0000006f，再等一个上升沿确认 PC 不变
        check32("instr(halt)", 32'h0000_006F, instr);
        @(posedge clk);
        #1;
        check32("pc(halt)", 32'h0000_004C, pc);

        // ---------------------------------------------------------------------
        // 最终状态检查（全部寄存器 + DMEM 关键字）
        // ---------------------------------------------------------------------
        check32("x0",  32'h0000_0000, dut.u_regfile.regs[0]);
        check32("x1",  32'h0000_003c, dut.u_regfile.regs[1]);
        check32("x2",  32'h0000_0000, dut.u_regfile.regs[2]);
        check32("x3",  32'h0000_0000, dut.u_regfile.regs[3]);
        check32("x4",  32'h0000_0000, dut.u_regfile.regs[4]);
        check32("x5",  32'h0000_0100, dut.u_regfile.regs[5]);
        check32("x6",  32'h0000_002a, dut.u_regfile.regs[6]);
        check32("x7",  32'h0000_002a, dut.u_regfile.regs[7]);
        check32("x8",  32'h0000_0001, dut.u_regfile.regs[8]);
        check32("x9",  32'h0000_0002, dut.u_regfile.regs[9]);
        check32("x10", 32'h0000_0000, dut.u_regfile.regs[10]);
        check32("x11", 32'h0000_0005, dut.u_regfile.regs[11]);
        check32("x12", 32'h0000_0000, dut.u_regfile.regs[12]);
        check32("x13", 32'h0000_0007, dut.u_regfile.regs[13]);
        check32("x14", 32'h0000_0000, dut.u_regfile.regs[14]);
        check32("x15", 32'h0000_0000, dut.u_regfile.regs[15]);
        check32("dmem[0x100]", 32'h0000_002a, dut.u_dmem.mem[64]);

        if (errors == 0) begin
            $display("SUMMARY prog=tb_cpu_mem_branch steps=17 errors=0 result=PASS");
            $display("RESULT: PASS");
            $display("PASS");
            $finish;
        end else begin
            $display("SUMMARY prog=tb_cpu_mem_branch steps=17 errors=%0d result=FAIL", errors);
            $display("RESULT: FAIL");
            $fatal(1, "tb_cpu_mem_branch: FAIL, errors=%0d", errors);
        end
    end

    // -------------------------------------------------------------------------
    // 超时保护：200 拍
    // -------------------------------------------------------------------------
    initial begin
        #4000;
        $display("ERROR: TIMEOUT cycle=%0d pc=%08h instr=%08h", cycle, pc, instr);
        $display("SUMMARY prog=tb_cpu_mem_branch result=FAIL");
        $display("RESULT: FAIL");
        $fatal(1, "tb_cpu_mem_branch: FAIL (timeout)");
    end

endmodule

`default_nettype wire
