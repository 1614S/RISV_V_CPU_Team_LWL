//-----------------------------------------------------------------------------
// rtl/control.v
// RISC-V single-cycle CPU - compile-only interface skeleton (interface v1.0)
// Owner: 2
// TODO(2): implement the unified decoder; #3 supplies the lw/sw/beq/bne/jal
//          case arms and tb_control_mem.v.  Only #2 merges this file.
//-----------------------------------------------------------------------------
`default_nettype none

module control (
    input  wire [31:0] instr,
    output reg  [2:0]  alu_op,
    output reg         alu_a_sel,
    output reg         alu_b_sel,
    output reg  [1:0]  imm_sel,
    output reg         reg_write,
    output reg  [1:0]  wb_sel,
    output reg         mem_read,
    output reg         mem_write,
    output reg         branch,
    output reg         branch_ne,
    output reg         jump,
    output reg         illegal
);

    // Safe defaults: no register/memory writes, no branch/jump.
    // TODO(2): add the instruction decode case statement.
    always @(*) begin
        alu_op    = 3'b000;
        alu_a_sel = 1'b0;
        alu_b_sel = 1'b0;
        imm_sel   = 2'b00;
        reg_write = 1'b0;
        wb_sel    = 2'b00;
        mem_read  = 1'b0;
        mem_write = 1'b0;
        branch    = 1'b0;
        branch_ne = 1'b0;
        jump      = 1'b0;
        illegal   = 1'b0;
    end

endmodule

`default_nettype wire
