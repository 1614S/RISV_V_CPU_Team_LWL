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
localparam ALU_ADD = 3'b000;
localparam ALU_SUB = 3'b001;
localparam ALU_AND = 3'b010;
localparam ALU_OR = 3'b011;

    // Safe placeholder: keeps the top level compilable and X-free.
    // TODO(A): replace with the real ALU case statement.
    always @(*) begin
        result = 32'b0;
        case(alu_op)
            ALU_ADD:result = a + b;
            ALU_SUB:result = a - b;
            ALU_AND:result = a & b;
            ALU_OR:result = a | b;
            default:result = 32'b0;
        endcase
    end

    assign zero = (result == 32'b0);

endmodule

`default_nettype wire
