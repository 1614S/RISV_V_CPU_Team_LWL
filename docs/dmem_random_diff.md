# dmem 随机/差分测试（从 dmem.zip 提取）

## 提取范围

只从 dmem.zip 中提取数据存储器的随机/差分测试，不包含全地址测试、变异测试、偶校验、访存回放、综合对比和其余截图。

**主代码只有 `sim/tb_dmem_random.v` 一个文件。**

| 文件 | 作用 |
|---|---|
| `sim/tb_dmem_random.v` | 随机/差分 TB，来自 dmem.zip，未修改；复制到主仓库 `sim/` |
| `optional/run_dmem_random.ps1` | 可选的一键运行脚本：编译 `rtl/dmem.v` + 该 TB，执行 XSim 并保存日志 |
| `report/仿真结果/dmem/random_20261215.txt` | 原版结果摘要 |
| `report/仿真结果/dmem/tb_dmem_random_20261215_xsim.txt` | 本次在小组 RTL 上实测的 XSim 日志 |
| `report/仿真结果/dmem/DM-04_随机差分10000次操作.png` | 原版结果截图 |
| `docs/dmem_random_diff.md` | 本说明 |

**不修改**：`rtl/dmem.v`、`sim/tb_dmem.v`、`docs/RISC_V_CPU_架构与接口定义_v1.0.md`。
`rtl/dmem.v` 与 dmem.zip 中的版本内容一致。

## 测试内容

- 固定种子 xorshift32，默认种子 `20261215`；
- 10,000 次操作；
- 用独立的 1,024 字节参考数组模拟 256 × 32 位存储器；
- 每拍检查上升沿前后输出，并核对全部 256 个存储字；
- 每次 258 次比对，共 **2,580,000** 次比对；
- 覆盖合法访问、未对齐、越界，以及只读、只写、同时读写、空闲。

预期结果：

```text
RANDOM seed=20261215 operations=10000 checks=2580000 errors=0
COUNT valid=7544 unaligned=1245 out_of_range=1211
COUNT read_only=3771 write_only=3766 simultaneous=1261 idle=1202
RESULT: PASS
```

## 运行

在仓库根目录：

```powershell
powershell -ExecutionPolicy Bypass -File optional\run_dmem_random.ps1
```

也可以把可选的 `run_dmem_random.ps1` 复制到 `sim\`：

```powershell
powershell -ExecutionPolicy Bypass -File sim\run_dmem_random.ps1
```

如果找不到 Vivado，或机器上的路径不同：

```powershell
powershell -ExecutionPolicy Bypass -File sim\run_dmem_random.ps1 `
    -VivadoBin "D:\Vivado\Vivado_Installer\2026.1\Vivado\bin"
```

也可以设置环境变量 `VIVADO_BIN`。

日志保存到：

```text
report\仿真结果\dmem\tb_dmem_random_20261215_xsim.txt
```

## 边界

- 这是 **dmem 模块级**随机/差分测试，不是之前整机 CPU 的 `tools/random_diff.py`；两者层次不同，可以并存。
- 该 TB 不依赖 `sim/tb_dmem.v` 的 `RESULT:` 输出，因此不需要修改原有基础 TB。
- 不包含 dmem 包里的 `mutation_test.py`、`tb_dmem_full.v`、偶校验、回放和综合内容。
- 若以后合并全部 dmem 加分项，需要单独处理 `mutation_test.py` 对 `tb_dmem.v` 的 `RESULT:` 输出依赖。
