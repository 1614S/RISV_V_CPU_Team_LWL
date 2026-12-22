# `sim/tb_cpu.v` 输出契约（给 #7 / #5）

> **v1.1（2026-12-08）**：第 6 节示例数值改为占位符（原示例用的是 `full` 用例的数，对 v1.0 全错）；
> 新增第 7 节「第二种可接受的输出格式」。
>
> **v1.2（2026-12-22）**：STATE 转储新增可选 MMIO 输出 `STATE MMIO`；`ref_model/riscv_ref.py` 已建模 `sw 0x400 → mmio_out`，第二层比对从 v1.2 起检查该行。
>
> 本文是**仿真与验证组**给 testbench 作者的接口约定。
> 文档 3.3 规定 `sim/tb_cpu.v` 的唯一写入者是 **#7**，验证组只做复核与回归；
> 但回归脚本要判 PASS/FAIL，就必须和 TB 约定好"打什么、怎么打"。
> 有异议可以改，改完同步本文和 `run_all.ps1`。

---

## 1. 文件与模块

| 项 | 约定 |
|---|---|
| 文件 | `sim/tb_cpu.v` |
| 模块 | `module tb_cpu;`，**无端口** |
| 语言 | Verilog-2001，不用 SystemVerilog |
| 文件头 | `\`timescale 1ns/1ps` + `` `default_nettype none ``，文件尾 `` `default_nettype wire `` |
| 时钟 | `clk` 周期 20 ns（50 MHz），初始为 0 |
| 复位 | `rst` 高有效**同步**复位，序列见下 |

---

## 2. 复位与采样

```verilog
clk = 1'b0;
rst = 1'b1;
repeat (2) @(posedge clk);
@(negedge clk);
rst = 1'b0;
```

- **采样点在 `negedge`**：组合逻辑已稳定、寄存器已完成上一拍写入，不会和 DUT 的 NBA 抢同一时间点。
- 复位期间不要在第一个上升沿之前检查 PC / 寄存器值。
- 第一个 `rst=0` 的上升沿执行 `PC=0` 的指令，并把 PC 更新到 4。

---

## 3. 停机与超时

- 停机标记：`instr == 32'h0000_006F`（`jal x0, 0`）。
- 检测到之后**再等一个上升沿**，确认 `pc` 没有变化，然后结束仿真；`pc` 变了算 FAIL。
- 必须有 `MAX_CYCLES` 超时保护（建议全程序 1024，冒烟用例 64，由用例清单传参或写死取大值）。
- 超时时打印 `ERROR` 并用 `$fatal(1, ...)` 退出。

---

## 4. 必须打印的输出

一行一条，格式固定，回归脚本按行解析。

### 4.1 结论

```
PASS
```
成功时**必须**单独打印 `PASS`。脚本用它做第一层判定。

### 4.2 执行条数

```
CYCLES=56
```

### 4.3 状态转储（供参考模型比对）

```
STATE PC 00000080
STATE CYCLES 56
STATE MMIO 00000000
STATE REG 00 00000000
STATE REG 05 00000100
...
STATE DMEM 00000100 00000037
STATE END
```

| 行 | 含义 |
|---|---|
| `STATE PC` | 停机时的 `pc`，8 位十六进制 |
| `STATE CYCLES` | 执行过的指令条数 |
| `STATE MMIO <val>` | 可选 MMIO 输出寄存器 `mmio_out` 的值，8 位十六进制；未写 `0x400` 的程序为 0。**已合入 main 的 TB 必须打** |
| `STATE REG <idx> <val>` | 寄存器号 **2 位**十六进制（`00`~`1f`），值 8 位十六进制。**32 个全要打**，包括 x0 |
| `STATE DMEM <addr> <val>` | 非零数据字，字节地址 8 位、值 8 位十六进制。全 0 的不用打 |
| `STATE END` | 必须有。脚本用它识别日志是否被截断 |

按文档 5.5 的层次化引用约定，这些值从
`dut.u_regfile.regs[i]`、`dut.u_dmem.mem[i]`、`dut.u_pc.pc` 取。

### 4.4 失败

```
ERROR cycle=12 pc=00000030 instr=00628463 signal=pc_next exp=00000038 act=00000034
```

