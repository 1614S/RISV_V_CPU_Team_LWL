`timescale 1ns/1ps
`default_nettype none

module tb_wbmux;
    localparam [31:0] ALU_VALUE  = 32'h0000_0104;
    localparam [31:0] MEM_VALUE  = 32'h0000_002A;
    localparam [31:0] LINK_VALUE = 32'h0000_0024;

    reg [1:0] wb_sel;
    wire [31:0] wb_data;
    integer errors;

    wbmux dut (
        .alu_result (ALU_VALUE),
        .mem_rdata  (MEM_VALUE),
        .pc_plus4   (LINK_VALUE),
        .wb_sel     (wb_sel),
        .wb_data    (wb_data)
    );

    task check_writeback;
        input [1:0]  select;
        input [31:0] expected;
        begin
            wb_sel = select;
            #10;
            if (wb_data !== expected) begin
                $display("FAIL t=%0t wb_sel=%b wb_data expected=%h actual=%h",
                         $time, select, expected, wb_data);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        check_writeback(2'b00, ALU_VALUE);
        check_writeback(2'b01, MEM_VALUE);
        check_writeback(2'b10, LINK_VALUE);
        check_writeback(2'b11, 32'b0);

        if (errors == 0)
            $display("PASS tb_wbmux: all 4 writeback selections");
        else
            $display("FAIL tb_wbmux: %0d output mismatches", errors);
        $finish;
    end
endmodule

`default_nettype wire
