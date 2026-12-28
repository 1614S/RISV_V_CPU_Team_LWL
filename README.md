# RISV_V_CPU_Team_LWL

RISC-V 单周期 CPU 课程设计（10 条必做指令，单周期，Verilog-2001）。

> 当前 main 的口径：**v1.0 必做基线（10 条指令、5 个 `cpu` 顶层端口） + 可选 v1.1 MMIO 输出扩展（`mmio_out`）**。v1.0 架构文档保持为必做基线；MMIO 扩展见 `docs/MMIO输出寄存器_扩展说明.md`。

## 目录导航

| 目录 | 内容 | 说明文档 |
|---|---|---|
| `rtl/` | 12 个 RTL 模块（含可选 `mmio.v`） | `rtl/README.md` |
| `sim/` | 18 个 Testbench、6 个 `exp_*.vh`、回归与波形采集脚本 | [仿真文件清单](sim/README.md) |
| `program/` | 测试程序、机器码、预期结果与覆盖矩阵（含 `smoke_mmio.*`） | `program/README.md` |
| `tools/` | 参考模型、检查脚本、变异测试、[DMEM 访存回放](tools/DMEM_访存回放.html) | [整机与 MMIO 变异测试](tools/mutation/README.md#整机与-mmio) · [DMEM 全地址与变异测试](tools/mutation/README.md#dmem-全地址与变异测试) |
| `report/` | 设计说明与仿真结果（回归台账 / 覆盖矩阵 / 工具复核 / 变异测试 / 波形） | [变异测试](report/仿真结果/变异测试.md) · [D 组数据存储器](report/设计说明/D_数据存储器.md) |
| `docs/` | 架构与接口定义、逐拍速查表、反汇编 | `docs/RISC_V_CPU_架构与接口定义_v1.0.md` |

关键文档：
- 架构与接口契约（v1.0 必做基线）：`docs/RISC_V_CPU_架构与接口定义_v1.0.md`
- 可选 MMIO 扩展（v1.1 草案）：`docs/MMIO输出寄存器_扩展说明.md`
- Testbench 输出契约：`docs/TB_CONTRACT.md`
- 一键验收清单：`report/验收清单.md`（由 `sim/run_all.ps1` 全量运行生成）
- 规格-测试-证据追溯矩阵：`docs/规格-测试-证据追溯矩阵.md`
