`timescale 1ns/1ps
`default_nettype none

// =============================================================================
//  tb_cpu_state.v
//  Random/differential-test companion for tools/random_diff.py
//
//  Unlike sim/tb_cpu.v, this TB has NO expected vectors: it simply runs the
//  program loaded into random_program.hex, waits for the halt instruction
//  (jal x0,0), and dumps the final architectural state in the STATE format
//  used by docs/TB_CONTRACT.md.  tools/random_diff.py compares that dump with
//  the independent Python ISA model.
//
//  Program file is intentionally fixed so the Python driver can compile the
//  snapshot once and then overwrite only the hex file for each random program.
//  The driver runs xsim from its own work directory containing
//  random_program.hex.
// =============================================================================
module tb_cpu_state;

    localparam MAX_CYCLES = 2000;

    reg         clk;
    reg         rst;
    wire [31:0] pc;
    wire [31:0] instr;
    wire        illegal;
    wire [31:0] mmio_out;

    integer cycles;
    integer i;
    reg     illegal_seen;
    reg [31:0] halt_pc;

    cpu dut (
        .clk      (clk),
        .rst      (rst),
        .pc       (pc),
        .instr    (instr),
        .illegal  (illegal),
        .mmio_out (mmio_out)
    );

    // Fixed relative path; the Python driver runs xsim from a work directory
    // that contains random_program.hex.
    defparam dut.u_imem.INIT_FILE = "random_program.hex";

    initial clk = 1'b0;
    always #10 clk = ~clk;

    // Remember whether any retired instruction was flagged illegal.
    always @(negedge clk) begin
        if (!rst && illegal)
            illegal_seen = 1'b1;
    end

    initial begin
        cycles       = 0;
        illegal_seen = 1'b0;
        halt_pc      = 32'h0;
        rst          = 1'b1;

        // Same reset sequence as the other TBs (contract section 2.2).
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        // Execute until the halt marker is fetched.  Forward-only branches in
        // the random programs guarantee termination; the fixed loop is bounded.
        while ((instr !== 32'h0000_006F) && (cycles < MAX_CYCLES)) begin
            @(negedge clk);
            cycles = cycles + 1;
        end

        if (instr !== 32'h0000_006F) begin
            $display("ERROR timeout cycle=%0d pc=%08h instr=%08h",
                     cycles, pc, instr);
            $fatal(1, "tb_cpu_state: TIMEOUT");
        end

        // Let the halt instruction retire and confirm PC stays put.
        halt_pc = pc;
        @(posedge clk);
        #1;
        if (pc !== halt_pc) begin
            $display("ERROR halt PC changed: pc=%08h expected=%08h",
                     pc, halt_pc);
            $fatal(1, "tb_cpu_state: halt PC changed");
        end
        cycles = cycles + 1;  // include the halt instruction, like exp_*.vh

        if (illegal_seen) begin
            $display("ERROR illegal instruction observed; pc=%08h instr=%08h",
                     pc, instr);
            $fatal(1, "tb_cpu_state: illegal instruction");
        end

        // Final state dump.  The driver compares these lines with ref_model.py.
        $display("STATE PC %08h", pc);
        $display("STATE CYCLES %0d", cycles);
        for (i = 0; i < 32; i = i + 1)
            $display("STATE REG %02h %08h", i, dut.u_regfile.regs[i]);

        for (i = 0; i < 256; i = i + 1)
            if (dut.u_dmem.mem[i] !== 32'b0)
                $display("STATE DMEM %08h %08h", i * 4, dut.u_dmem.mem[i]);

        $display("STATE END");
        $finish;
    end

endmodule

`default_nettype wire
