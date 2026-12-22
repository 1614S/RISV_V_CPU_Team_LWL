`timescale 1ns/1ps
`default_nettype none

// Optional MMIO output register unit test.
// Checks: reset=0, 0x400 updates, other addresses ignored, reset clears.
module tb_mmio;

    reg         clk;
    reg         rst;
    reg         we;
    reg  [31:0] addr;
    reg  [31:0] wdata;
    wire [31:0] out;

    integer errors;

    mmio dut (
        .clk   (clk),
        .rst   (rst),
        .we    (we),
        .addr  (addr),
        .wdata (wdata),
        .out   (out)
    );

    initial clk = 1'b0;
    always #10 clk = ~clk;

    task check32;
        input [8*20-1:0] sig;
        input [31:0]     expected;
        input [31:0]     actual;
        begin
            if (actual !== expected) begin
                errors = errors + 1;
                $display("ERROR signal=%0s exp=%08h act=%08h", sig, expected, actual);
            end
        end
    endtask

    task write_word;
        input [31:0] a;
        input [31:0] d;
        begin
            @(negedge clk);
            we    = 1'b1;
            addr  = a;
            wdata = d;
            @(posedge clk);
            @(negedge clk);
            we    = 1'b0;
            addr  = 32'b0;
            wdata = 32'b0;
        end
    endtask

`ifdef TB_DUMP_VCD
    initial begin
        $dumpfile("tb_mmio.vcd");
        $dumpvars(0, tb_mmio);
    end
`endif

    initial begin
        errors = 0;
        rst    = 1'b1;
        we     = 1'b0;
        addr   = 32'b0;
        wdata  = 32'b0;

        // Reset: high for two rising edges, released on a falling edge.
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;
        check32("reset", 32'h0000_0000, out);

        // A normal DMEM address must not affect the MMIO output.
        write_word(32'h0000_0100, 32'hDEAD_BEEF);
        check32("ignore_0x100", 32'h0000_0000, out);

        // A store to 0x400 captures the register.
        write_word(32'h0000_0400, 32'h0000_002A);
        check32("write_0x400", 32'h0000_002A, out);

        // A second store updates the same register.
        write_word(32'h0000_0400, 32'hCAFE_BABE);
        check32("update_0x400", 32'hCAFE_BABE, out);

        // A nearby but different address is ignored.
        write_word(32'h0000_0404, 32'h1234_5678);
        check32("ignore_0x404", 32'hCAFE_BABE, out);

        // Address 0x400 without write-enable must also be ignored (we gating).
        @(negedge clk);
        we    = 1'b0;
        addr  = 32'h0000_0400;
        wdata = 32'h1111_1111;
        @(posedge clk);
        @(negedge clk);
        check32("ignore_we0", 32'hCAFE_BABE, out);
        addr  = 32'b0;
        wdata = 32'b0;

        // Synchronous reset clears the output.
        @(negedge clk);
        rst = 1'b1;
        @(posedge clk);
        @(negedge clk);
        rst = 1'b0;
        check32("reset_again", 32'h0000_0000, out);

        if (errors == 0) begin
            $display("RESULT: PASS");
            $finish;
        end else begin
            $display("RESULT: FAIL errors=%0d", errors);
            $fatal(1, "RESULT: FAIL");
        end
    end

endmodule

`default_nettype wire
