`timescale 1ns / 1ps

module tb_immgen;

    reg  [31:0] instr;
    reg  [1:0]  imm_sel;
    wire [31:0] imm;

    integer errors;

    immgen uut (
        .instr(instr),
        .imm_sel(imm_sel),
        .imm(imm)
    );

    initial begin
        errors = 0;

        // Test 1: I-type positive
        instr = 32'b0;
        instr[31:20] = 12'h007;
        imm_sel = 2'b00;
        #10;
        if (imm !== 32'h00000007) errors = errors + 1;

        // Test 2: I-type negative
        instr = 32'b0;
        instr[31:20] = 12'hFFF;
        imm_sel = 2'b00;
        #10;
        if (imm !== 32'hFFFFFFFF) errors = errors + 1;

        // Test 3: S-type positive
        instr = 32'b0;
        instr[11:7] = 5'h05;
        imm_sel = 2'b01;
        #10;
        if (imm !== 32'h00000005) errors = errors + 1;

        // Test 4: S-type negative
        instr = 32'b0;
        instr[31:25] = 7'h7F;
        instr[11:7] = 5'h1F;
        imm_sel = 2'b01;
        #10;
        if (imm !== 32'hFFFFFFFF) errors = errors + 1;

        // Test 5: B-type positive, offset = 8
        instr = 32'b0;
        instr[11:8] = 4'b0100;
        imm_sel = 2'b10;
        #10;
        if (imm !== 32'h00000008) errors = errors + 1;

        // Test 6: B-type negative, offset = -4
        instr = 32'b0;
        instr[31] = 1'b1;
        instr[7] = 1'b1;
        instr[30:25] = 6'b111111;
        instr[11:8] = 4'b1110;
        imm_sel = 2'b10;
        #10;
        if (imm !== 32'hFFFFFFFC) errors = errors + 1;

        // Test 7: J-type positive, offset = 4
        instr = 32'b0;
        instr[22] = 1'b1;
        imm_sel = 2'b11;
        #10;
        if (imm !== 32'h00000004) errors = errors + 1;

        // Test 8: J-type negative, offset = -4
        instr = 32'b0;
        instr[31] = 1'b1;
        instr[19:12] = 8'hFF;
        instr[20] = 1'b1;
       instr[30:21] = 10'h3FE;
        imm_sel = 2'b11;
        #10;
        if (imm !== 32'hFFFFFFFC) errors = errors + 1;

        // Print result
        if (errors == 0)
            $display("ALL TESTS PASSED!");
        else
            $display("TEST FAILED! Errors = %0d", errors);

        $finish;
    end

endmodule