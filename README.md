# RISV_V_CPU_Team_LWL

RISC-V 单周期 CPU 课程设计（10 条必做指令，单周期，Verilog-2001）。

## 目录导航

| 目录 | 内容 | 说明文档 |
|---|---|---|
| `rtl/` | 11 个 RTL 模块 | `rtl/README.md` |
| `sim/` | 13 个 Testbench、期望向量与回归脚本 | `sim/README.md` |
| `program/` | 测试程序、机器码、预期结果与覆盖矩阵 | `program/README.md` |
| `tools/` | 参考模型、检查脚本、**变异测试** | `tools/mutation/README.md` |
| `report/` | 设计说明与仿真结果（回归台账 / 覆盖矩阵 / 工具复核 / 变异测试 / 波形） | `report/仿真结果/变异测试.md` |
| `docs/` | 架构与接口定义、逐拍速查表、反汇编 | `docs/RISC_V_CPU_架构与接口定义_v1.0.md` |

关键文档：
- 架构与接口契约：`docs/RISC_V_CPU_架构与接口定义_v1.0.md`
- Testbench 输出契约：`docs/TB_CONTRACT.md`
- 一键验收清单：`report/验收清单.md`（由 `sim/run_all.ps1` 全量运行生成）
- 规格-测试-证据追溯矩阵：`docs/规格-测试-证据追溯矩阵.md`
