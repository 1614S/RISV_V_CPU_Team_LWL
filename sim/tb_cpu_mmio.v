`timescale 1ns/1ps
`default_nettype none

// Directed CPU-level test for the optional MMIO output register.
// Program: program/smoke_mmio.hex (9 instructions)
//   0x00 addi x5,x0,0x400; 0x04 addi x6,x0,0x2A;
//   0x08 addi x7,x0,0x100; 0x0C addi x8,x0,0x55;
//   0x10 sw x8,0(x7); sw x6,0(x5); lw x9,0(x5); lw x10,0(x7); jal x0,0
// Expected: x5=0x400, x6=0x2A, x7=0x100, x8=0x55, x9=0, x10=0x55,
//           mmio_out=0x2A, pc=0x20, illegal=0,
//           DMEM[0x100]=0x55 and all other DMEM words stay 0.
module tb_cpu_mmio;

    reg         clk;
    reg         rst;
    wire [31:0] pc;
    wire [31:0] instr;
    wire        illegal;
    wire [31:0] mmio_out;

    integer errors;
    integer steps;
    integer fi;
    localparam MAX_STEPS = 30;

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

`ifdef TB_DUMP_VCD
    initial begin
        $dumpfile("tb_cpu_mmio.vcd");
        $dumpvars(0, tb_cpu_mmio);
    end
`endif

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
        check32("pc",         32'h0000_0020, pc);
        check32("mmio_out",   32'h0000_002A, mmio_out);
        check32("x5",         32'h0000_0400, dut.u_regfile.regs[5]);
        check32("x6",         32'h0000_002A, dut.u_regfile.regs[6]);
        check32("x7",         32'h0000_0100, dut.u_regfile.regs[7]);
        check32("x8",         32'h0000_0055, dut.u_regfile.regs[8]);
        check32("x9",         32'h0000_0000, dut.u_regfile.regs[9]);
        check32("x10",        32'h0000_0055, dut.u_regfile.regs[10]);
        check32("illegal",    32'h0000_0000, illegal);

        // Direct side-effect checks for G1:
        //   DMEM[0x100] is the sentinel (word 64);
        //   the 0x400 MMIO write must not have overwritten word 0 or any other word;
        //   x9=0 above proves lw 0x400 returns 0.
        check32("dmem_0x100", 32'h0000_0055, dut.u_dmem.mem[64]);
        for (fi = 0; fi < 256; fi = fi + 1) begin
            if (dut.u_dmem.mem[fi] !== ((fi == 64) ? 32'h0000_0055 : 32'h0000_0000)) begin
                errors = errors + 1;
                $display("ERROR signal=dmem_word index=%0d exp=%08h act=%08h",
                         fi, (fi == 64) ? 32'h0000_0055 : 32'h0000_0000,
                         dut.u_dmem.mem[fi]);
            end
        end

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
