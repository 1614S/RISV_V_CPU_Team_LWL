
`timescale 1ns / 1ps

module tb_control;

    reg  [31:0] instr;

    wire [2:0] alu_op;
    wire alu_a_sel;
    wire alu_b_sel;
    wire [1:0] imm_sel;
    wire reg_write;
    wire [1:0] wb_sel;
    wire mem_read;
    wire mem_write;
    wire branch;
    wire branch_ne;
    wire jump;
    wire illegal;

    integer pass_count;
    integer fail_count;

    control u_control (
        .instr(instr),
        .alu_op(alu_op),
        .alu_a_sel(alu_a_sel),
        .alu_b_sel(alu_b_sel),
        .imm_sel(imm_sel),
        .reg_write(reg_write),
        .wb_sel(wb_sel),
        .mem_read(mem_read),
        .mem_write(mem_write),
        .branch(branch),
        .branch_ne(branch_ne),
        .jump(jump),
        .illegal(illegal)
    );

    task check;
        input [8*20-1:0] name;
        input [2:0] exp_alu_op;
        input exp_alu_a_sel;
        input exp_alu_b_sel;
        input [1:0] exp_imm_sel;
        input exp_reg_write;
        input [1:0] exp_wb_sel;
        input exp_mem_read;
        input exp_mem_write;
        input exp_branch;
        input exp_branch_ne;
        input exp_jump;
        input exp_illegal;

        begin
            #10;
            if (
                alu_op === exp_alu_op &&
                alu_a_sel === exp_alu_a_sel &&
                alu_b_sel === exp_alu_b_sel &&
                imm_sel === exp_imm_sel &&
                reg_write === exp_reg_write &&
                wb_sel === exp_wb_sel &&
                mem_read === exp_mem_read &&
                mem_write === exp_mem_write &&
                branch === exp_branch &&
                branch_ne === exp_branch_ne &&
                jump === exp_jump &&
                illegal === exp_illegal
            ) begin
                $display("PASS: %0s", name);
                pass_count = pass_count + 1;
            end else begin
                $display("FAIL: %0s", name);
                $display("  alu_op=%b alu_a_sel=%b alu_b_sel=%b",
                         alu_op, alu_a_sel, alu_b_sel);
                $display("  imm_sel=%b reg_write=%b wb_sel=%b",
                         imm_sel, reg_write, wb_sel);
                $display("  mem_read=%b mem_write=%b",
                         mem_read, mem_write);
                $display("  branch=%b branch_ne=%b jump=%b illegal=%b",
                         branch, branch_ne, jump, illegal);
                fail_count = fail_count + 1;
            end
        end
    endtask

    initial begin
        pass_count = 0;
        fail_count = 0;
        instr = 32'b0;

        // add x3, x1, x2
        instr = {7'b0000000, 5'd2, 5'd1, 3'b000, 5'd3, 7'b0110011};
        check("add", 3'b000, 0, 0, 2'b00, 1, 2'b00, 0, 0, 0, 0, 0, 0);

        // sub x3, x1, x2
        instr = {7'b0100000, 5'd2, 5'd1, 3'b000, 5'd3, 7'b0110011};
        check("sub", 3'b001, 0, 0, 2'b00, 1, 2'b00, 0, 0, 0, 0, 0, 0);

        // and x3, x1, x2
        instr = {7'b0000000, 5'd2, 5'd1, 3'b111, 5'd3, 7'b0110011};
        check("and", 3'b010, 0, 0, 2'b00, 1, 2'b00, 0, 0, 0, 0, 0, 0);

        // or x3, x1, x2
        instr = {7'b0000000, 5'd2, 5'd1, 3'b110, 5'd3, 7'b0110011};
        check("or", 3'b011, 0, 0, 2'b00, 1, 2'b00, 0, 0, 0, 0, 0, 0);

        // addi x3, x1, 5
        instr = {12'd5, 5'd1, 3'b000, 5'd3, 7'b0010011};
        check("addi", 3'b000, 0, 1, 2'b00, 1, 2'b00, 0, 0, 0, 0, 0, 0);

        // lw x3, 4(x1)
        instr = {12'd4, 5'd1, 3'b010, 5'd3, 7'b0000011};
        check("lw", 3'b000, 0, 1, 2'b00, 1, 2'b01, 1, 0, 0, 0, 0, 0);

        // sw x2, 4(x1)
        instr = {7'd0, 5'd2, 5'd1, 3'b010, 5'd4, 7'b0100011};
        check("sw", 3'b000, 0, 1, 2'b01, 0, 2'b00, 0, 1, 0, 0, 0, 0);

        // beq x1, x2, 8
        instr = {7'b0000000, 5'b00100, 5'd2, 5'd1,
                 3'b000, 4'b0000, 1'b0, 7'b1100011};
        check("beq", 3'b001, 0, 0, 2'b10, 0, 2'b00, 0, 0, 1, 0, 0, 0);

        // bne x1, x2, 8
        instr = {7'b0000000, 5'b00100, 5'd2, 5'd1,
                 3'b001, 4'b0000, 1'b0, 7'b1100011};
        check("bne", 3'b001, 0, 0, 2'b10, 0, 2'b00, 0, 0, 1, 1, 0, 0);

        // jal x1, 8
        instr = {20'd8, 5'd1, 7'b1101111};
        check("jal", 3'b000, 0, 0, 2'b11, 1, 2'b10, 0, 0, 0, 0, 1, 0);

        // Illegal instruction
        instr = 32'hFFFFFFFF;
        check("illegal", 3'b000, 0, 0, 2'b00, 0, 2'b00, 0, 0, 0, 0, 0, 1);

        $display("--------------------------------");
        $display("Test finished: PASS=%0d FAIL=%0d",
                 pass_count, fail_count);
        $display("--------------------------------");

        $finish;
    end

endmodule
