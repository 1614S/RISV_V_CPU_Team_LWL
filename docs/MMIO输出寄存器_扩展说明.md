# MMIO 输出寄存器扩展说明（可选，接口 v1.1 草案）

> 基于接口 v1.0，作为可选扩展；不改变已有的 10 条指令语义和 v1.0 全程序测试。
> 当前 main 的统一口径：**v1.0 必做基线（5 个 `cpu` 顶层端口、10 条指令） + 可选 v1.1 MMIO 扩展（`mmio_out`）**。
> v1.0 架构文档保持为必做基线；本文件定义可选扩展，二者并存，不互相替代。

## 1. 顶层端口

`cpu` 顶层从 5 个端口变成 6 个：**只新增一个 32 位输出，不新增输入。**

```verilog
module cpu (
    input  wire        clk,
    input  wire        rst,
    output wire [31:0] pc,
    output wire [31:0] instr,
    output wire        illegal,
    output wire [31:0] mmio_out   // 新增：MMIO 输出寄存器
);
```

其余 5 个端口的名字、方向、位宽都不变。

## 2. 地址与写行为

| 项目 | 值 |
|---|---|
| MMIO 地址 | `0x0000_0400` |
| 正常 DMEM 地址范围 | `0x0000_0000–0x0000_03FF`（256×32 bit = 1 KiB） |
| 写入条件 | `posedge clk` 且 `rst == 0` 且 `mem_write && alu_result == 0x400` |
| 写入值 | `rs2_data`（即 `sw` 的源寄存器值） |
| 复位 | 同步复位 `rst=1` 时清零 |
| 读回 | 写只读寄存器；`lw` 从 `0x400` 读不会返回该值（当前返回 0） |

- `0x400` 在 `dmem` 的 `in_range`（`addr[31:10] == 0`）之外，所以 `sw x?, 0x400(x?)` 不会写普通 DMEM，也不会和 `0x100/0x104` 等数据地址冲突；
- 只有 `sw` 会触发；普通 `addi` 等不改变输出；
- 没有新增输入端口，也没有新增 CPU 顶层读回端口。

## 3. 新增/修改文件

| 文件 | 动作 | 说明 |
|---|---|---|
| `rtl/mmio.v` | 新增 | `mmio` 模块；一个 32-bit 同步输出寄存器 |
| `rtl/cpu.v` | 修改 | 增加 `mmio_out[31:0]` 端口，例化 `mmio`；原 5 个端口不变 |
| `sim/tb_mmio.v` | 新增 | `mmio` 单元测试：复位、地址过滤、写入/更新/复位 |
| `sim/tb_cpu_mmio.v` | 新增 | 整机定向测试：写入 `0x400`、`lw 0x400` 返回 0、DMEM 侧效应，检查 `mmio_out=0x2A` |
| `sim/tb_cpu.v` | 修改 | DUT 端口连接 `mmio_out`（原有 6 套配置的检查逻辑不变） |
| `sim/tb_cpu_mem_branch.v` | 修改 | DUT 端口连接 `mmio_out`（原测试逻辑不变） |
| `program/smoke_mmio.hex/.asm` | 新增 | 9 条静态指令（8 条动态 + 停机）的 MMIO 冒烟与侧效应程序 |
| `docs/MMIO输出寄存器_扩展说明.md` | 新增 | 本文件 |
| `report/设计说明/B_重型部分_MMIO.md` | 新增 | 报告用说明、测试和综合步骤 |

`rtl/dmem.v`、`rtl/control.v`、`rtl/alu.v` 等其余模块不改。

## 4. 测试程序与预期

`program/smoke_mmio.hex`：

```asm
addi x5, x0, 0x400   # 0x00 MMIO address
addi x6, x0, 0x2A    # 0x04 value to output
addi x7, x0, 0x100   # 0x08 normal DMEM sentinel address
addi x8, x0, 0x55    # 0x0C sentinel value
sw   x8, 0(x7)       # 0x10 DMEM[0x100] = 0x55
sw   x6, 0(x5)       # 0x14 write MMIO_OUT = 0x2A; must not write DMEM
lw   x9, 0(x5)       # 0x18 lw 0x400 -> 0 (MMIO is write-only)
lw   x10, 0(x7)      # 0x1C read DMEM[0x100] -> 0x55
jal  x0, 0           # 0x20 halt
```

预期：

```text
x5        = 0x00000400
x6        = 0x0000002A
x7        = 0x00000100
x8        = 0x00000055
x9        = 0x00000000
x10       = 0x00000055
mmio_out  = 0x0000002A
PC        = 0x00000020
illegal   = 0
DMEM[0x100] = 0x00000055，其余 DMEM 字保持 0
```

`tb_cpu_mmio.v` 用 `program/smoke_mmio.hex`；`tb_mmio.v` 单独验证 MMIO 模块对 `0x100`、`0x400`、`0x404` 的地址过滤与复位行为。

## 5. 运行方式（仓库根目录，需 Vivado xsim）

```powershell
# 单元测试
xvlog rtl/mmio.v sim/tb_mmio.v
xelab -debug typical tb_mmio -s tb_mmio_sim
xsim tb_mmio_sim -runall

# 整机定向测试
xvlog rtl/*.v sim/tb_cpu_mmio.v
xelab -debug typical tb_cpu_mmio -s tb_cpu_mmio_sim
xsim tb_cpu_mmio_sim -runall
```

以上命令都期望 `RESULT: PASS`。原有 6 套整机配置和单元 TB 仍应继续跑，确认加端口没有影响 v1.0。

> 2026-12-22 在 Vivado 2018.3 命令行实测：`tb_mmio`、`tb_cpu_mmio` 均 PASS，并已纳入 `sim/run_all.ps1` 的 14 个单元 TB。

> 注意：普通 PowerShell 里如果没有把 Vivado 加入 PATH，会提示  
> `xvlog : The term 'xvlog' is not recognized`。这时用 Vivado GUI 运行更方便：  
> Add Sources 加入 `rtl/mmio.v`、`sim/tb_mmio.v`、`sim/tb_cpu_mmio.v`，在 Simulation Sources 里把 `tb_mmio.v` / `tb_cpu_mmio.v` 设为 top，再 Run Behavioral Simulation。  
> 或者在 Vivado Tcl Console 中使用 `add_files` / `set_property top ... [get_filesets sim_1]` / `launch_simulation`。  
> 切换到 `tb_cpu_mmio` 前，要把 `program/smoke_mmio.hex` 复制到 xsim 运行目录的 `program/` 下。

## 6. 兼容性与合并注意

- 当前 main 已合入本扩展，并采用“**v1.0 必做基线 + 可选 v1.1 MMIO 扩展**”的口径：v1.0 文档仍为必做契约，本文件是可选扩展说明，不把 v1.0 改写为新的必做要求；
- `cpu` 顶层当前有 6 个端口（新增 `mmio_out[31:0]`）；所有例化 `cpu` 的 TB/顶层需连接 `mmio_out`；
- 当前改动未修改原 v1.0 的 `exp_*.vh`、程序或 `program/expected_results.md`；
- 该寄存器是 write-only；若需要 `lw` 读回，需要另加 `mem_rdata` 的 MMIO 读选择逻辑，属于下一层扩展。

## 7. 综合报告

综合约束已放在：

```text
constraints/cpu_50MHz.xdc
```

综合报告应以 `cpu` 为顶层，按 50MHz/20ns 目标运行；综合后会多出 `mmio_out` 输出端口和 32 个触发器。详细的 Vivado 操作步骤见 `report/设计说明/B_重型部分_MMIO.md`。
