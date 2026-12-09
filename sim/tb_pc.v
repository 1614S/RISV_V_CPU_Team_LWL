`timescale 1ns/1ps
`default_nettype none

// Self-checking PC register unit test.
// Verifies synchronous reset, rising-edge update, no early combinational
// update, and reset priority over a simultaneous pc_next value.
module tb_pc;
    reg         clk;
    reg         rst;
    reg  [31:0] pc_next;
    wire [31:0] pc;

    integer errors;
    integer checks;

    pc dut (
        .clk     (clk),
        .rst     (rst),
        .pc_next (pc_next),
        .pc      (pc)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;  // 10 ns period
    end

    task check32;
        input [8*40-1:0] label;
        input [31:0]     expected;
        input [31:0]     actual;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("ERROR tb_pc %0s: expected=%08h actual=%08h",
                         label, expected, actual);
            end else begin
                $display("PASS tb_pc %0s: pc=%08h", label, actual);
            end
        end
    endtask

    initial begin
        errors  = 0;
        checks  = 0;
        rst     = 1'b1;
        pc_next = 32'h0000_0000;

        // Reset is synchronous: the first rising edge clears PC.
        @(posedge clk);
        #1;
        check32("reset_pc", 32'h0000_0000, pc);

        // Release reset and load a new value on the next rising edge.
        @(negedge clk);
        rst     = 1'b0;
        pc_next = 32'h0000_0004;
        @(posedge clk);
        #1;
        check32("load_00000004", 32'h0000_0004, pc);

        // Changing pc_next must not update PC before the rising edge.
        @(negedge clk);
        pc_next = 32'h0000_0100;
        #1;
        check32("no_early_update", 32'h0000_0004, pc);
        @(posedge clk);
        #1;
        check32("load_00000100", 32'h0000_0100, pc);

        // Assert reset between edges: PC keeps its old value until the edge.
        @(negedge clk);
        rst     = 1'b1;
        pc_next = 32'h0000_0200;
        #1;
        check32("sync_reset_not_yet", 32'h0000_0100, pc);
        @(posedge clk);
        #1;
        check32("reset_priority", 32'h0000_0000, pc);

        // Reset overrides pc_next; after release the next value is loaded.
        @(negedge clk);
        rst     = 1'b0;
        pc_next = 32'h0000_0300;
        @(posedge clk);
        #1;
        check32("load_after_reset", 32'h0000_0300, pc);

        if (errors == 0) begin
            $display("TB_PC PASS: %0d checks", checks);
            $display("RESULT: PASS");
            $display("PASS");
            $finish;
        end else begin
            $display("TB_PC FAIL: %0d of %0d checks failed", errors, checks);
            $display("RESULT: FAIL");
            $fatal(1, "tb_pc failed");
        end
    end
endmodule

`default_nettype wire
