//-----------------------------------------------------------------------------
// rtl/wbmux.v
// RISC-V single-cycle CPU - compile-only interface skeleton (interface v1.0)
// Owner: E
// TODO(E): implement the ALU/MEM/PC+4 writeback selector.
//-----------------------------------------------------------------------------
`default_nettype none

module wbmux (
    input  wire [31:0] alu_result,
    input  wire [31:0] mem_rdata,
    input  wire [31:0] pc_plus4,
    input  wire [1:0]  wb_sel,
    output reg  [31:0] wb_data
);

    // Safe placeholder: keeps the top level compilable and X-free.
    // TODO(E): replace with the real wb_sel case statement.
    always @(*) begin
        wb_data = 32'b0;
    end

endmodule

`default_nettype wire
