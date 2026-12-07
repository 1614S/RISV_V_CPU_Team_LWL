//-----------------------------------------------------------------------------
// rtl/imem.v
// RISC-V single-cycle CPU - compile-only interface skeleton (interface v1.0)
// Owner: 1
// TODO(1): implement the asynchronous instruction read and $readmemh loading.
//-----------------------------------------------------------------------------
`default_nettype none

module imem #(
    parameter INIT_FILE = "program/test_program.hex"
) (
    input  wire [31:0] addr,
    output wire [31:0] instr
);

    // Fixed array name for unit-test observation.
    // TODO(1): initialise/load the memory and implement the asynchronous read.
    reg [31:0] mem [0:255];

    // Safe placeholder output.
    assign instr = 32'b0;

endmodule

`default_nettype wire
