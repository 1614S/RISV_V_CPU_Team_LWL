//-----------------------------------------------------------------------------
// rtl/immgen.v
// RISC-V single-cycle CPU - compile-only interface skeleton (interface v1.0)
// Owner: C
// TODO(C): implement I/S/B/J extraction, concatenation and sign extension.
//-----------------------------------------------------------------------------
`default_nettype none

module immgen (
    input  wire [31:0] instr,
    input  wire [1:0]  imm_sel,
    output reg  [31:0] imm
);

    // Safe placeholder: keeps the top level compilable and X-free.
    // TODO(C): implement the imm_sel mux and the four bit-slices.
    always @(*) begin
        imm = 32'b0;
    end

endmodule

`default_nettype wire
