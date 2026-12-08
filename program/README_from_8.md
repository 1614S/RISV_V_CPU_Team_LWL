# 全程序测试向量说明

版本：v1.0（2026-12-08）

## 1. 文件

| 文件 | 用途 |
|---|---|
| `test_program.asm` | 汇编源程序，只使用 10 条必做指令 |
| `test_program.hex` | IMEM 装载文件，每行一个 8 位十六进制指令字 |
| `expected_results.md` | 逐指令控制信号、关键中间值、最终寄存器/DMEM/PC |
| `coverage_matrix.md` | 10 条指令和分支/访存/x0/停机覆盖矩阵 |

生成脚本：`tools/build_test_program.py`，只依赖 Python 标准库。

## 2. 接入方式

IMEM 默认参数：

```verilog
parameter INIT_FILE = "program/test_program.hex"
```

Vivado 仿真工作目录设为工程根目录，保证相对路径能读到 `program/test_program.hex`。

HEX 约定：

- 每行一个 32 位指令字，8 位十六进制，不带 `0x`、不带注释；
- 第 1 行对应地址 `0x00000000`，之后每条指令加 4；
- 最后一行必须是 `0000006f`（`jal x0, 0`）；
- 本程序共 34 行，最后一条位于 `0x00000084`。

## 3. 预期结果摘要

| 项目 | 期望 |
|---|---|
| 最终 PC | `0x00000084` |
| 最终 instr | `0000006f` |
| `illegal` | 全程 0 |
| 动态执行指令数 | 31 |
| 关键寄存器 | `x1=0x6C`、`x21=0`、`x22=99`、`x23=0`、`x24=99`、`x25=0`、`x26=0`、`x27=-2`、`x28=2`、`x29=-2` |
| x0 写测试 | `x0=0`；若观察 `dut.u_regfile.regs[0]`，也必须仍为 0 |
| 关键 DMEM | `DMEM[0x100]=42`、`DMEM[0x104]=-2` |
| 建议 `MAX_CYCLES` | ≥ 64 |

完整寄存器表和逐指令控制信号见 `expected_results.md`。

## 4. 重新生成

```powershell
python tools/build_test_program.py
```

脚本会重新生成 `test_program.hex`、`expected_results.md` 和 `coverage_matrix.md`，并打印最终非零寄存器/DMEM，便于快速核对。

## 5. 注意

- 本程序没有 `.data` 段：DMEM 没有初始化文件，数据全部由 `addi`/`sw` 在运行时写入。
- 只使用 `add/sub/and/or/addi/lw/sw/beq/bne/jal`，没有伪指令，也不依赖压缩指令。
- 预期表由独立 ISA 参考模型生成，不能拿 DUT 输出反填；验证组需要用另一套方法复算。
- `jal` 负偏移、非法指令、未对齐/越界访存属于定向 TB 的覆盖项，不在本全程序里硬塞。