文档 8.9 已规定这个格式，保持不变。失败一律 `$fatal(1, ...)`——
只 `$display` + `$finish` 的话进程退出码还是 0，脚本会误判通过。

---

## 5. TB 该检查什么、不该检查什么

**该检查（与具体程序无关的结构性不变量）**

1. `x0` 读值恒为 0
2. `illegal` 全程为 0；若为 1，报出当时的 `cycle/pc/instr`
3. 复位后第一拍 `pc == 0`
4. PC 每次只可能是 `pc+4` / 分支目标 / 跳转目标三者之一
5. 命中停机标记且 `pc` 不再变化
6. 程序是否真的被装入：复位后第一拍若 `instr == 0 && illegal == 1`，报
   `ERROR PROGRAM_NOT_LOADED check $readmemh path`

**不该由 TB 硬编码（交给参考模型）**

- 最终 32 个寄存器的具体数值
- 具体 DMEM 字的数值
- 具体执行条数

原因：一个 `tb_cpu.v` 要跑多套程序（冒烟 1/2、分支序列、全程序）。**程序相关的预期值写死在 TB 里，
换一套程序就得改 TB**，这既不可维护，也违背文档 8.7 第 7 条"预期值不能来自 DUT"的精神。
所以分工是：

```
TB：结构不变量自检  +  把最终状态原样 dump 出来（STATE 行）
参考模型 ref_model/riscv_ref.py：独立算出应有的寄存器/内存/PC，逐项比对
回归脚本 run_all.ps1：串起来，两层都过才算 PASS
```

如果 #7 更希望 TB 自带预期值，也可以——那时 TB 需要 `$readmemh` 一份预期表
（由参考模型生成），本文的 `STATE` 段可以去掉。但**推荐用现在的方案**：TB 只管结构和转储，
预期逻辑集中在参考模型一处。

---

## 6. 示例输出（正常结束）

> ⚠️ **下面只演示格式，数值是占位符。**
> 具体数值以 `program/expected_results.md` 和 `sim/exp_*.vh` 为准。
> 不同测试程序（v1.0 / full56）的数字完全不同——v1.0 是 `steps=31 / PC=0x84`，
> full56 是 `steps=57 / PC=0x80`。**不要拿本文的示例去对任何一套程序。**
> 历史提醒：v1.0 版本文用的是 `CYCLES=56 / PC=0x80 / DMEM 0x37`，那是 full56 的数，
> 拿去比 v1.0 会全错。

```
=== tb_cpu: program/test_program.hex ===
CYCLES=NN
STATE PC 000000XX
STATE CYCLES NN
STATE MMIO XXXXXXXX
STATE REG 00 00000000
STATE REG 01 XXXXXXXX
...
STATE REG 1f XXXXXXXX
STATE DMEM 00000XXX XXXXXXXX
STATE END
PASS
```

## 7. 第二种可接受的输出格式（逐拍向量，已被 #7 采用）

如果 TB 自带逐拍期望表（`sim/exp_*.vh`），可以不打 `STATE` 段，改为在结束前打一行结论：

```
SUMMARY prog=test_program_v1.0 steps=31 errors=0 result=PASS
RESULT: PASS
```

失败时：

```
ERROR cycle=19 pc=00000048 instr=00528463 signal=pc_next exp=00000050 act=0000004C
SUMMARY prog=test_program_v1.0 steps=31 errors=7 result=FAIL
RESULT: FAIL
```

`run_all.ps1` 两种格式都认：

| 判定 | 依据 |
|---|---|
| PASS | 单独一行 `PASS`，**或** `RESULT: PASS` |
| FAIL | 退出码非 0；或行首出现 `ERROR` / `FATAL`；或没有 PASS 结论 |

⚠️ **`SUMMARY ... errors=0` 里的 `errors` 不是错误关键字。**
旧版脚本用 `-notmatch 'ERROR|FATAL'` 判定，而 PowerShell 的 `-match` 默认大小写不敏感，
`errors=0` 会被命中，把 PASS 误判成 FAIL。v1.1 已改为行首锚定（`(?m)^\s*(ERROR|FATAL)\b`）。

采用逐拍向量格式时，`STATE` 段可以省略。此时第二层（参考模型比对）会显示 `Ref = SKIP`——
脚本没有可解析的终态，只能做第一层判定。想让第二层生效，就必须打 `STATE` 段。
