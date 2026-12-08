`timescale 1ns/1ps
`default_nettype none

module tb_opmux;
    localparam [31:0] RS1_VALUE = 32'h0000_0100;
    localparam [31:0] RS2_VALUE = 32'h0000_002A;
    localparam [31:0] PC_VALUE  = 32'h0000_0020;
    localparam [31:0] IMM_VALUE = 32'hFFFF_FFFC;

    reg alu_a_sel;
    reg alu_b_sel;
    wire [31:0] alu_a;
    wire [31:0] alu_b;
    integer errors;

    opmux dut (
        .rs1_data  (RS1_VALUE),
        .rs2_data  (RS2_VALUE),
        .pc        (PC_VALUE),
        .imm       (IMM_VALUE),
        .alu_a_sel (alu_a_sel),
        .alu_b_sel (alu_b_sel),
        .alu_a     (alu_a),
        .alu_b     (alu_b)
    );

    task check_operands;
        input        select_a;
        input        select_b;
        input [31:0] expected_a;
        input [31:0] expected_b;
        begin
            alu_a_sel = select_a;
            alu_b_sel = select_b;
            #10;
            if (alu_a !== expected_a) begin
                $display("FAIL t=%0t sel=%b%b alu_a expected=%h actual=%h",
                         $time, select_a, select_b, expected_a, alu_a);
                errors = errors + 1;
            end
            if (alu_b !== expected_b) begin
                $display("FAIL t=%0t sel=%b%b alu_b expected=%h actual=%h",
                         $time, select_a, select_b, expected_b, alu_b);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        check_operands(1'b0, 1'b0, RS1_VALUE, RS2_VALUE);
        check_operands(1'b0, 1'b1, RS1_VALUE, IMM_VALUE);
        check_operands(1'b1, 1'b0, PC_VALUE,  RS2_VALUE);
        check_operands(1'b1, 1'b1, PC_VALUE,  IMM_VALUE);

        if (errors == 0)
            $display("PASS tb_opmux: all 4 selector combinations");
        else
            $display("FAIL tb_opmux: %0d output mismatches", errors);
        $finish;
    end
endmodule

`default_nettype wire
