`default_nettype none

// -----------------------------------------------------------------------------
// mmio.v -- optional memory-mapped output register (MMIO extension, v1.1)
//
// Address 0x0000_0400 is outside the 1 KiB DMEM window (0x0000_0000..0x0000_03FF),
// so it does not collide with the normal lw/sw data memory.  A store to this
// address captures wdata into out; the DMEM's own range check ignores it.
//
// This register is write-only: reading 0x400 through lw returns whatever the
// normal dmem read path returns (currently 0).  There is no extra CPU input port.
// -----------------------------------------------------------------------------
module mmio (
    input  wire        clk,
    input  wire        rst,
    input  wire        we,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    output reg  [31:0] out
);

    localparam [31:0] MMIO_ADDR = 32'h0000_0400;

    always @(posedge clk) begin
        if (rst)
            out <= 32'b0;
        else if (we && addr == MMIO_ADDR)
            out <= wdata;
    end

endmodule

`default_nettype wire
