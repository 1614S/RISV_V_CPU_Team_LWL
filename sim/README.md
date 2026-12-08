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

`stub_cpu.v` 是**编译自检用的假 CPU**，不是设计的一部分：只在还没有 `rtl/cpu.v` 时，用
`-d TB_NO_INTERNAL` 配它检查 TB 能不能编译；平时不要加进工程，更不要和 `rtl/*.v` 一起编译
（会重复定义 `module cpu`）。

## 没有 RTL 时先做语法自检

`#1–#6` 还没交 `cpu.v` 时，可以先用 stub 验证 TB 的语法、include 路径、时钟/复位流程：

```powershell
xvlog -d TB_NO_INTERNAL sim/tb_cpu.v sim/stub_cpu.v
xelab -debug typical tb_cpu -s tb_cpu_stub
xsim tb_cpu_stub -runall
```

出现 `RESULT: FAIL` 是**预期**的（stub 输出全 0）；这一步只看“编译 0 error、仿真能跑完”。
它**不检查** `dut.u_*` 层次名，等 #5 的骨架到了必须去掉 `TB_NO_INTERNAL` 再编译一次真 RTL。

## 工作目录

必须是**工程根目录**（`program/...` 和 `sim/...` 都是相对路径）。Vivado 里在
`Simulation Settings -> Simulation -> xsim.simulate.runtime` 附近设置工作目录，或在 Tcl 里先
`cd` 到根目录。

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
RESULT: PASS
```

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
