`timescale 1ns/1ps
`default_nettype none

// Directed CPU-level test for the optional MMIO output register.
// Program: program/smoke_mmio.hex
//   addi x5,x0,0x400; addi x6,x0,0x2A; sw x6,0(x5); jal x0,0
// Expected: x5=0x400, x6=0x2A, mmio_out=0x2A, pc=0x0C, illegal=0.
module tb_cpu_mmio;

    reg         clk;
    reg         rst;
    wire [31:0] pc;
    wire [31:0] instr;
    wire        illegal;
    wire [31:0] mmio_out;

    integer errors;
    integer steps;
    localparam MAX_STEPS = 20;

    cpu dut (
        .clk      (clk),
        .rst      (rst),
        .pc       (pc),
        .instr    (instr),
        .illegal  (illegal),
        .mmio_out (mmio_out)
    );

    defparam dut.u_imem.INIT_FILE = "program/smoke_mmio.hex";

    initial clk = 1'b0;
    always #10 clk = ~clk;

    task check32;
        input [8*24-1:0] sig;
        input [31:0]     expected;
        input [31:0]     actual;
        begin
            if (actual !== expected) begin
                errors = errors + 1;
                $display("ERROR signal=%0s exp=%08h act=%08h", sig, expected, actual);
            end
        end
    endtask

    initial begin
        errors = 0;
        steps  = 0;
        rst    = 1'b1;

        // Same reset convention as tb_cpu.v: two rising edges, release on negedge.
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        // Wait until the halt instruction appears, with a small bound.
        while ((instr !== 32'h0000_006F) && (steps < MAX_STEPS)) begin
            @(posedge clk);
            @(negedge clk);
            steps = steps + 1;
        end

        if (instr !== 32'h0000_006F) begin
            errors = errors + 1;
            $display("ERROR timeout: halt instruction not reached after %0d steps", steps);
        end else begin
            // One extra cycle confirms the halt instruction keeps PC in place.
            @(posedge clk);
            @(negedge clk);
        end

        check32("halt_instr", 32'h0000_006F, instr);
        check32("pc",         32'h0000_000C, pc);
        check32("mmio_out",   32'h0000_002A, mmio_out);
        check32("x5",         32'h0000_0400, dut.u_regfile.regs[5]);
        check32("x6",         32'h0000_002A, dut.u_regfile.regs[6]);
        check32("illegal",    32'h0000_0000, illegal);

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
