    .text
    .globl main

# RISC-V single-cycle CPU full-program test.
# Only the 10 required instructions are used:
# add, sub, and, or, addi, lw, sw, beq, bne, jal.
# Code area: 0x000-0x0FF. Data area: 0x100-0x3FF.
# The last instruction must be jal x0, 0 (0x0000006f).

main:
    addi x5, x0, 5          # x5 = 5
    addi x6, x0, 7          # x6 = 7
    addi x7, x0, -1         # x7 = 0xFFFFFFFF
    addi x8, x0, 0x100      # x8 = data base
    addi x9, x0, 0x2a       # x9 = 42
    addi x18, x0, -2        # x18 = -2

    # R-type: positive and negative operands/results.
    add x10, x5, x6         # 5 + 7 = 12
    sub x11, x5, x6         # 5 - 7 = -2
    and x12, x5, x6         # 5 & 7 = 5
    or  x13, x5, x6         # 5 | 7 = 7
    add x14, x7, x5         # -1 + 5 = 4
    sub x15, x7, x5         # -1 - 5 = -6
    and x16, x7, x5         # 0xFFFFFFFF & 5 = 5
    or  x17, x7, x5         # 0xFFFFFFFF | 5 = 0xFFFFFFFF

    # Store then load: DMEM[0x100] = 42, DMEM[0x104] = -2.
    sw  x9, 0(x8)
    lw  x19, 0(x8)          # x19 = 42
    sw  x18, 4(x8)
    lw  x20, 4(x8)          # x20 = -2

    # beq taken: skip the sentinel, so x21 stays 0.
    beq x5, x5, beq_taken
    addi x21, x0, 99
beq_taken:

    # beq not taken: execute the sentinel, so x22 = 99.
    beq x5, x6, beq_not_taken_skip
    addi x22, x0, 99
beq_not_taken_skip:

    # bne taken: skip the sentinel, so x23 stays 0.
    bne x5, x6, bne_taken
    addi x23, x0, 99
bne_taken:

    # bne not taken: execute the sentinel, so x24 = 99.
    bne x5, x5, bne_not_taken_skip
    addi x24, x0, 99
bne_not_taken_skip:

    # jal forward: x1 = PC + 4, skip the sentinel, so x26 stays 0.
    jal x1, jal_target
    addi x26, x0, 99
jal_target:

    # Extra sign coverage: add negative result, sub positive result, and negative result.
    add x27, x7, x7         # -1 + -1 = -2
    sub x28, x6, x5         # 7 - 5 = 2
    and x29, x7, x18        # 0xFFFFFFFF & 0xFFFFFFFE = 0xFFFFFFFE

    # Writing x0 must be ignored; reading x0 must return 0.
    addi x0, x0, 1
    addi x25, x0, 0         # x25 = 0

    # Stop: self-loop. Machine code must be 0000006f.
    jal x0, 0
