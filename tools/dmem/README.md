# DMEM 全地址测试与变异测试

在仓库根目录运行，使用 Python 3.8 及以上版本和 Vivado XSim。请先加载 Vivado 环境，或将环境变量 `VIVADO_BIN` 指向 Vivado 的 `bin` 目录。

```shell
python tools/dmem/mutation_test.py full
python tools/dmem/mutation_test.py mutation
```

`full` 只运行原始模块。`mutation` 先检查原始模块，通过后再分别运行 M1～M8。默认同时运行两个仿真任务，可加 `--jobs 1` 改为串行。运行结果保存在 `tools/dmem/out/`。

## 全地址检查

[`sim/tb_dmem_full.v`](../../sim/tb_dmem_full.v) 先检查 256 个字的初值，再依次写入地址相关数据、全 1、全 0、0xAAAAAAAA 和 0x55555555。每轮按地址递增写完整片，再按地址递减读回，检查不同地址是否相互覆盖。写入后还直接核对 `dut.mem[i]`，防止读写使用同一个错误索引却仍能读回原值。

每次访问在时钟上升沿前后各检查一次读口。初值检查 512 次，五轮读写及内部索引检查 6,400 次，读写使能和异常地址检查 20 次，最后核对全部 256 个存储字，共 7,188 次。这里单独测试 `rtl/dmem.v`，地址 0x400 对该模块越界，整机的 MMIO 译码由其他测试覆盖。

## 变异判定

脚本在临时目录中逐个修改 `dmem.v` 的副本。每次只引入一种故障，使用同一套全地址测试。只有仿真完成全部检查、打印数据不匹配并给出 FAIL，才记为检出。替换位置不符、编译失败或仿真中断都会终止测试。

本次 XSim 结果见 [全地址测试](../../report/仿真结果/dmem/full.txt) 和 [8 个变异体的首条不匹配记录](../../report/仿真结果/dmem/mutations.csv)。这 8 个变异体按 DMEM 模块单独统计。
