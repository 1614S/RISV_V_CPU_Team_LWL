# Optional MMIO output register smoke program
# 0x400 is outside the 1 KiB DMEM window (0x000..0x3FF).
#
#   0x00  addi x5, x0, 0x400   # MMIO address
#   0x04  addi x6, x0, 0x2A    # value to output
#   0x08  sw   x6, 0(x5)       # write MMIO_OUT = 0x2A
#   0x0C  jal  x0, 0           # halt
#
# Expected: x5=0x400, x6=0x2A, MMIO_OUT=0x2A, final PC=0x0C, illegal=0.
# Machine code (program/smoke_mmio.hex):
#   40000293
#   02A00313
#   0062A023
#   0000006F
