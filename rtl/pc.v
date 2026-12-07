//-----------------------------------------------------------------------------
// rtl/pc.v
// RISC-V single-cycle CPU - compile-only interface skeleton (interface v1.0)
// Owner: 1
// TODO(1): keep the active-high synchronous reset; verify PC update timing.
//-----------------------------------------------------------------------------
`default_nettype none

module pc (
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] pc_next,
    output reg  [31:0] pc
);

    // Minimal register behavior; the real next-PC logic belongs to next_pc.v.
    always @(posedge clk) begin
        if (rst) begin
            pc <= 32'h0000_0000;
        end else begin
            pc <= pc_next;
        end
    end

endmodule

`default_nettype wire
