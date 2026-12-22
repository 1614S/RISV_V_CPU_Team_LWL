# RTL 模块说明

本目录是 RISC-V 单周期 CPU 的 Verilog-2001 实现，按 **接口 v1.0 必做基线**（10 条指令、单周期、哈佛结构）组织，并包含 **可选 v1.1 MMIO 扩展**（`mmio.v`，新增 `mmio_out` 输出端口）。

## 模块与负责人

| 文件 | 负责人 | 说明 |
|---|---|---|
| `alu.v` | A | 算术逻辑单元 |
| `regfile.v` | B | 32×32 寄存器堆（x0 恒 0） |
| `immgen.v` | C | I/S/B/J 型立即数生成 |
| `dmem.v` | D | 256×32 数据存储器（异步读、同步写） |
| `opmux.v`、`wbmux.v` | E | ALU 操作数选择、写回选择 |
| `pc.v`、`imem.v` | 1 | PC 与 256×32 指令存储器 |
| `control.v` | 2（3 提供访存/控制流补丁） | 指令译码与控制信号 |
| `next_pc.v` | 4 | 下一 PC（顺序/分支/跳转） |
| `cpu.v` | 5（6 提供访存/分支/jal 接线补丁） | 结构顶层；当前含可选 `mmio_out` 端口 |
| `mmio.v` | 5（可选扩展） | MMIO 输出寄存器：`sw` 地址 `0x400` 捕获 `rs2_data`，同步复位清零，只写不读 |

## 接口口径

- **v1.0 必做基线**：10 条指令，`cpu` 顶层原 5 个端口为 `clk`、`rst`、`pc`、`instr`、`illegal`；
- **可选 v1.1 MMIO 扩展**：只在 `cpu` 增加 1 个 32 位输出 `mmio_out`，见 `docs/MMIO输出寄存器_扩展说明.md`，不改变 v1.0 必做指令语义；
- `cpu.v` 是唯一写入者为 #5；验证组不改 RTL，只做复核与回归。

## 编译与验证

- `xvlog` 编译 `rtl/*.v`，`cpu` 为顶层时 `mmio_out` 是当前主分支的 6 个端口之一；
- 回归：在仓库根目录运行 `powershell -ExecutionPolicy Bypass -File sim\run_all.ps1`；
- 单元 TB 与 MMIO TB 说明见 `sim/README.md`；
- 本次接口变更记录见 `docs/MMIO输出寄存器_扩展说明.md`、`report/仿真结果/覆盖矩阵.md` §8 和 `report/仿真结果/MMIO验证收口_2026-12-22.md`。
