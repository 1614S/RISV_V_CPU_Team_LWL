//-----------------------------------------------------------------------------
// rtl/regfile.v
// RISC-V single-cycle CPU - compile-only interface skeleton (interface v1.0)
// Owner: B
// TODO(B): implement 32 x 32-bit registers, two reads, one write, x0 hardwired
//          to zero, and the active-high synchronous reset.
//-----------------------------------------------------------------------------
`default_nettype none

module regfile (
    input  wire        clk,
    input  wire        rst,
    input  wire [4:0]  rs1_addr,
    input  wire [4:0]  rs2_addr,
    output wire [31:0] rs1_data,
    output wire [31:0] rs2_data,
    input  wire        we,
    input  wire [4:0]  rd_addr,
    input  wire [31:0] rd_data
);

    // Fixed array name: tb_cpu observes dut.u_regfile.regs[i].
    // TODO(B): reset/write/read logic goes here.
    reg [31:0] regs [0:31];

    // Safe placeholder outputs.
    assign rs1_data = 32'b0;
    assign rs2_data = 32'b0;

endmodule

`default_nettype wire
