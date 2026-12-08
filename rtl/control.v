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

    localparam [2:0] ALU_ADD = 3'b000, ALU_SUB = 3'b001,
                     ALU_AND = 3'b010, ALU_OR  = 3'b011;
    localparam [1:0] IMM_I = 2'b00, IMM_S = 2'b01,
                     IMM_B = 2'b10, IMM_J = 2'b11;
    localparam [1:0] WB_ALU = 2'b00, WB_MEM = 2'b01,
                     WB_PC4 = 2'b10, WB_ZERO = 2'b11;

    wire [6:0] opcode = instr[6:0];
    wire [2:0] funct3 = instr[14:12];
    wire [6:0] funct7 = instr[31:25];

    always @(*) begin
        // 安全默认值
        alu_op    = ALU_ADD;
        alu_a_sel = 1'b0;
        alu_b_sel = 1'b0;
        imm_sel   = IMM_I;
        reg_write = 1'b0;
        wb_sel    = WB_ALU;
        mem_read  = 1'b0;
        mem_write = 1'b0;
        branch    = 1'b0;
        branch_ne = 1'b0;
        jump      = 1'b0;
        illegal   = 1'b0;

        case (opcode)
            7'b0110011: begin // R 型
                reg_write = 1'b1;
                wb_sel    = WB_ALU;
                case ({funct7, funct3})
                    10'b0000000_000: alu_op = ALU_ADD;
                    10'b0100000_000: alu_op = ALU_SUB;
                    10'b0000000_111: alu_op = ALU_AND;
                    10'b0000000_110: alu_op = ALU_OR;
                    default: illegal = 1'b1;
                endcase
            end

            7'b0010011: begin // addi
                if (funct3 == 3'b000) begin
                    reg_write = 1'b1;
                    alu_op    = ALU_ADD;
                    alu_b_sel = 1'b1;
                    imm_sel   = IMM_I;
                end else illegal = 1'b1;
            end

            7'b0000011: begin // lw
                if (funct3 == 3'b010) begin
                    reg_write = 1'b1;
                    alu_op    = ALU_ADD;
                    alu_b_sel = 1'b1;
                    imm_sel   = IMM_I;
                    mem_read  = 1'b1;
                    wb_sel    = WB_MEM;
                end else illegal = 1'b1;
            end

            7'b0100011: begin // sw
                if (funct3 == 3'b010) begin
                    alu_op    = ALU_ADD;
                    alu_b_sel = 1'b1;
                    imm_sel   = IMM_S;
                    mem_write = 1'b1;
                end else illegal = 1'b1;
            end

            7'b1100011: begin // beq / bne
                alu_op  = ALU_SUB;
                imm_sel = IMM_B;
                case (funct3)
                    3'b000: begin branch = 1'b1; branch_ne = 1'b0; end
                    3'b001: begin branch = 1'b1; branch_ne = 1'b1; end
                    default: illegal = 1'b1;
                endcase
            end

            7'b1101111: begin // jal
                reg_write = 1'b1;
                wb_sel    = WB_PC4;
                imm_sel   = IMM_J;
                jump      = 1'b1;
            end

            default: illegal = 1'b1;
        endcase

        // 非法指令：清掉所有写使能和跳转
        if (illegal) begin
            reg_write = 1'b0;
            mem_read  = 1'b0;
            mem_write = 1'b0;
            branch    = 1'b0;
            branch_ne = 1'b0;
            jump      = 1'b0;
        end
    end

endmodule

`default_nettype wire
