# sim/ 使用说明

## 文件

| 文件 | 作用 | 要不要加进 Vivado Sources？ |
|---|---|---|
| `tb_cpu.v` | 整机自检 TB（#7 交付物） | **要**（Simulation Sources） |
| `exp_full.vh` | 全程序 31 拍逐拍期望 | **不要**，它是 `` `include `` 文件 |
| `exp_addi.vh` | addi 冒烟期望 | 不要 |
| `exp_swlw.vh` | sw→lw 冒烟期望 | 不要 |
| `exp_branch.vh` | 分支/jal 冒烟期望 | 不要 |

把 `.vh` 加进 Sources 会被当成 Verilog 源文件编译并报“没有 module”。它们由 `tb_cpu.v` 里的
`` `include "sim/exp_xxx.vh" `` 引入。

## 工作目录

TB 里的 `program/...`、`sim/...` 都相对**启动仿真时的当前目录**：

- **命令行流程（推荐）**：先 `cd` 到仓库根目录，再 `xvlog / xelab / xsim`；
- **Vivado GUI**：默认在 `<project>.sim/sim_1/behav/xsim` 下跑，不一定是仓库根。如果
  `$readmemh` 报找不到 `program/test_program.hex`，改用命令行在仓库根跑，或把 `program/`
  复制到那个 xsim 运行目录。

## 四套配置

```powershell
# 全程序（默认）
xvlog rtl/*.v sim/tb_cpu.v

# 三个冒烟
xvlog -d PROG_ADDI   rtl/*.v sim/tb_cpu.v
xvlog -d PROG_SWLW   rtl/*.v sim/tb_cpu.v
xvlog -d PROG_BRANCH rtl/*.v sim/tb_cpu.v

xelab -debug typical tb_cpu -s tb_cpu_sim
xsim tb_cpu_sim -runall
```

## include 路径

TB 里写的是 `sim/exp_full.vh`（相对工程根目录）。如果 `xvlog` 报找不到：

- 确认工作目录是工程根目录；
- 或加 `-i .` / 把工程根目录加入 Include Directories。

## 预期输出

```
tb_cpu: program=test_program_v1.0 steps=31
--------------------------------------------------------------
SUMMARY prog=test_program_v1.0 steps=31 errors=0 result=PASS
CYCLES=31
STATE PC 00000084
STATE CYCLES 31
STATE REG 00 00000000
STATE REG 01 0000006C
...
STATE DMEM 00000100 0000002A
STATE DMEM 00000104 FFFFFFFE
STATE END
RESULT: PASS
PASS
```

## 第二层：给验证组的 STATE 转储

TB 成功时按验证组 `docs/TB_CONTRACT.md` 的格式打印 `CYCLES` + `STATE ...` + 独立的 `PASS` 行；
失败时用 `$fatal(1, ...)` 退出，退出码非 0，且**不打印 PASS**。

验证组的 Python ISA 模型只要输出同样的 `STATE` 行，就可以用 #7 的 diff 工具比对：

```powershell
python tools/compare_final.py sim/logs/full.log model_final.log
```

- `STATE REG` 打印全部 32 个（含 x0），编号 2 位十六进制；
- `STATE DMEM` 只打印非零字，地址 8 位十六进制；
- `STATE END` 必有，用来判断日志是否被截断；
- 这是**第二层**：第一层仍是 TB 每拍的 pc/instr/控制/写回检查。两层都过才在回归表里记 PASS。

> 逐拍检查保留是有意的：最终状态相同的两个实现，可能中间控制信号/时序是错的；反过来，逐拍
> 检查也可能因为 TB 的预期向量本身写错而误判——独立模型比对就是查这一类。

失败时第一条错误就是定位入口。下面是**本程序真实可能出现的**例子（cycle 19 的 `beq x5,x5,+8`
本应跳到 0x50，DUT 却顺序走到 0x4C）：

```
ERROR cycle=19 pc=00000048 instr=00528463 signal=pc_next exp=00000050 act=0000004C
```

先做两件事再找人：

1. 看 TB 第一行 `program=... steps=...` 是不是 `test_program_v1.0 / 31`；不是就是装载/宏错了；
2. 用 `docs/逐拍速查表.md` 查 `cycle` 对应的 pc/instr。对不上说明程序、工作目录或 cycle 计数有问题，
   不要先怀疑 RTL。

> 契约 §8.9 里的 `cycle=12 pc=00000030 ...` 只是**格式示意**，数值和本程序的逐拍表对不上，不要照抄发群。

## 重新生成期望

程序或接口表一变，重跑：

```powershell
python tools/ref_model.py
python tools/check_reproducibility.py
```

不要手改 `exp_*.vh`，也不要拿 DUT 输出反填期望。
