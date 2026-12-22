# MMIO 版随机/差分测试适配说明

对应仓库版本：`RISV_V_CPU_Team_LWL-main _20261222.zip` 解压后的 main。  
目标：让之前写的整机随机/差分测试适配新增的 MMIO 输出端口。

## 改了哪些文件

| 文件 | 修改 | 原因 |
|---|---|---|
| `sim/tb_cpu_state.v` | 增加 `mmio_out` 信号，并在 `cpu` 例化中连接 `.mmio_out(mmio_out)` | 新版 `cpu` 顶层新增了这个输出端口 |
| `tools/random_diff.py` | RTL 数量检查允许 12 个（存在 `rtl/mmio.v` 时） | MMIO 版本比 v1.0 多一个 `mmio.v` |

**未修改**：

- `tools/ref_model.py`：随机程序只使用现有 10 条指令，地址不超过 0x3FF，不会访问 MMIO 地址 0x400；
- 随机程序生成逻辑：不需要加入 `sw 0x400`；
- dmem 随机测试 `sim/tb_dmem_random.v`：测试的是 `rtl/dmem.v`，MMIO 是 CPU 顶层独立模块，不需要改；
- MMIO 的专门测试 `sim/tb_mmio.v`、`sim/tb_cpu_mmio.v`：保留原有版本即可。

## 如何使用

把两个文件复制到新版压缩包解压后的仓库：

```text
mmio_compat_random/tools/random_diff.py   →   <repo>/tools/random_diff.py
mmio_compat_random/sim/tb_cpu_state.v     →   <repo>/sim/tb_cpu_state.v
```

然后运行：

```powershell
python tools\random_diff.py --count 20 --seed 1 `
    --vivado-bin "D:\Vivado\Vivado_Installer\2026.1\Vivado\bin" --verbose
```

预期：

```text
RESULT: 20/20 PASS
```

## 兼容性边界

- **这个适配版面向带 `mmio_out` 的新版 CPU（接口 v1.1 草案）**；
- 如果拿去编译旧版 v1.0 `rtl/cpu.v`，会因为 `.mmio_out` 端口不存在而编译失败；
- 随机测试不会访问 MMIO 地址 `0x400`，所以 `mmio_out` 在随机测试中不是被重点激励的信号；
- MMIO 功能由 `tb_mmio`、`tb_cpu_mmio` 和 `program/smoke_mmio.hex` 专门验证；
- 如果以后要让随机测试也覆盖 MMIO，需要改随机生成器、`ref_model.py` 和 `tb_cpu_state.v`，加入 0x400 的 store 和 `mmio_out` 比较。

## 本次测试结果

在新 ZIP 的干净解压副本上实测：

```text
整机随机/差分：20/20 PASS
```

同一版本的基础测试：

```text
tb_cpu完整程序：31 steps PASS
tb_cpu_mmio：PASS
dmem 随机/差分：10,000 ops / 2,580,000 checks / PASS
```
