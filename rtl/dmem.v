//-----------------------------------------------------------------------------
// rtl/dmem.v
// RISC-V single-cycle CPU - compile-only interface skeleton (interface v1.0)
// Owner: D
// TODO(D): implement the 256 x 32-bit data memory, byte-to-word address
//          translation, asynchronous read, synchronous write, and range/alignment
//          handling.
//-----------------------------------------------------------------------------
`default_nettype none

module dmem (
    input  wire        clk,
    input  wire        re,
    input  wire        we,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    output wire [31:0] rdata
);

    // Fixed array name: tb_cpu observes dut.u_dmem.mem[i].
    // TODO(D): implement the memory read/write behavior.
    reg [31:0] mem [0:255];

    // Safe placeholder output.
    assign rdata = 32'b0;

endmodule

`default_nettype wire
