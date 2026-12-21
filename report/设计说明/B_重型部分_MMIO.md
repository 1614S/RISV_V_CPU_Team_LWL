# B 的重型部分（可选）：MMIO 输出寄存器与综合报告

> 这是可选扩展，不是 v1.0 必须项。当前已加入最小外部 MMIO 方案：
> **只新增 1 个 32 位输出 `mmio_out[31:0]`，原有 5 个 CPU 顶层端口不变。**
> 详细接口见 `docs/MMIO输出寄存器_扩展说明.md`。

## 1. 已完成的最小实现

### 1.1 端口变化

```text
v1.0: clk, rst, pc[31:0], instr[31:0], illegal
v1.1: clk, rst, pc[31:0], instr[31:0], illegal, mmio_out[31:0]
```

- 原有 5 个端口：名字、方向、位宽都不改；
- 新增：**1 个 32 位输出**；
- 不新增输入端口。

### 1.2 MMIO 地址与行为

- 地址：`0x0000_0400`；
- 普通 DMEM 范围：`0x0000_0000–0x0000_03FF`，`0x400` 位于 DMEM 之外；
- 执行 `sw` 且地址为 `0x400` 时，在时钟上升沿把 `rs2_data` 存入 32 位输出寄存器；
- `rst` 为高时同步清零；
- 当前为 write-only；`lw` 从 `0x400` 读不返回该寄存器。

### 1.3 新增/修改文件

```text
rtl/mmio.v                        新增
rtl/cpu.v                         修改：mmio_out 端口 + u_mmio 实例
sim/tb_mmio.v                     新增：MMIO 单元测试
sim/tb_cpu_mmio.v                 新增：整机 MMIO 定向测试
sim/tb_cpu.v                      修改：连接 mmio_out
sim/tb_cpu_mem_branch.v           修改：连接 mmio_out
program/smoke_mmio.hex            新增：4 条指令的 MMIO 程序
program/smoke_mmio.asm            新增：配套汇编说明
docs/MMIO输出寄存器_扩展说明.md   新增：接口扩展说明
```

**不改：** `rtl/dmem.v`、`rtl/control.v`、`rtl/alu.v`、`sim/exp_*.vh`、`program/test_program.*`、`program/expected_results.md`。

### 1.4 测试程序

```text
0x00  40000293  addi x5, x0, 0x400
0x04  02A00313  addi x6, x0, 0x2A
0x08  0062A023  sw   x6, 0(x5)
0x0C  0000006F  jal  x0, 0
```

预期：

```text
x5 = 0x400
x6 = 0x2A
mmio_out = 0x2A
PC = 0x0C
illegal = 0
```

## 2. 运行测试（在仓库根目录）

```powershell
# MMIO 单元测试
xvlog rtl/mmio.v sim/tb_mmio.v
xelab -debug typical tb_mmio -s tb_mmio_sim
xsim tb_mmio_sim -runall

# CPU + MMIO 定向测试
xvlog rtl/*.v sim/tb_cpu_mmio.v
xelab -debug typical tb_cpu_mmio -s tb_cpu_mmio_sim
xsim tb_cpu_mmio_sim -runall
```

两条都应打印 `RESULT: PASS`。

**实际运行结果（Vivado 2026.1 GUI，2026-12-21）：**

| 测试 | 结果 | 结束时间 |
|---|---|---:|
| `tb_mmio` | `RESULT: PASS` | 240 ns |
| `tb_cpu_mmio` | `RESULT: PASS` | 120 ns |

> 运行 `tb_cpu_mmio` 时若不先把 `program/smoke_mmio.hex` 放到 xsim 运行目录的 `program/` 下，会报 `File ... cannot be opened` 并超时；补上文件后重跑通过（见 `simulate.log`）。

> 普通 PowerShell 若提示 `xvlog` 不是内部或外部命令，是因为 Vivado 没加入 PATH；用 Vivado GUI 或 Vivado Tcl Console 运行。GUI 中把 `rtl/mmio.v` 加入 Design Sources，把 `sim/tb_mmio.v`、`sim/tb_cpu_mmio.v` 加入 Simulation Sources，并将对应文件设为 simulation top；运行 `tb_cpu_mmio` 前把 `program/smoke_mmio.hex` 复制到 xsim 运行目录的 `program/` 下。

还需要重新跑原有 6 套整机配置/单元 TB，确认新增端口不影响 v1.0 回归。特别是：

```text
tb_cpu + 默认 v1.0
tb_cpu + PROG_FULL56
tb_cpu + PROG_ADV
tb_cpu + PROG_ADDI / PROG_SWLW / PROG_BRANCH
tb_cpu_mem_branch
```

> 原有 6 套整机配置和单元 TB 的回归结果仍需重跑后回填；本文件不预先声称它们已通过。

## 3. 综合面积/时序报告

### 3.1 约束

```text
constraints/cpu_50MHz.xdc
```

```tcl
create_clock -period 20.000 -name clk [get_ports clk]
```

- 目标：50 MHz / 20 ns；
- 与 `tb_cpu.v` 的 20ns 行为仿真时钟一致；
- 若项目目标频率不同，修改 `-period`；
- 顶层为 `cpu`；项目 part 若沿用 `project_11`，为 `xc7z010iclg225-1L`。

### 3.2 Vivado 步骤

```tcl
add_files -fileset constrs_1 -norecurse constraints/cpu_50MHz.xdc
launch_runs synth_1
wait_on_run synth_1
open_run synth_1

report_utilization -hierarchical -file report/synth/utilization.rpt
report_timing_summary -max_paths 10 -file report/synth/timing_summary.rpt
report_timing -max_paths 5 -file report/synth/timing_paths.rpt
report_clock_utilization -file report/synth/clock_utilization.rpt
```

报告中需填写：

| 项目 | 结果 |
|---|---|
| 目标频率 / 周期 | 50 MHz / 20 ns |
| LUT / FF / BRAM / IO | 待运行回填 |
| WNS / TNS | 待运行回填 |
| 关键路径 | 待运行回填 |
| 是否通过 50 MHz | 待运行回填 |

注意：这是**综合后时序估算**；如需路由后的最终时序，再运行 `impl_1`。

### 3.3 综合前必须处理 `$readmemh` 路径

综合时 `imem.v` 中的：

```verilog
$readmemh("program/test_program.hex", ...)
```

可能报：

```text
[Synth 8-4445] could not open $readmem data file 'program/test_program.hex'
```

综合前把 `program/test_program.hex` 放到 Vivado 能找到的目录，或临时使用绝对路径；**不要把机器绝对路径提交到仓库**。若该警告存在，综合出的 IMEM 可能为全 0，报告需说明。

## 4. 如果只做综合、不做 MMIO

综合报告本身**不需要改 CPU 端口**，只需要：

```text
constraints/cpu_50MHz.xdc
report/synth/*.rpt
```

MMIO 是可选扩展；如果时间紧，优先做综合报告，不影响 v1.0 主交付。
