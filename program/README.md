# 全程序测试向量说明

版本：v1.0（2026-12-08）

## 1. 文件

| 文件 | 用途 |
|---|---|
| `test_program.asm` | 全程序汇编源，只使用 10 条必做指令 |
| `test_program.hex` | 全程序 IMEM 装载文件，每行一个 8 位十六进制指令字 |
| `expected_results.md` | 全程序逐指令控制信号、关键中间值、最终寄存器/DMEM/PC |
| `coverage_matrix.md` | 全程序 10 条指令和分支/访存/x0/停机覆盖矩阵 |
| `smoke_addi.hex` | addi 冒烟程序，3 steps，final PC=`0x08` |
| `smoke_swlw.hex` | sw/lw 冒烟程序，5 steps，final PC=`0x10` |
| `smoke_branch.hex` | 分支/jal 冒烟程序，7 steps，final PC=`0x20` |
| `smoke_mmio.asm` / `smoke_mmio.hex` | 可选 MMIO 扩展冒烟程序（9 条静态 / 8 条动态 + 停机），final PC=`0x20`；检查 `sw 0x400`、`lw 0x400` 和 DMEM 侧效应 |
| `tb_cpu_mem_branch.hex` | #6 定向联调程序，17 steps，final PC=`0x4C` |
| `full56.hex` | 第二套全程序（验证组），57 steps，final PC=`0x80` |
| `adversarial.hex` | 对抗性用例（验证组），23 steps，final PC=`0x64` |

`tools/build_test_program.py` 只生成/重生成全程序三件套（`test_program.hex`、`expected_results.md`、`coverage_matrix.md`），只依赖 Python 标准库。`smoke_*.hex` 由 `tools/ref_model.py` 按内置冒烟用例重生成并核对；可选扩展的 `smoke_mmio.asm/.hex` 由 `ref_model/riscv_ref.py asm` 生成（并可用 `run`/`compare` 复核）。`tb_cpu_mem_branch.hex` 是 #6 定向 TB 的配套程序，不由前两个脚本生成。`full56.hex`、`adversarial.hex` 由验证组提供，配套期望向量 `sim/exp_full56.vh`、`sim/exp_adversarial.vh`。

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
# 全程序三件套
python tools/build_test_program.py

# 冒烟程序 HEX、sim/exp_*.vh 与核对
python tools/ref_model.py
```

`build_test_program.py` 会重新生成 `test_program.hex`、`expected_results.md` 和 `coverage_matrix.md`，并打印最终非零寄存器/DMEM，便于快速核对。`ref_model.py` 会重生成并核对 `smoke_*.hex` 和 `sim/exp_*.vh`；不要把 `smoke_*.hex` 或 `sim/exp_*.vh` 当作手写文件改。

验证组的两套程序（`full56.hex`、`adversarial.hex`）期望向量由 `ref_model/gen_exp_vh.py` 生成：

```powershell
python ref_model\gen_exp_vh.py program\full56.hex -o sim\exp_full56.vh --title "full56.hex v1.0"
python ref_model\gen_exp_vh.py program\adversarial.hex -o sim\exp_adversarial.vh --title "adversarial.hex v1.0"
```

## 5. 注意

- 本程序没有 `.data` 段：DMEM 没有初始化文件，数据全部由 `addi`/`sw` 在运行时写入。
- 只使用 `add/sub/and/or/addi/lw/sw/beq/bne/jal`，没有伪指令，也不依赖压缩指令。
- 预期表由独立 ISA 参考模型生成，不能拿 DUT 输出反填；验证组需要用另一套方法复算。
- `jal` 负偏移、非法指令、未对齐/越界访存属于定向 TB 的覆盖项，不在本全程序里硬塞。

## 6. 冒烟与定向程序清单

| HEX | 配套 TB / 配置 | 动态条数 | 终态 | 覆盖或用途 |
|---|---|---|---|---|
| `smoke_addi.hex` | `sim/tb_cpu.v` + `-d PROG_ADDI` | 3 | PC=`0x08` | addi 冒烟，配套 `sim/exp_addi.vh` |
| `smoke_swlw.hex` | `sim/tb_cpu.v` + `-d PROG_SWLW` | 5 | PC=`0x10` | sw/lw 冒烟，配套 `sim/exp_swlw.vh` |
| `smoke_branch.hex` | `sim/tb_cpu.v` + `-d PROG_BRANCH` | 7 | PC=`0x20` | 分支/jal 冒烟，配套 `sim/exp_branch.vh` |
| `tb_cpu_mem_branch.hex` | `sim/tb_cpu_mem_branch.v` | 17 | PC=`0x4C` | #6 定向：sw/lw、beq/bne 跳与不跳、jal 正/负偏移、停机 |
| `full56.hex` | `sim/tb_cpu.v` + `-d PROG_FULL56` | 57 | PC=`0x80` | 第二套全程序（验证组）：后向分支循环；配套 `sim/exp_full56.vh` |
| `smoke_mmio.hex` | `sim/tb_cpu_mmio.v` | 8 | PC=`0x20` | 可选 MMIO 扩展：`sw 0x400`、`lw 0x400`、DMEM 侧效应；`mmio_out=0x2A` |
| `adversarial.hex` | `sim/tb_cpu.v` + `-d PROG_ADV` | 23 | PC=`0x64` | 对抗用例（验证组）：x0、同址读写、未对齐/越界、jal 负偏移；其中 `sw/lw 0x400` 也进入 MMIO 第二层（`mmio_out=0x2A`）；配套 `sim/exp_adversarial.vh` |

这些辅助 HEX 不是 v1.0 全程序冻结三件套的一部分。修改辅助程序时，应同步对应 TB/`exp_*.vh` 并重跑相关测试；全程序 `test_program.hex`、`expected_results.md`、`coverage_matrix.md` 仍按 `report/设计说明/08_全程序测试与验证.md` 第 7 节变更规则处理。

## 7. DUT 验收状态

2026-12-15 #7 在 `sim/tb_cpu.v` 上实跑 `program/test_program.hex`：

- 结果：31 steps、0 error、PASS；
- 最终 PC：`0x00000084`；
- 全程 `illegal=0`；
- 关键终态：`x1=0x6C`、`DMEM[0x100]=42`、`DMEM[0x104]=-2`；
- 原始日志：`report/仿真结果/regression/full.log`；
- 关键波形：`report/仿真结果/waveforms/full.wdb`（配置 `full.wcfg`）。

其余五套配置（冒烟 ×3、`PROG_FULL56`、`PROG_ADV`）由验证组 `sim/run_all.ps1` 一并回归，结果见 `report/仿真结果/回归台账.md`。

至此 v1.0 全程序已由 DUT 实跑验证；后续若修改程序或接口，按第 7 节规则升 v1.1。
