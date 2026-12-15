`timescale 1ns/1ps

module tb_control_mem;
    reg  [31:0] instr;
    wire [2:0]  alu_op;
    wire        alu_a_sel;
    wire        alu_b_sel;
    wire [1:0]  imm_sel;
    wire        reg_write;
    wire [1:0]  wb_sel;
    wire        mem_read;
    wire        mem_write;
    wire        branch;
    wire        branch_ne;
    wire        jump;
    wire        illegal;

    integer errors, total, f;

    control dut (
        .instr     (instr),
        .alu_op    (alu_op),
        .alu_a_sel (alu_a_sel),
        .alu_b_sel (alu_b_sel),
        .imm_sel   (imm_sel),
        .reg_write (reg_write),
        .wb_sel    (wb_sel),
        .mem_read  (mem_read),
        .mem_write (mem_write),
        .branch    (branch),
        .branch_ne (branch_ne),
        .jump      (jump),
        .illegal   (illegal)
    );

    wire [15:0] actual;

    assign actual = {alu_op, alu_a_sel, alu_b_sel, imm_sel,
                     reg_write, wb_sel, mem_read, mem_write,
                     branch, branch_ne, jump, illegal};

    task check_control;
        input [31:0] test_instr;
        input [15:0] expected;
        input [8*24-1:0] test_name;
        begin
            total = total + 1;
            instr = test_instr;
            #1;

            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL %0s", test_name);
                $display("  instr    = %h", test_instr);
                $display("  expected = %b", expected);
                $display("  actual   = %b", actual);
            end else begin
                $display("PASS %0s", test_name);
            end
        end
    endtask

    // Fields follow the same order as actual above.
    // alu_op, A, B, imm, reg_write, wb, read, write, branch, ne, jump, illegal
    localparam [15:0]
        EXP_LW  = 16'b000_0_1_00_1_01_1_0_0_0_0_0,
        EXP_SW  = 16'b000_0_1_01_0_00_0_1_0_0_0_0,
        EXP_BEQ = 16'b001_0_0_10_0_00_0_0_1_0_0_0,
        EXP_BNE = 16'b001_0_0_10_0_00_0_0_1_1_0_0,
        EXP_JAL = 16'b000_0_0_11_1_10_0_0_0_0_1_0;

    // Unsupported encodings must have no side effects.
    // ALU and mux selections are irrelevant when all enables are off.
    task check_illegal;
        input [31:0] test_instr;
        begin
            total = total + 1;
            instr = test_instr;
            #1;

            if ({illegal, reg_write, mem_read, mem_write,
                 branch, branch_ne, jump} !== 7'b1000000) begin

                errors = errors + 1;

                $display("FAIL unsupported instr=%h funct3=%b",
                         instr, instr[14:12]);

                $display("  illegal/reg_write/read/write/branch/ne/jump expected=1000000 actual=%b",
                         {illegal, reg_write, mem_read, mem_write,
                          branch, branch_ne, jump});
            end
        end
    endtask

    initial begin
        errors = 0;
        total = 0;

        check_control(32'h0002A383, EXP_LW,  "lw x7,0(x5)");
        check_control(32'h0062A023, EXP_SW,  "sw x6,0(x5)");
        check_control(32'h00628463, EXP_BEQ, "beq x5,x6,+8");
        check_control(32'h00629463, EXP_BNE, "bne x5,x6,+8");
        check_control(32'h008000EF, EXP_JAL, "jal x1,+8");

        // Negative offsets change upper instruction bits but not decode.
        check_control(32'hFFC2A383, EXP_LW,  "lw x7,-4(x5)");
        check_control(32'hFE62AE23, EXP_SW,  "sw x6,-4(x5)");
        check_control(32'hFE628CE3, EXP_BEQ, "beq x5,x6,-8");
        check_control(32'hFE629CE3, EXP_BNE, "bne x5,x6,-8");
        check_control(32'hFF9FF0EF, EXP_JAL, "jal x1,-8");

        // Only LW, SW, BEQ and BNE are supported in these opcode groups.
        // Update the exclusions if the CPU gains more instructions.
        for (f = 0; f < 8; f = f + 1) begin

            if (f != 2) begin
                check_illegal({12'h000, 5'd5, f[2:0],
                               5'd7, 7'b0000011});

                check_illegal({7'd0, 5'd6, 5'd5, f[2:0],
                               5'd0, 7'b0100011});
            end

            if (f > 1)
                check_illegal({7'd0, 5'd6, 5'd5, f[2:0],
                               5'd8, 7'b1100011});
        end

        // Ensure illegal clears when a supported instruction follows.
        check_control(32'h0002A383, EXP_LW, "lw after illegal");

        if (errors != 0)
            $fatal(1, "tb_control_mem FAILED: %0d of %0d tests failed",
                   errors, total);

        else begin
            $display("tb_control_mem PASSED: all %0d tests passed",
                     total);
            $finish;
        end
    end
endmodule
