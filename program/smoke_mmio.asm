# Optional MMIO output register smoke program
# 0x400 is outside the 1 KiB DMEM window (0x000..0x3FF).
#
#   0x00  addi x5, x0, 0x400   # MMIO address
#   0x04  addi x6, x0, 0x2A    # value to output
#   0x08  addi x7, x0, 0x100   # normal DMEM sentinel address
#   0x0C  addi x8, x0, 0x55    # sentinel value
#   0x10  sw   x8, 0(x7)       # DMEM[0x100] = 0x55
#   0x14  sw   x6, 0(x5)       # write MMIO_OUT = 0x2A; must not write DMEM
#   0x18  lw   x9, 0(x5)       # lw 0x400 -> 0 (MMIO is write-only)
#   0x1C  lw   x10, 0(x7)      # read DMEM[0x100] -> 0x55
#   0x20  jal  x0, 0           # halt
#
# Expected: x5=0x400, x6=0x2A, x7=0x100, x8=0x55, x9=0, x10=0x55,
#           MMIO_OUT=0x2A, final PC=0x20, illegal=0,
#           DMEM[0x100]=0x55 and every other DMEM word stays 0.

addi x5, x0, 0x400
addi x6, x0, 0x2A
addi x7, x0, 0x100
addi x8, x0, 0x55
sw   x8, 0(x7)
sw   x6, 0(x5)
lw   x9, 0(x5)
lw   x10, 0(x7)
jal  x0, 0
