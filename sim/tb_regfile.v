`timescale 1ns / 1ps

// Verilog-2001 self-checking testbench. Clock period: 10 ns.
// Normal input changes occur on falling edges; checks occur after NBA updates.
module tb_regfile;
    reg clk, rst, we;
    reg [4:0] rs1_addr, rs2_addr, rd_addr;
    reg [31:0] rd_data;
    wire [31:0] rs1_data, rs2_data;

    integer stage, errors, checks, i, round_id, seed;
    reg [31:0] model [0:31];
    reg [31:0] random_bits;

    regfile dut (
        .clk(clk), .rst(rst), .we(we),
        .rs1_addr(rs1_addr), .rs2_addr(rs2_addr),
        .rd_addr(rd_addr), .rd_data(rd_data),
        .rs1_data(rs1_data), .rs2_data(rs2_data)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

`ifdef DUMP_VCD
    initial begin
        $dumpfile("tb_regfile.vcd");
        $dumpvars(0, tb_regfile);
    end
`endif

    task check32;
        input [31:0] actual;
        input [31:0] expected;
        input [8*40-1:0] label_text;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("ERROR stage=%0d t=%0t %0s got=%h expected=%h",
                         stage, $time, label_text, actual, expected);
            end
        end
    endtask

    task check_pair;
        input [31:0] expected1, expected2;
        begin
            check32(rs1_data, expected1, "read port 1");
            check32(rs2_data, expected2, "read port 2");
        end
    endtask

    // One synchronous write, followed by readback through port 1.
    task write_word;
        input [4:0] address;
        input [31:0] data;
        begin
            @(negedge clk);
            we = 1'b1;
            rd_addr = address;
            rd_data = data;
            rs1_addr = address;
            rs2_addr = 5'd0;
            @(posedge clk);
            #1;
            if (address != 5'd0)
                model[address] = data;
            check_pair(model[address], 32'b0);
        end
    endtask

    // Changing a read address must work without waiting for a rising edge.
    task read_pair;
        input [4:0] address1, address2;
        input [31:0] expected1, expected2;
        begin
            @(negedge clk);
            we = 1'b0;
            rs1_addr = address1;
            rs2_addr = address2;
            #1;
            check_pair(expected1, expected2);
        end
    endtask

    initial begin
        rst = 1'b0;
        we = 1'b0;
        rs1_addr = 5'd1;
        rs2_addr = 5'd0;
        rd_addr = 5'd0;
        rd_data = 32'b0;
        stage = 0;
        errors = 0;
        checks = 0;
        seed = 32'h013579bd;
        $timeformat(-9, 0, " ns", 0);
        for (i = 0; i < 32; i = i + 1)
            model[i] = 32'b0;
        $display("Expected finish: 2171 ns. In Vivado, run for 3 us.");

        stage = 1;
        $display("STAGE 1: initial synchronous reset and zero reads");
        #2 rst = 1'b1;       // Reset is sampled only on a rising edge.
        @(posedge clk);
        #1 check_pair(32'b0, 32'b0);
        @(negedge clk);
        rs1_addr = 5'd31;
        rs2_addr = 5'd0;
        #1 check_pair(32'b0, 32'b0);
        @(negedge clk);
        rst = 1'b0;
        #1 check_pair(32'b0, 32'b0);

        stage = 2;
        $display("STAGE 2: write and read back every register x1..x31");
        for (i = 1; i < 32; i = i + 1)
            write_word(i, 32'h10203040 ^ (i * 32'h01010101));

        stage = 3;
        $display("STAGE 3: independent asynchronous reads, including same address");
        for (i = 0; i < 32; i = i + 1)
            read_pair(i, 31-i, model[i], model[31-i]);
        read_pair(5'd7, 5'd7, model[7], model[7]);

        stage = 4;
        $display("STAGE 4: writes to x0 are ignored; both reads stay zero");
        write_word(5'd0, 32'hffffffff);
        write_word(5'd0, 32'h89abcdef);
        read_pair(5'd0, 5'd0, 32'b0, 32'b0);

        stage = 5;
        $display("STAGE 5: disabled writes preserve the stored data");
        @(negedge clk);
        we = 1'b0;
        rd_addr = 5'd5;
        rd_data = 32'h00000000;
        rs1_addr = 5'd5;
        rs2_addr = 5'd6;
        @(posedge clk);
        #1 check_pair(model[5], model[6]);
        @(negedge clk);
        rd_addr = 5'd6;
        rd_data = 32'hffffffff;
        @(posedge clk);
        #1 check_pair(model[5], model[6]);

        stage = 6;
        $display("STAGE 6: write data must not change storage before a rising edge");
        @(negedge clk);
        we = 1'b1;
        rd_addr = 5'd12;
        rd_data = 32'hdeadbeef;
        rs1_addr = 5'd12;
        rs2_addr = 5'd0;
        #1 check_pair(model[12], 32'b0);
        #3 check_pair(model[12], 32'b0);
        @(posedge clk);
        #1;
        model[12] = 32'hdeadbeef;
        check_pair(model[12], 32'b0);

        stage = 7;
        $display("STAGE 7: same-address reads are old before edge, new after NBA");
        @(negedge clk);
        we = 1'b1;
        rd_addr = 5'd9;
        rd_data = 32'h87654321;
        rs1_addr = 5'd9;
        rs2_addr = 5'd9;
        #1 check_pair(model[9], model[9]);
        @(posedge clk);
        #1;
        model[9] = 32'h87654321;
        check_pair(model[9], model[9]);
        write_word(5'd9, 32'h12345678);

        stage = 8;
        $display("STAGE 8: full-width data patterns and repeated overwrite");
        write_word(5'd1, 32'h00000000);
        write_word(5'd1, 32'hffffffff);
        write_word(5'd1, 32'h80000000);
        write_word(5'd1, 32'h7fffffff);
        write_word(5'd1, 32'haaaaaaaa);
        write_word(5'd1, 32'h55555555);

        stage = 9;
        $display("STAGE 9: 100 fixed-seed randomized reference-model rounds");
        for (round_id = 0; round_id < 100; round_id = round_id + 1) begin
            @(negedge clk);
            random_bits = $random(seed);
            rs1_addr = random_bits[4:0];
            rs2_addr = random_bits[9:5];
            rd_addr = random_bits[14:10];
            we = random_bits[15];
            rd_data = $random(seed);
            #1 check_pair(model[rs1_addr], model[rs2_addr]);
            @(posedge clk);
            #1;
            if (we && (rd_addr != 5'd0))
                model[rd_addr] = rd_data;
            check_pair(model[rs1_addr], model[rs2_addr]);
        end

        stage = 10;
        $display("STAGE 10: synchronous reset, short reset pulse, reset priority");
        write_word(5'd20, 32'h2468ace0);

        // This entire reset pulse falls between two rising clock edges.
        // It must not clear the known nonzero value in x20.
        @(negedge clk);
        we = 1'b0;
        rs1_addr = 5'd20;
        rs2_addr = 5'd20;
        #1 check_pair(model[20], model[20]);
        #1 rst = 1'b1;
        #1 check_pair(model[20], model[20]);
        #1 rst = 1'b0;
        @(posedge clk);
        #1 check_pair(model[20], model[20]);

        // Assert reset away from an edge. Data must remain until the edge.
        // An enabled write on that edge must be overridden by reset.
        @(negedge clk);
        rst = 1'b0;
        we = 1'b1;
        rd_addr = 5'd20;
        rd_data = 32'hffffffff;
        rs1_addr = 5'd20;
        rs2_addr = 5'd20;
        #2 rst = 1'b1;
        #1 check_pair(model[20], model[20]);
        @(posedge clk);
        #1;
        for (i = 0; i < 32; i = i + 1)
            model[i] = 32'b0;
        check_pair(32'b0, 32'b0);
        @(posedge clk);      // Holding reset also overrides another write.
        #1 check_pair(32'b0, 32'b0);
        @(negedge clk);
        rst = 1'b0;
        we = 1'b0;
        #1 check_pair(32'b0, 32'b0);
        for (i = 0; i < 32; i = i + 1)
            read_pair(i, 31-i, 32'b0, 32'b0);

        if (errors == 0) begin
            $display("ALL TESTS PASSED: %0d checks, 10 stages, time=%0t",
                     checks, $time);
            $finish;
        end else begin
            $display("TEST FAILED: %0d errors in %0d checks", errors, checks);
            $stop;
        end
    end

    initial begin
        #5000;
        $display("TEST FAILED: timeout at %0t", $time);
        $stop;
    end
endmodule
