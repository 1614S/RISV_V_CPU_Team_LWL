`timescale 1ns/1ps

module tb_control_mem;

    reg  [31:0] instr;

    wire [2:0] alu_op;
    wire       alu_a_sel;
    wire       alu_b_sel;
    wire [1:0] imm_sel;
    wire       reg_write;
    wire [1:0] wb_sel;
    wire       mem_read;
    wire       mem_write;
    wire       branch;
    wire       branch_ne;
    wire       jump;
    wire       illegal;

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

    task check_control;
        input [31:0] test_instr;
        input [15:0] expected;
        input [8*12-1:0] test_name;
        begin
            instr = test_instr;
            #1;

            if ({alu_op, alu_a_sel, alu_b_sel, imm_sel,
                 reg_write, wb_sel, mem_read, mem_write,
                 branch, branch_ne, jump, illegal} !== expected) begin
                $display("FAIL %0s", test_name);
                $display("  instr    = %h", test_instr);
                $display("  expected = %b", expected);
                $display("  actual   = %b",
                    {alu_op, alu_a_sel, alu_b_sel, imm_sel,
                     reg_write, wb_sel, mem_read, mem_write,
                     branch, branch_ne, jump, illegal});
            end else begin
                $display("PASS %0s", test_name);
            end
        end
    endtask

    initial begin
       
        // lw x7, 0(x5)
        check_control(
            32'h0002A383,
            {3'b000, 1'b0, 1'b1, 2'b00,
             1'b1, 2'b01, 1'b1, 1'b0,
             1'b0, 1'b0, 1'b0, 1'b0},
            "lw"
        );

        // sw x6, 0(x5)
        check_control(
            32'h0062A023,
            {3'b000, 1'b0, 1'b1, 2'b01,
             1'b0, 2'b00, 1'b0, 1'b1,
             1'b0, 1'b0, 1'b0, 1'b0},
            "sw"
        );

        // beq x5, x6, +8
        check_control(
            32'h00628463,
            {3'b001, 1'b0, 1'b0, 2'b10,
             1'b0, 2'b00, 1'b0, 1'b0,
             1'b1, 1'b0, 1'b0, 1'b0},
            "beq"
        );

        // bne x5, x6, +8
        check_control(
            32'h00629463,
            {3'b001, 1'b0, 1'b0, 2'b10,
             1'b0, 2'b00, 1'b0, 1'b0,
             1'b1, 1'b1, 1'b0, 1'b0},
            "bne"
        );

        // jal x1, +8
        check_control(
            32'h008000EF,
            {3'b000, 1'b0, 1'b0, 2'b11,
             1'b1, 2'b10, 1'b0, 1'b0,
             1'b0, 1'b0, 1'b1, 1'b0},
            "jal"
        );

        $finish;
    end

endmodule
