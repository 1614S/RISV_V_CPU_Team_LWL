//-----------------------------------------------------------------------------
// rtl/cpu.v
// RISC-V single-cycle CPU - interface v1.0 + optional MMIO extension (v1.1 draft)
// Owner: 5
// This top level is intentionally structural only.  #6 must submit wiring
// changes as a patch + tb_cpu_mem_branch.v; #5 is the only writer of cpu.v.
//-----------------------------------------------------------------------------
`default_nettype none

module cpu (
    input  wire        clk,
    input  wire        rst,
    output wire [31:0] pc,
    output wire [31:0] instr,
    output wire        illegal,
    output wire [31:0] mmio_out   // optional MMIO output register (v1.1 extension)
);

    // Internal nets (pc/instr/illegal are the output ports declared above).
    wire [31:0] pc_next;
    wire [31:0] pc_plus4;
    wire [31:0] rs1_data;
    wire [31:0] rs2_data;
    wire [31:0] imm;
    wire [31:0] alu_a;
    wire [31:0] alu_b;
    wire [31:0] alu_result;
    wire        alu_zero;
    wire [31:0] mem_rdata;
    wire [31:0] wb_data;
    wire [4:0]  rs1_addr;
    wire [4:0]  rs2_addr;
    wire [4:0]  rd_addr;

    wire [2:0]  alu_op;
    wire        alu_a_sel;
    wire        alu_b_sel;
    wire [1:0]  imm_sel;
    wire        reg_write;
    wire [1:0]  wb_sel;
    wire        mem_read;
    wire        mem_write;
    wire        branch;
    wire        branch_ne;
    wire        jump;

    assign rs1_addr = instr[19:15];
    assign rs2_addr = instr[24:20];
    assign rd_addr  = instr[11:7];

    pc u_pc (
        .clk     (clk),
        .rst     (rst),
        .pc_next (pc_next),
        .pc      (pc)
    );

    next_pc u_next_pc (
        .pc        (pc),
        .imm       (imm),
        .zero      (alu_zero),
        .branch    (branch),
        .branch_ne (branch_ne),
        .jump      (jump),
        .pc_plus4  (pc_plus4),
        .pc_next   (pc_next)
    );

    imem u_imem (
        .addr  (pc),
        .instr (instr)
    );

    control u_control (
        .instr     (instr),
        .alu_op    (alu_op),
        .alu_a_sel (alu_a_sel),
        .alu_b_sel (alu_b_sel),
        .imm_sel   (imm_sel),
        .reg_write (reg_write),
        .wb_sel    (wb_sel),
        .mem_read  (mem_read),
        .mem_write (mem_write),
        .branch    (branch),
        .branch_ne (branch_ne),
        .jump      (jump),
        .illegal   (illegal)
    );

    regfile u_regfile (
        .clk      (clk),
        .rst      (rst),
        .rs1_addr (rs1_addr),
        .rs2_addr (rs2_addr),
        .rs1_data (rs1_data),
        .rs2_data (rs2_data),
        .we       (reg_write),
        .rd_addr  (rd_addr),
        .rd_data  (wb_data)
    );

    immgen u_immgen (
        .instr   (instr),
        .imm_sel (imm_sel),
        .imm     (imm)
    );

    opmux u_opmux (
        .rs1_data (rs1_data),
        .rs2_data (rs2_data),
        .pc       (pc),
        .imm      (imm),
        .alu_a_sel (alu_a_sel),
        .alu_b_sel (alu_b_sel),
        .alu_a    (alu_a),
        .alu_b    (alu_b)
    );

    alu u_alu (
        .a      (alu_a),
        .b      (alu_b),
        .alu_op (alu_op),
        .result (alu_result),
        .zero   (alu_zero)
    );

    dmem u_dmem (
        .clk   (clk),
        .re    (mem_read),
        .we    (mem_write),
        .addr  (alu_result),
        .wdata (rs2_data),
        .rdata (mem_rdata)
    );

    // Optional MMIO extension: a store to 0x400 updates the output register.
    // 0x400 is outside the 1 KiB DMEM window, so u_dmem ignores this write.
    mmio u_mmio (
        .clk   (clk),
        .rst   (rst),
        .we    (mem_write),
        .addr  (alu_result),
        .wdata (rs2_data),
        .out   (mmio_out)
    );

    wbmux u_wbmux (
        .alu_result (alu_result),
        .mem_rdata  (mem_rdata),
        .pc_plus4   (pc_plus4),
        .wb_sel     (wb_sel),
        .wb_data    (wb_data)
    );

endmodule

`default_nettype wire
