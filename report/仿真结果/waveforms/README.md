# waveforms 使用说明

本目录归档 10 个 Vivado 波形数据库（`.wdb`）及 10 个同名波形配置（`.wcfg`），另有 2 个用于重绘 MMIO 截图的 `.vcd`。其中 7 组为 v1.0 整机配置，2 组为 MMIO 测试，1 组为 DMEM 单模块测试。

## 打开方式

**方式 1：命令行直接打开（推荐）**

```powershell
Set-Location "报告目录\report\仿真结果\waveforms"
& "E:\vivado\Vivado\2018.3\bin\xsim.bat" full.wdb -gui -view full.wcfg
```

`xsim` 不在 PATH 里，用绝对路径。`-gui` 打开静态波形窗口，`-view` 加载配好的信号。

**方式 2：Vivado IDE 里打开**

- 菜单 **Flow → Open Static Simulation**，选 `.wdb`
- 或在 Tcl Console：
  ```tcl
  open_wave_database "…/waveforms/full.wdb"
  open_wave_config  "…/waveforms/full.wcfg"
  ```

`.wdb` 和 `.wcfg` 要放在一起：wcfg 里的 `db_ref path` 写的是相对文件名。

## 对应关系

| 文件 | 内容 | 拍数 | 仿真结束 |
|---|---|---|---|
| `full.wdb` | 全程序 v1.0（默认） | 31 | 680 ns |
| `addi.wdb` | 两条 addi 冒烟 | 3 | 120 ns |
| `swlw.wdb` | sw→lw 冒烟 | 5 | 160 ns |
| `branch.wdb` | 分支/跳转定向 | 7 | 200 ns |
| `full56.wdb` | 第二套全程序 | 57 | 1200 ns |
| `adv.wdb` | 对抗用例 | 23 | 520 ns |
| `tb_cpu_mem_branch.wdb` | #6 定向联调 | 17 | 371 ns |
| `tb_mmio.wdb` | 可选 MMIO 单元测试（写 0x400 / 0x100 / 0x404、复位、we=0） | — | 280 ns |
| `tb_cpu_mmio.wdb` | 可选 MMIO 整机定向测试（`smoke_mmio.hex`） | 8 | 220 ns |
| [tb_dmem.wdb](tb_dmem.wdb) | DMEM 单模块定向测试（8 组场景、18 项检查） | — | 391 ns |

另归档 `tb_mmio.vcd`、`tb_cpu_mmio.vcd`（由 TB_DUMP_VCD 生成的 VCD，10/11 截图由 VCD 渲染）。

## 各组波形信号

[DMEM 配置](tb_dmem.wcfg)包含 `clk`、`addr`、`we`、`wdata`、`re` 和 `rdata`，光标位于 60 ns，便于查看[写后读波形](../波形截图/12_tb_dmem.png)。MMIO 的 `tb_mmio` 和 `tb_cpu_mmio` 分别配置 6 根和 15 根信号。

### v1.0 整机配置（27 根）

按接口定义 8.9 列的关键信号：`clk, rst, pc, instr, illegal, pc_next`；
控制：`reg_write, rd_addr, wb_sel, wb_data, mem_read, mem_write, branch, branch_ne, jump`；
数据通路：`rs1_addr, rs1_data, rs2_addr, rs2_data, imm, alu_a, alu_b, alu_result, alu_zero`；
访存：`dut.u_dmem.addr / wdata / rdata`。

信号都在 `/tb_cpu/dut/…` 下（`tb_cpu_mem_branch.wcfg` 对应的是 `/tb_cpu_mem_branch/…`）。

## wdb 里的数据

`tb_dmem.wdb` 来自 [tb_dmem.v](../../../sim/tb_dmem.v) 的单模块仿真。其余整机和 MMIO 波形使用下列脚本采集。

- `sim/waves_tb_cpu.tcl` / `sim/waves_tb_cpu_mem_branch.tcl`（v1.0 整机配置；`sim/run_all.ps1` 自动生成）
- `sim/waves_tb_mmio.tcl`（`tb_mmio`）
- `sim/waves_tb_cpu_mmio.tcl`（`tb_cpu_mmio`）

命令形如：

    xsim <snapshot> -tclbatch sim/waves_tb_mmio.tcl -wdb <out.wdb>

两个 MMIO TB 的 VCD 可用 `-d TB_DUMP_VCD` 生成；对应的 VCD 渲染截图见
`../波形截图/10_tb_mmio.jpg`、`11_tb_cpu_mmio.jpg`，渲染脚本为 `tools/render_vcd_waveform.py`。

波形截图与讲解见 [../波形截图说明.md](../波形截图说明.md)。
