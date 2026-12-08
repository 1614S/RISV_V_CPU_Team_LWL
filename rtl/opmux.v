//-----------------------------------------------------------------------------
// rtl/opmux.v
// RISC-V single-cycle CPU - ALU operand selectors (interface v1.0)
// Owner: E
//-----------------------------------------------------------------------------
`default_nettype none

module opmux (
    input  wire [31:0] rs1_data,
    input  wire [31:0] rs2_data,
    input  wire [31:0] pc,
    input  wire [31:0] imm,
    input  wire        alu_a_sel,
    input  wire        alu_b_sel,
    output wire [31:0] alu_a,
    output wire [31:0] alu_b
);

    assign alu_a = alu_a_sel ? pc  : rs1_data;
    assign alu_b = alu_b_sel ? imm : rs2_data;

endmodule

`default_nettype wire
