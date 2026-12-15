# waveforms 使用说明

本目录是归档的波形：7 个 `.wdb`（Vivado 波形数据库）+ 7 个同名 `.wcfg`（波形配置，已配好 27 根关键信号）。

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

## wcfg 里配了哪些信号（27 根）

按接口定义 8.9 列的关键信号：`clk, rst, pc, instr, illegal, pc_next`；
控制：`reg_write, rd_addr, wb_sel, wb_data, mem_read, mem_write, branch, branch_ne, jump`；
数据通路：`rs1_addr, rs1_data, rs2_addr, rs2_data, imm, alu_a, alu_b, alu_result, alu_zero`；
访存：`dut.u_dmem.addr / wdata / rdata`。

信号都在 `/tb_cpu/dut/…` 下（`tb_cpu_mem_branch.wcfg` 对应的是 `/tb_cpu_mem_branch/…`）。

## wdb 里的数据

这 7 个 wdb 是在 dd_wave 27 个信号之后跑出来的，波形数据完整。

采集方式见 sim/waves_tb_cpu.tcl：

    xsim <snapshot> -tclbatch sim/waves_tb_cpu.tcl -wdb <out.wdb>

sim/run_all.ps1 已经自动这样做（不再用 -runall，因为那样生成的 wdb 只有信号定义、没有数据）。

波形截图与讲解见 [../波形截图说明.md](../波形截图说明.md)。
