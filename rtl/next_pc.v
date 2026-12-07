//-----------------------------------------------------------------------------
// rtl/next_pc.v
// RISC-V single-cycle CPU - compile-only interface skeleton (interface v1.0)
// Owner: 4
// TODO(4): implement PC+4, branch target, jal target and the next-PC mux.
//-----------------------------------------------------------------------------
`default_nettype none

module next_pc (
    input  wire [31:0] pc,
    input  wire [31:0] imm,
    input  wire        zero,
    input  wire        branch,
    input  wire        branch_ne,
    input  wire        jump,
    output wire [31:0] pc_plus4,
    output wire [31:0] pc_next
);

    // Safe placeholder outputs.
    // TODO(4):
    //   wire branch_taken = branch && (branch_ne ? ~zero : zero);
    //   assign pc_plus4 = pc + 32'd4;
    //   assign pc_next  = (jump || branch_taken) ? (pc + imm) : pc_plus4;
    assign pc_plus4 = 32'b0;
    assign pc_next  = 32'b0;

endmodule

`default_nettype wire
