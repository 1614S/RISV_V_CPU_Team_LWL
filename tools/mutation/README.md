# 变异测试

| 测试范围 | 运行脚本 | 结果 |
| --- | --- | --- |
| [整机与 MMIO](#整机与-mmio) | [mutate.py](mutate.py) | [35 个变异体的判定记录](report.md) |
| [DMEM 全地址与变异测试](#dmem-全地址与变异测试) | [mutation_test.py](mutation_test.py) | [全地址检查](../../report/仿真结果/regression/tb_dmem_full.txt) · [8 个变异体的判定记录](../../report/仿真结果/regression/dmem_mutations.csv) |

## 整机与 MMIO

> 验证组产出。对着 `rtl/` 的**副本**注入变异，绝不改仓库里的 RTL。
>
> 逐条结果：`report.md`　报告页：`report/仿真结果/变异测试.md`

### 一句话

往 RTL 里**故意注入 bug（变异体）**，看现有测试能不能抓到它：
- 抓到了 = **killed**（说明测试对这类 bug 敏感）；
- 没抓到 = **survived**（可能是「等价变异体」，也可能暴露测试盲区）。

`kill rate = killed / (total − equivalent)`。

### 为什么做（答辩口径）

普通测试只能证明「测过的地方没出错」，证明不了「测试本身够不够强」。
变异测试反过来：**故意放 bug，测试能抓到，才说明测试覆盖真的够**。这是"验证的验证"。

### 方法

| 项 | 做法 |
|---|---|
| 范围 | 6 个核心模块（`alu`/`control`/`next_pc`/`immgen`/`opmux`/`wbmux`）+ `dmem` 的未对齐逻辑 + 可选 MMIO 模块 `mmio.v` |
| 变异点 | 手挑 **35 个定向变异**（v1.0 29 个 + MMIO 6 个），每个都对应一句「错在哪、哪条测试该抓」 |
| 注入 | 复制 `rtl/` → 字符串替换 → `xvlog`/`xelab --timescale`/`xsim` → 判 killed/survived |
| 杀变异测试 | 全程序（主）+ 3 冒烟 + 对抗性；MMIO 变异由 `tb_mmio`（必要时 `tb_cpu_mmio`）接力 |
| 约束 | 不动仓库 RTL；日志落盘；相对路径（避中文路径坑） |

### 结果（35 变异）

| 分类 | 数量 | 结果 |
|---|---|---|
| v1.0 真变异 | 26 | 全 killed |
| 等价变异体（行为不变） | 3（E1/E2/E3） | survived，手工确认等价 |
| MMIO 真变异 | 6（M1–M6） | 全 killed（`tb_mmio`） |
| 合计 | 35 | 32 killed / 3 equivalent |

- 原始 kill rate = 32/35 ≈ 91.4%
- **修正 kill rate = 32/(35−3) = 100%**

详细逐条结果见 `report.md`（由 `mutate.py` 自动生成）。

### 三个关键结论

1. **全程序测试很强**：v1.0 的 24 个真变异全部被「全程序」一枪毙命——它覆盖了全部 10 条指令，任何指令级的 bug 都逃不掉。
2. **对抗性测试补了盲区**：B1/B2（未对齐读写处理被破坏）只有 `adversarial` 测试能杀，全程序和冒烟都杀不掉——因为全程序里没有未对齐访问。这正好回答「为什么需要多套测试程序」。
3. **等价变异体是真实存在的**：E1/E2/E3 改了代码但行为不变，存活下来——证明我们不是"挑好杀的变异"，而是把变异测试的三种结局都覆盖到了。
4. **MMIO 扩展也有变异测试**：M1–M6 覆盖地址比较（0x404/0x3FC）、同步复位、写使能（取反/缺失）、写入数据，全部由 `tb_mmio` 杀死；`tb_mmio` 新增了 `we=0` 门控断言。

### 等价变异体怎么判定（可能被追问）

| 变异 | 为什么等价 |
|---|---|
| E1 | 改 `opmux` 的 `alu_a_sel=1` 分支；但 10 条必做指令 `alu_a_sel` 恒为 0，该分支永不触发 |
| E2 | 改 `alu` 的 `default` 分支；但 `alu_op` 恒为 000/001/010/011，`default` 永不触发 |
| E3 | 改 `wbmux` 的 `default` 分支；但 `wb_sel` 恒为 00/01/10，`default` 永不触发 |

判定方法：读 RTL + 对照控制信号真值表，确认该分支在任何合法指令下都不会走到。

### 可能被追问 + 答法

**Q：kill rate 100%，是不是变异点选得太弱、全是好杀的？**
A：不是。我们故意分了三类——真 bug（32 个全杀，其中 v1.0 26 个、MMIO 6 个）、盲区（2 个，只有对抗测试能杀）、等价（3 个，行为不变）。如果全是好杀的，就不会有"只有对抗测试能杀"和"等价存活"这两类了。

**Q：为什么不做自动变异（几百个）？**
A：自动变异会吐出一堆等价变异体，得逐个手工剔除，成本高、回报低；而且几百个机器生成的变异体，答辩时讲不清"错在哪、谁抓的"。手挑 35 个每个都能说清来龙去脉，更适合"讲出深度"。

**Q：变异测试和随机差分有什么区别？**
A：变异测试 = 故意放**已知** bug，看测试抓不抓（验"测试够不够强"）；随机差分 = 随机生成输入，DUT 和参考模型比输出（验"实现对不对"）。两者互补。

**Q：怎么保证没改到仓库的 RTL？**
A：`mutate.py` 每次都把 `rtl/*.v` 复制到 `tools/mutation/_scratch/rtl/` 再改副本，编译的也是副本路径；仓库 `rtl/` 一个字节不动。

### 复现方法

```powershell
python tools/mutation/mutate.py            # 全部 35 个
python tools/mutation/mutate.py --only B1  # 只跑 B1
python tools/mutation/mutate.py --only M1,M2,M3,M4,M5,M6 --vivado-bin "E:\vivado\Vivado\2018.3\bin"
```

依赖：Vivado（`xvlog.bat` / `xelab.bat` / `xsim.bat`）和 Python 3。`--vivado-bin` 未指定时，脚本按 `VIVADO_BIN` / `XILINX_VIVADO` 环境变量和常见安装路径自动探测，也可在 PATH 中提供 `xvlog.bat`。

## DMEM 全地址与变异测试

在仓库根目录运行，使用 Python 3.8 及以上版本和 Vivado XSim。请先加载 Vivado 环境，或将环境变量 `VIVADO_BIN` 指向 Vivado 的 `bin` 目录。

```shell
python tools/mutation/mutation_test.py full
python tools/mutation/mutation_test.py mutation
```

`full` 只运行原始模块。`mutation` 先检查原始模块，通过后再分别运行 M1～M8。默认同时运行两个仿真任务，可加 `--jobs 1` 改为串行。运行结果保存在 `tools/mutation/out/dmem/`。

### 全地址检查

[`sim/tb_dmem_full.v`](../../sim/tb_dmem_full.v) 先检查 256 个字的初值，再依次写入地址相关数据、全 1、全 0、0xAAAAAAAA 和 0x55555555。每轮按地址递增写完整片，再按地址递减读回，检查不同地址是否相互覆盖。写入后还直接核对 `dut.mem[i]`，防止读写使用同一个错误索引却仍能读回原值。

每次访问在时钟上升沿前后各检查一次读口。初值检查 512 次，五轮读写及内部索引检查 6,400 次，读写使能和异常地址检查 20 次，最后核对全部 256 个存储字，共 7,188 次。这里单独测试 `rtl/dmem.v`，地址 0x400 对该模块越界，整机的 MMIO 译码由其他测试覆盖。

### 变异判定

脚本在临时目录中逐个修改 `dmem.v` 的副本。每次只引入一种故障，使用同一套全地址测试。只有仿真完成全部检查、打印数据不匹配并给出 FAIL，才记为检出。替换位置不符、编译失败或仿真中断都会终止测试。

本次 XSim 结果见 [全地址测试](../../report/仿真结果/regression/tb_dmem_full.txt) 和 [8 个变异体的首条不匹配记录](../../report/仿真结果/regression/dmem_mutations.csv)。这 8 个变异体按 DMEM 模块单独统计。
