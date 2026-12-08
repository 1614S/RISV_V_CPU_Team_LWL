// rtl/immgen.v
// RISC-V single-cycle CPU
// Owner: C

`default_nettype none

module immgen (
    input  wire [31:0] instr,
    input  wire [1:0]  imm_sel,
    output reg  [31:0] imm
);

    wire [31:0] imm_i;
    wire [31:0] imm_s;
    wire [31:0] imm_b;
    wire [31:0] imm_j;

    // I型：addi、lw
    assign imm_i = {{20{instr[31]}}, instr[31:20]};

    // S型：sw
    assign imm_s = {{20{instr[31]}}, instr[31:25], instr[11:7]};

    // B型：beq、bne
    assign imm_b = {{19{instr[31]}}, instr[31], instr[7],
                    instr[30:25], instr[11:8], 1'b0};

    // J型：jal
    assign imm_j = {{11{instr[31]}}, instr[31],
                    instr[19:12], instr[20],
                    instr[30:21], 1'b0};

    // 根据 imm_sel 选择立即数类型
    always @(*) begin
        case (imm_sel)
            2'b00: imm = imm_i;
            2'b01: imm = imm_s;
            2'b10: imm = imm_b;
            2'b11: imm = imm_j;
            default: imm = 32'b0;
        endcase
    end

endmodule

`default_nettype wire
