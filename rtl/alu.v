//-----------------------------------------------------------------------------
// rtl/alu.v
// RISC-V single-cycle CPU - compile-only interface skeleton (interface v1.0)
// Owner: A
// TODO(A): implement ADD/SUB/AND/OR and the address-addition path.
//-----------------------------------------------------------------------------
`default_nettype none

module alu (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [2:0]  alu_op,
    output reg  [31:0] result,
    output wire        zero
);

    // Safe placeholder: keeps the top level compilable and X-free.
    // TODO(A): replace with the real ALU case statement.
    always @(*) begin
        result = 32'b0;
    end

    assign zero = (result == 32'b0);

endmodule

`default_nettype wire
