`timescale 1ns/1ps
`default_nettype none

// Self-checking IMEM unit test.
// Uses the real full-program image; run from the repository root, or from a
// directory that contains a program/ link to the repository program/ folder.
module tb_imem;
    reg  [31:0] addr;
    wire [31:0] instr;

    integer errors;
    integer checks;

    imem #(
        .INIT_FILE("program/test_program.hex")
    ) u_imem (
        .addr  (addr),
        .instr (instr)
    );

    task check_instr;
        input [31:0] test_addr;
        input [31:0] expected;
        input [8*48-1:0] label;
        begin
            addr = test_addr;
            #1;  // IMEM is asynchronous; no clock edge is needed.
            checks = checks + 1;
            if (instr !== expected) begin
                errors = errors + 1;
                $display("ERROR tb_imem %0s: addr=%08h instr=%08h expected=%08h",
                         label, test_addr, instr, expected);
            end else begin
                $display("PASS tb_imem %0s: addr=%08h instr=%08h",
                         label, test_addr, instr);
            end
        end
    endtask

    initial begin
        errors = 0;
        checks = 0;
        addr   = 32'b0;

        // Current program/test_program.hex: addi x5, addi x6, addi x7.
        check_instr(32'h0000_0000, 32'h0050_0293, "word 0");
        check_instr(32'h0000_0004, 32'h0070_0313, "word 1");
        check_instr(32'h0000_0008, 32'hFFF0_0393, "word 2");

        // Program is 34 words; the rest of the 256-word IMEM must read zero.
        check_instr(32'h0000_03FC, 32'h0000_0000, "unused last word");

        // Address 0x400 is outside the 1 KiB IMEM; must return zero, not wrap.
        check_instr(32'h0000_0400, 32'h0000_0000, "out of range");

        // Re-read word 0 after word 1 to show the read is purely asynchronous.
        check_instr(32'h0000_0000, 32'h0050_0293, "asynchronous re-read word 0");

        if (errors == 0) begin
            $display("TB_IMEM PASS: %0d checks", checks);
            $display("RESULT: PASS");
            $display("PASS");
            $finish;
        end else begin
            $display("TB_IMEM FAIL: %0d of %0d checks failed", errors, checks);
            $display("RESULT: FAIL");
            $fatal(1, "tb_imem failed");
        end
    end
endmodule

`default_nettype wire
