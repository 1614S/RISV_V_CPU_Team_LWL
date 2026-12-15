# E 组 ALU 操作数与寄存器写回选择器

本页对应接口定义 v1.0 第 4.5、4.6 节。[`opmux.v`](../../rtl/opmux.v) 选择 ALU 的两路输入，[`wbmux.v`](../../rtl/wbmux.v) 选择寄存器写回的数据。两个模块均为组合逻辑，数据端口均为 32 位。

## 操作数选择 `opmux`

| 端口 | 方向与位宽 | 功能 |
| --- | --- | --- |
| `rs1_data`、`rs2_data` | 输入，32 位 | 寄存器堆两路读数据 |
| `pc`、`imm` | 输入，32 位 | 当前指令地址、扩展后的立即数 |
| `alu_a_sel` | 输入，1 位 | `0` 选 `rs1_data`，`1` 选 `pc` |
| `alu_b_sel` | 输入，1 位 | `0` 选 `rs2_data`，`1` 选 `imm` |
| `alu_a`、`alu_b` | 输出，32 位 | 分别接 ALU 的 A、B 输入 |

```verilog
assign alu_a = alu_a_sel ? pc  : rs1_data;
assign alu_b = alu_b_sel ? imm : rs2_data;
```

本项目 10 条必做指令的 `alu_a_sel` 固定为 `0`，A 端的 PC 路径为后续扩展保留。`add`、`sub`、`and`、`or`、`beq`、`bne` 的 B 端取 `rs2_data`。`addi`、`lw`、`sw` 的 B 端取 `imm`。执行 `sw` 时，ALU 将 `rs1_data` 与 `imm` 相加得到访问地址，实际写入数据存储器的值由 `rs2_data` 直接提供。

## 写回选择 `wbmux`

`wb_sel` 为 2 位输入，`alu_result`、`mem_rdata`、`pc_plus4` 为 32 位输入。组合逻辑通过 `case (wb_sel)` 驱动输出 `wb_data`，其输出接寄存器堆的 `rd_data`。控制单元通过 `reg_write` 控制寄存器堆的写使能。

| `wb_sel` | `wb_data` 来源 | 指令用途 |
| --- | --- | --- |
| `00` | `alu_result` | `add`、`sub`、`and`、`or`、`addi` 写回 ALU 结果 |
| `01` | `mem_rdata` | `lw` 写回数据存储器读出的字 |
| `10` | `pc_plus4` | `jal` 写回当前指令地址加 4 |
| `11` | `32'b0` | 保留编码，由 `default` 分支输出零 |

执行 `jal` 时，`next_pc` 另行计算跳转目标，`wbmux` 负责传递 `PC + 4`。`sw`、`beq` 和 `bne` 的 `reg_write` 为 `0`，寄存器堆在这些指令期间禁止写入。

## 单元测试

Vivado XSim 2025.2 的两组自检测试均通过，每组覆盖 4 个选择编码。测试平台按 10 ns 间隔切换选择信号，通过 `!==` 比较输出和预期值，失败时打印仿真时间、选择值、预期值和实际值。

[`tb_opmux.v`](../../sim/tb_opmux.v) 固定 `rs1_data = 0x00000100`、`rs2_data = 0x0000002A`、`pc = 0x00000020`、`imm = 0xFFFFFFFC`，逐组检查两路输出。

| `{alu_a_sel, alu_b_sel}` | `alu_a` | `alu_b` |
| --- | --- | --- |
| `00` | `0x00000100` | `0x0000002A` |
| `01` | `0x00000100` | `0xFFFFFFFC` |
| `10` | `0x00000020` | `0x0000002A` |
| `11` | `0x00000020` | `0xFFFFFFFC` |

[`tb_wbmux.v`](../../sim/tb_wbmux.v) 给三个数据输入设置不同的值，波形中的 `wb_data` 依次如下。

| 仿真区间 | `wb_sel` | `wb_data` |
| --- | --- | --- |
| `0–10 ns` | `00` | `0x00000104` |
| `10–20 ns` | `01` | `0x0000002A` |
| `20–30 ns` | `10` | `0x00000024` |
| `30–40 ns` | `11` | `0x00000000` |

```text
PASS tb_opmux: all 4 selector combinations
PASS tb_wbmux: all 4 writeback selections
```

整机指令的执行结果见[全程序测试与验证](08_全程序测试与验证.md)。
