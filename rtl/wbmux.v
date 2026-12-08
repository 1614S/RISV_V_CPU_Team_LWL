//-----------------------------------------------------------------------------
// rtl/wbmux.v
// RISC-V single-cycle CPU - register writeback selector (interface v1.0)
// Owner: E
//-----------------------------------------------------------------------------
`default_nettype none

module wbmux (
    input  wire [31:0] alu_result,
    input  wire [31:0] mem_rdata,
    input  wire [31:0] pc_plus4,
    input  wire [1:0]  wb_sel,
    output reg  [31:0] wb_data
);

    always @(*) begin
        case (wb_sel)
            2'b00:   wb_data = alu_result;
            2'b01:   wb_data = mem_rdata;
            2'b10:   wb_data = pc_plus4;
            default: wb_data = 32'b0;
        endcase
    end

endmodule

`default_nettype wire
