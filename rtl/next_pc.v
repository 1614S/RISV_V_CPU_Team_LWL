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

    wire branch_taken;
    assign branch_taken = branch && (branch_ne ? ~zero : zero);

    assign pc_plus4 = pc + 32'd4;
    assign pc_next = (jump || branch_taken) ? (pc + imm) : pc_plus4;

endmodule
`default_nettype wire
