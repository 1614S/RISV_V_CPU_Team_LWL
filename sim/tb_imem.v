`timescale 1ns / 1ps

module tb_imem();
    reg  [31:0] addr;
    wire [31:0] instr;

    // Override default parameter to use the local test file
    defparam u_imem.INIT_FILE = "test.mem";

    // Instantiate the IMEM module
    imem u_imem (
        .addr(addr),
        .instr(instr)
    );

    initial begin
        // Test case 1: Read address 0
        addr = 32'h00000000;
        #10; 
        if (instr == 32'h00500093) 
            $display("PASS: Address 0 read instruction 00500093 correctly.");
        else 
            $display("FAIL: Address 0 read %h, expected 00500093.", instr);

        // Test case 2: Read address 4
        addr = 32'h00000004;
        #10;
        if (instr == 32'h00308113) 
            $display("PASS: Address 4 read instruction 00308113 correctly.");
        else 
            $display("FAIL: Address 4 read %h, expected 00308113.", instr);

        // End simulation
        $finish;
    end
endmodule