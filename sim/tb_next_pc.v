`timescale 1ns/1ps

module tb_next_pc;

    reg  [31:0] pc, imm;
    reg         zero, branch, branch_ne, jump;
    wire [31:0] pc_plus4, pc_next;
    integer errors;

    next_pc dut (
        .pc        (pc),
        .imm       (imm),
        .zero      (zero),
        .branch    (branch),
        .branch_ne (branch_ne),
        .jump      (jump),
        .pc_plus4  (pc_plus4),
        .pc_next   (pc_next)
    );

    task check_case;
        input [8*24-1:0] case_name;
        input branch_in, branch_ne_in, zero_in, jump_in;
        input [31:0] offset, expected_next;
        begin
            branch    = branch_in;
            branch_ne = branch_ne_in;
            zero      = zero_in;
            jump      = jump_in;
            imm       = offset;
            #10;

            if (pc_next !== expected_next || pc_plus4 !== 32'h14) begin
                errors = errors + 1;
                $display("FAIL %0s: pc_next=%h expected=%h, pc_plus4=%h expected=00000014",
                         case_name, pc_next, expected_next, pc_plus4);
            end else begin
                $display("PASS %0s: pc_next=%h, pc_plus4=%h",
                         case_name, pc_next, pc_plus4);
            end
        end
    endtask

    initial begin
        pc = 32'h10;
        errors = 0;

        //                      branch, bne,   zero, jump, offset,  expected
        check_case("sequential", 1'b0,  1'b0, 1'b1, 1'b0,  32'd8,   32'h14);
        check_case("beq taken",  1'b1,  1'b0, 1'b1, 1'b0,  32'd8,   32'h18);
        check_case("beq no jump",1'b1,  1'b0, 1'b0, 1'b0,  32'd8,   32'h14);
        check_case("bne taken",  1'b1,  1'b1, 1'b0, 1'b0,  32'd8,   32'h18);
        check_case("bne no jump",1'b1,  1'b1, 1'b1, 1'b0,  32'd8,   32'h14);
        check_case("jal forward",1'b0,  1'b0, 1'b0, 1'b1,  32'd12,  32'h1C);
        check_case("jal backward",1'b0, 1'b0, 1'b0, 1'b1, -32'd8,   32'h08);

        if (errors == 0)
            $display("PASS: all 7 tests");
        else
            $display("FAIL: %0d test(s)", errors);

        $finish;
    end
endmodule
