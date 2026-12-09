`timescale 1ns / 1ps

module tb_pc();
    reg clk;
    reg rst;
    wire [31:0] pc_out;
    wire [31:0] instr_out;
    
    wire [31:0] next_pc;           
    assign next_pc = pc_out + 4; 

    pc u_pc (
        .clk(clk),
        .rst(rst),
        .pc_next(next_pc),
        .pc(pc_out)
    );

    imem u_imem (
        .addr(pc_out),
        .instr(instr_out)
    );

    initial begin
        clk = 0;
        forever #10 clk = ~clk;
    end

    initial begin
        rst = 1;
        #25;
        
        // Check reset
        if (pc_out == 32'h00000000) 
            $display("PASS: Reset successful. PC is 0.");
        else 
            $display("FAIL: Reset failed. PC is %h", pc_out);

        // Check the FIRST instruction while PC is still 0
        if (instr_out == 32'h00500093) 
            $display("PASS: Instruction 00500093 fetched at address 0.");
        else 
            $display("FAIL: Expected 00500093, but got %h", instr_out);

        // Release reset
        rst = 0;
        
        // Wait for PC to update (next clock edge)
        #20; 
        if (pc_out == 32'h00000004) 
            $display("PASS: PC updated to 4.");
        else 
            $display("FAIL: PC did not update to 4. Current PC: %h", pc_out);

        // Check the SECOND instruction after PC updates
        if (instr_out == 32'h00308113) 
            $display("PASS: Instruction 00308113 fetched at address 4.");
        else 
            $display("FAIL: Expected 00308113, but got %h", instr_out);

        #100;
        $finish;
    end
endmodule
