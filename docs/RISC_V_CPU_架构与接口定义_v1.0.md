# RISC-V 单周期 CPU 架构与模块接口定义

**版本**：v1.0（接口冻结稿）  
**日期**：2026-12-01  
**适用**：数据通路组 A–E、控制与集成组 1–8、仿真与验证组  
**指令集**：`add`、`sub`、`and`、`or`、`addi`、`lw`、`sw`、`beq`、`bne`、`jal`  
**实现**：Verilog-2001，32 位，单周期，哈佛结构，Vivado 仿真

> 本文件是组内唯一的接口契约。代码与本文冲突时，以本文为准；确需改动时，先改文档、再改代码，并通知两个组。
>
> **版本口径（2026-12-22）**：本文是 **v1.0 必做基线**（10 条指令、`cpu` 原 5 个顶层端口）。当前 main 另含**可选 v1.1 MMIO 扩展**（`rtl/mmio.v`、`mmio_out[31:0]`），由 `docs/MMIO输出寄存器_扩展说明.md` 定义；该扩展不改变本文的必做要求，评测与验收仍以本文为基线。

---

## 0. 先拍板：6 个必须统一的决定

| # | 事项 | 本规范的决定 | 不统一会出什么问题 |
|---|---|---|---|
| 1 | 文件命名 | `pc.v`、`control.v`、`cpu.v`、`tb_cpu.v`；**新增 `next_pc.v`** | 图 2 写的 `pc_reg.v`、`decoder.v`、`cpu_top.v`、`tb_cpu_top.v` 与工程树对不上，最后合并时会出现两套文件 |
| 2 | 复位 | 全组统一 **`rst` 高有效、同步复位**；PC 复位为 `0x0000_0000` | 有人用 `rst_n`、有人用 `rst`，顶层一接就反相；异步/同步混用还会产生仿真与综合不一致 |
| 3 | 存储器 | 哈佛结构；IMEM/DMEM 各 `256 × 32 bit`；**IMEM 异步读；DMEM 异步读、同步写** | 若 IMEM 加时钟变成同步读，PC 和 `instr` 会差一拍，取指全错 |
| 4 | 停机方式 | 程序最后一条固定为 `jal x0, 0`，机器码 `0000006f` | 10 条必做指令里没有 `ecall/ebreak`，需要一个不扩指令集的停机约定 |
| 5 | 译码归属 | **#2 是 `control.v` 唯一写入者**；#3 交“5 条指令的 case 补丁 + 独立 TB” | 两人同时改一个 `case`，合并时极易丢信号、重复 default |
| 6 | 顶层归属 | **#5 是 `cpu.v` 唯一写入者**；#6 交“接线补丁 + 定向 TB” | 顶层是冲突最高发区；两人各接各的线，最后没人能说清哪版是对的 |

**一句话架构**：`pc → imem → control/regfile/immgen → opmux → alu → dmem/wbmux → regfile`，`next_pc` 根据 `zero/branch/jump` 产生下一拍 PC；所有组合逻辑在一拍内稳定，PC 和寄存器堆在时钟上升沿更新。

---

## 1. 总体架构

### 1.1 设计约束

| 项目 | 约定 |
|---|---|
| 数据宽度 | 32 位（XLEN=32） |
| 指令数 | 必做 10 条；不实现流水线、异常、中断、MMU、Cache |
| 结构 | 单周期；指令存储器与数据存储器分开（哈佛） |
| 指令地址 | 字节地址，PC 复位为 0；顺序执行 `PC+4` |
| 数据访问 | 只支持 `lw/sw` 整字访问，地址必须 4 字节对齐 |
| 语言 | Verilog-2001；不使用 SystemVerilog 的 `logic/always_comb/interface` |
| 工具 | Vivado Simulator；RTL 中不加仿真延迟 `#` |

### 1.2 接口级数据通路

![RISC-V 单周期 CPU 接口级数据通路](architecture_v1.png)

图中实线是数据/地址，虚线是控制信号。控制信号的具体编码见第 6 节；顶层实例名和逐根接线见第 7 节。

### 1.3 五类指令的数据流

| 类型 | 指令 | 关键路径 | 写回来源 |
|---|---|---|---|
| R 型 | `add/sub/and/or` | `regfile → opmux(B=rs2) → alu → wbmux` | ALU 结果 |
| I 型运算 | `addi` | `regfile + imm → opmux(B=imm) → alu → wbmux` | ALU 结果 |
| Load | `lw` | `regfile + imm → alu 得地址 → dmem → wbmux` | DMEM 读数据 |
| Store | `sw` | `regfile + imm → alu 得地址；rs2 → dmem.wdata` | 不写回 |
| 条件分支 | `beq/bne` | `regfile → alu 做减法 → zero → next_pc` | 不写回 |
| 无条件跳转 | `jal` | `pc + J-imm → next_pc；pc + 4 → wbmux` | `PC+4` |

### 1.4 “单周期”的准确含义

- 一条指令的所有组合逻辑在一个时钟周期内完成；周期边界在 **上升沿**。
- 上升沿同时发生：`PC <= pc_next`、`regfile` 写入、`dmem` 写入。
- 指令存储器、寄存器堆读口、DMEM 读口都是组合逻辑，不额外打拍。
- 因此 `pc` 和 `instr` 在同一拍有效；`instr` 的 `rs1/rs2/rd` 直接由位段得到。
- 不允许在 `cpu.v` 里为了“看起来整齐”给数据通路加寄存器；那会把单周期变成多周期。

---

## 2. 全局约定（冻结）

### 2.1 命名与代码风格

| 项目 | 约定 |
|---|---|
| 文件/模块名 | 全小写，文件名与模块名一致，例如 `alu.v` 里只能是 `module alu` |
| 端口连接 | **一律使用具名连接** `.port(signal)`，禁止按位置连接 |
| 组合逻辑 | `always @(*)`，入口先给所有输出默认值，禁止推导出锁存器 |
| 时序逻辑 | `always @(posedge clk)`，一律使用非阻塞赋值 `<=` |
| 常量 | 使用 `localparam`；不要在多处手写含义不明的 `3'b010` |
| 位宽 | 显式写位宽，例如 `32'd4`、`5'd0`；避免未定宽常量 |
| 仿真时间 | Testbench 文件头统一写 `` `timescale 1ns/1ps ``；RTL 中不写延时 `#` |
| 隐式线网 | 建议在文件头写 `` `default_nettype none ``，文件尾恢复 `` `default_nettype wire ``，让端口/信号拼写错误在编译期暴露 |
| 层次化引用 | 只允许 Testbench 使用 `dut.u_xxx.yyy`；RTL 内部禁止跨模块层次引用 |

### 2.2 时钟与复位

| 信号 | 方向 | 约定 |
|---|---|---|
| `clk` | 全局 | 单时钟；TB 默认周期 20 ns（50 MHz），仅用于行为仿真 |
| `rst` | 全局 | **高有效、同步复位**；只在 `posedge clk` 内判断 |
| 复位值 | — | `PC=0x0000_0000`；`regfile` 32 个寄存器全部清 0；`x0` 恒为 0 |
| 复位时长 | — | TB 至少保持 2 个上升沿，再在下降沿撤销 |
| 存储器复位 | — | IMEM/DMEM **不设复位端口**；上电时初始化，DMEM 清零，IMEM 用 `$readmemh` 装载 |

> 统一写 `rst`，不要出现 `rst_n`。如果开发板按键是低有效，只在最外层板级文件反相，CPU 内部不变。

### 2.3 数据与地址

- 所有数据、地址、指令均为 32 位。
- 寄存器地址 5 位：`rs1=instr[19:15]`、`rs2=instr[24:20]`、`rd=instr[11:7]`。
- 指令字段：`opcode=instr[6:0]`、`funct3=instr[14:12]`、`funct7=instr[31:25]`。
- 地址是**字节地址**；`lw/sw` 只用字地址，`addr[1:0]` 必须为 `00`。
- RISC-V 为小端；本设计只做整字读写，字节序不影响结果，但报告中按小端描述。
- 32 位加法自然回绕；不产生溢出异常。

### 2.4 存储器模型与地址映射

| 区域 | 地址范围 | 容量 | 用途 |
|---|---|---|---|
| IMEM | `0x0000_0000–0x0000_03FF` | 256 × 32 bit = 1 KiB | 指令，PC 寻址 |
| DMEM | `0x0000_0000–0x0000_03FF` | 256 × 32 bit = 1 KiB | 数据，`lw/sw` 寻址 |
| 代码约定区 | `0x0000_0000–0x0000_00FF` | 64 条指令 | 测试程序代码 |
| 数据约定区 | `0x0000_0100–0x0000_03FF` | 192 个字 | 测试数据、`sw/lw` 目标 |

说明：

1. IMEM 和 DMEM 是两个独立的地址空间，数值范围相同不冲突。
2. 代码/数据分区只是**软件约定**，方便写测试程序；硬件不检查越界重叠。
3. 存储器内部字索引统一为 `addr[9:2]`；`addr[31:10] != 0` 视为越界。
4. 越界或未对齐时：读返回 `0`，写忽略；TB 应把这种情况判为错误，不能依赖硬件兜底。

### 2.5 程序装载与停机

- IMEM 通过参数 `INIT_FILE` 调用 `$readmemh`，默认路径：`program/test_program.hex`。
- HEX 格式：**每行一个 8 位十六进制字，不带 `0x`、不带行内注释**；从地址 0 开始按行装入。
- 汇编源文件：`program/test_program.asm`；机器码：`program/test_program.hex`；预期结果：`program/expected_results.md`。
- 最后一条指令固定为：

```asm
jal x0, 0        # 机器码 0000006f，原地跳转，作为停机标记
```

- `tb_cpu.v` 检测到 `instr == 32'h0000_006F` 后，再等一个上升沿，确认 `pc` 不变，然后结束仿真；同时设 `MAX_CYCLES` 超时保护。
- 这样不需要新增 `ecall/ebreak`，也不会把全 0 的未初始化存储器误当成正常指令。

### 2.6 `x0` 与读写时序

- `x0` 读恒为 0；写 `x0` 被忽略，`regfile` 内部也不允许写 `regs[0]`。
- `regfile` 是“**读旧写新**”：同一拍内读 `rd` 和写 `rd`，读口看到的是写之前的旧值；上升沿之后新值才可见。
  - 这正是 `addi x5, x5, 1` 能正确工作的原因：ALU 用旧 `x5`，上升沿写回新 `x5`。
- `dmem` 是“异步读、同步写”：`sw` 在上升沿写入；下一条 `lw` 在下一拍读到新值。
- `pc` 在上升沿更新；由于 IMEM 是异步读，下一拍 `instr` 立即对应新 PC，不会差拍。

---

## 3. 工程结构、命名映射与文件所有权

### 3.1 推荐目录树

```text
RISC_V_CPU/
├── rtl/
│   ├── alu.v
│   ├── regfile.v
│   ├── immgen.v
│   ├── dmem.v
│   ├── opmux.v
│   ├── wbmux.v
│   ├── imem.v
│   ├── control.v
│   ├── pc.v
│   ├── next_pc.v          # 新增：图 2 第 4 人的 next_pc_logic.v
│   └── cpu.v
├── sim/
│   ├── tb_alu.v
│   ├── tb_regfile.v
│   ├── tb_immgen.v
│   ├── tb_dmem.v
│   ├── tb_opmux.v
│   ├── tb_wbmux.v
│   ├── tb_control.v
│   ├── tb_pc.v
│   ├── tb_imem.v
│   ├── tb_next_pc.v
│   ├── tb_control_mem.v       # #3 的 5 条指令定向 TB
│   ├── tb_cpu_mem_branch.v    # #6 的访存/分支/jal 定向 TB
│   └── tb_cpu.v
├── program/
│   ├── test_program.asm
│   ├── test_program.hex
│   └── expected_results.md
└── report/
    ├── 设计说明/
    └── 仿真结果/
```

**为什么必须加 `next_pc.v`**：图 2 第 4 人明确要写 `next_pc_logic.v`，但原工程树里没有这个文件。若把它塞进 `pc.v`，会和 #1 抢文件；塞进 `cpu.v`，会和 #5/#6 抢顶层。单独成文件是唯一不冲突的落点。

### 3.2 图 1/图 2 名称 → 本规范文件名

| 图中的叫法 | 本规范文件 | 处理 |
|---|---|---|
| `pc_reg.v` | `rtl/pc.v` | 改名；只放 PC 寄存器 |
| `imem.v` | `rtl/imem.v` | 不变 |
| `decoder.v` | `rtl/control.v` | 改名；#2 唯一维护 |
| `next_pc_logic.v` | `rtl/next_pc.v` | 改名并加入工程树 |
| `cpu_top.v` | `rtl/cpu.v` | 改名；#5 唯一维护 |
| `tb_cpu_top.v` | `sim/tb_cpu.v` | 改名；#7 唯一维护 |
| `test_program` | `program/test_program.asm` + `.hex` | 拆成源码与机器码 |
| — | `program/expected_results.md` | 新增；#8 维护 |

### 3.3 文件所有权（唯一写入者）

| 文件 | 唯一写入者 | 主要贡献/评审 | 备注 |
|---|---|---|---|
| `rtl/alu.v`、`sim/tb_alu.v` | A | 全体评审 | 加减与位运算、地址加法 |
| `rtl/regfile.v`、`sim/tb_regfile.v` | B | 全体评审 | 双读单写、`x0`、复位 |
| `rtl/immgen.v`、`sim/tb_immgen.v` | C | 全体评审 | I/S/B/J 提取与符号扩展 |
| `rtl/dmem.v`、`sim/tb_dmem.v` | D | #6 联调 | 字地址转换、读写、越界/对齐 |
| `rtl/opmux.v`、`rtl/wbmux.v`、对应 TB | E | 全体评审 | 两个选择器 + 数据通路图 |
| `rtl/pc.v`、`rtl/imem.v`、对应 TB | 1 | #5/#7 联调 | 复位、PC 更新、程序装载 |
| `rtl/control.v`、`sim/tb_control.v` | **2** | **3 提供 5 条指令补丁与 `tb_control_mem.v`** | #3 不直接改 `control.v` |
| `rtl/next_pc.v`、`sim/tb_next_pc.v` | 4 | #6/#7 联调 | 顺序、分支、跳转目标 |
| `rtl/cpu.v` | **5** | **6 提供接线补丁与 `tb_cpu_mem_branch.v`** | #6 不直接改 `cpu.v` |
| `sim/tb_cpu.v` | 7 | #8 提供程序/预期，验证组复核 | 时钟、复位、自动检查 |
| `program/test_program.*`、`expected_results.md` | 8 | #3/#7 提供用例，验证组复核 | 汇编、机器码、预期表 |
| 回归脚本、覆盖矩阵、独立参考模型 | 验证组 | 全体评审 | 不直接改 RTL |

### 3.4 并行开发与合并规则

1. **一个文件同一时间只有一个写入者**。需要别人改，走“补丁 + 评审”，不要直接编辑。
2. **顶层只由 #5 合并**；#6 的接线改动以 patch/代码片段 + 定向 TB 的形式提交。
3. **`control.v` 只由 #2 合并**；#3 提交：
   - `lw/sw/beq/bne/jal` 五个 `case` 分支的补丁；
   - `sim/tb_control_mem.v`，逐条检查这 5 条指令的全部控制信号；
   - #2 合并后，两人一起跑 `tb_control.v` 和 `tb_control_mem.v`。
4. **先骨架、后实现**：#5 先按本文端口建一个可编译的空骨架（输出默认 0），所有人从骨架开始填，避免端口名各写各的。
5. **每次合并必须编译**：`xvlog` 全工程通过后再提交；不允许“先交、回头再修编译”。
6. **具名连接**：所有实例必须 `.port(signal)`；位置连接是顶层接错线的头号原因。
7. **不要为了让自己 TB 通过而改别人模块**；发现接口/行为不一致，先在群里报“文件 + 信号 + 期望/实际 + 复现用例”。

### 3.5 接口变更流程

任何端口名、位宽、方向、控制编码、复位极性、存储器映射的改动，都按下面流程：

1. 提出人写清：改什么、为什么、影响哪些文件和 TB。
2. 数据通路组 + 控制与集成组各确认一次；#5/#7 评估联调影响。
3. 更新本文档，版本号 `v1.0 → v1.1`，在附录 B 记录。
4. 跑全部单元 TB + 两条 `addi` 冒烟测试；通过后才允许合并。
5. 在群里公告“接口 v1.1 生效”，所有人拉最新代码。

---

## 4. 数据通路组模块接口

> 本节所有模块均为 **Verilog-2001**；除特别说明外，组合逻辑无 `clk/rst`。端口表的方向以模块本身为准。

### 4.1 ALU（负责人 A）

**职责**：完成 `add/sub/and/or` 和访存地址加法；输出 `zero` 供分支使用。不负责立即数生成、不负责写回选择。

| 端口 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `a` | input | 32 | 操作数 A，通常来自 `rs1_data` |
| `b` | input | 32 | 操作数 B，来自 `rs2_data` 或 `imm` |
| `alu_op` | input | 3 | 操作选择，见 6.1 |
| `result` | output | 32 | 运算结果 |
| `zero` | output | 1 | `result == 0` 时为 1 |

```verilog
module alu (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [2:0]  alu_op,
    output reg  [31:0] result,
    output wire        zero
);
```

**行为要点**：

- `ALU_ADD=000`：`result = a + b`，用于 R 型加、`addi`、`lw/sw` 地址。
- `ALU_SUB=001`：`result = a - b`，用于 R 型减和 `beq/bne` 比较。
- `ALU_AND=010`、`ALU_OR=011`：按位运算。
- 其余编码保留，`result` 默认 0，避免锁存/X 传播。
- `zero = (result == 32'b0)`；分支时 `a=rs1_data`、`b=rs2_data`，所以 `zero=1` 表示相等。
- 纯组合逻辑，不写 `always @(posedge clk)`。

**验证要点**：4 种运算、`zero` 的 0/1 两种情况、`0xFFFFFFFF+1` 回绕、负数减法、位运算全 0/全 1。

### 4.2 寄存器堆（负责人 B）

**职责**：32 个 32 位寄存器；两个组合读口、一个同步写口；`x0` 恒 0；同步复位清零。

| 端口 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `clk` | input | 1 | 上升沿写 |
| `rst` | input | 1 | 高有效同步复位，清零全部寄存器 |
| `rs1_addr` | input | 5 | 读口 1 地址 |
| `rs2_addr` | input | 5 | 读口 2 地址 |
| `rs1_data` | output | 32 | 读口 1 数据 |
| `rs2_data` | output | 32 | 读口 2 数据 |
| `we` | input | 1 | 写使能，接 `control.reg_write` |
| `rd_addr` | input | 5 | 写地址，接 `instr[11:7]` |
| `rd_data` | input | 32 | 写数据，接 `wbmux.wb_data` |

```verilog
module regfile (
    input  wire        clk,
    input  wire        rst,
    input  wire [4:0]  rs1_addr,
    input  wire [4:0]  rs2_addr,
    output wire [31:0] rs1_data,
    output wire [31:0] rs2_data,
    input  wire        we,
    input  wire [4:0]  rd_addr,
    input  wire [31:0] rd_data
);
```

**行为要点**：

- 上升沿：`if (rst)` 全部寄存器清 0；`else if (we && rd_addr != 5'd0)` 写入。
- 内部数组名固定为 `regs`（`reg [31:0] regs [0:31]`），供 `tb_cpu` 做 `dut.u_regfile.regs[i]` 观察；不要改名。
- 读口用连续赋值：`rs1_data = (rs1_addr == 0) ? 0 : regs[rs1_addr];`，`rs2` 同理。
- 写 `x0` 被忽略；读 `x0` 恒 0，不依赖 `regs[0]` 的存储值。
- **读旧写新**：同一拍读写同一地址，读口返回旧值；上升沿后新值可见。不要写成“写口直通读口”的组合旁路，否则 `addi x5,x5,1` 会用到新值。
- 复位优先级高于写使能。

**验证要点**：复位后全 0；写 `x0` 无效；两个读口独立；写后下一拍读到新值；同一拍读写同一地址读到旧值；连续写不同寄存器。

### 4.3 立即数生成（负责人 C）

**职责**：从 32 位指令中提取 I/S/B/J 型立即数，完成拼接和符号扩展。纯组合逻辑。

| 端口 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `instr` | input | 32 | 当前指令 |
| `imm_sel` | input | 2 | `00=I, 01=S, 10=B, 11=J` |
| `imm` | output | 32 | 符号扩展后的立即数 |

```verilog
module immgen (
    input  wire [31:0] instr,
    input  wire [1:0]  imm_sel,
    output reg  [31:0] imm
);
```

**精确位拼接（必须逐位一致）**：

```verilog
wire [31:0] imm_i = {{20{instr[31]}}, instr[31:20]};
wire [31:0] imm_s = {{20{instr[31]}}, instr[31:25], instr[11:7]};
wire [31:0] imm_b = {{19{instr[31]}}, instr[31], instr[7],
                     instr[30:25], instr[11:8], 1'b0};
wire [31:0] imm_j = {{11{instr[31]}}, instr[31], instr[19:12],
                     instr[20], instr[30:21], 1'b0};
```

| 类型 | 位拼接 | 说明 |
|---|---|---|
| I | `{{20{instr[31]}}, instr[31:20]}` | `addi/lw` 的 12 位立即数 |
| S | `{{20{instr[31]}}, instr[31:25], instr[11:7]}` | `sw` 的 12 位立即数 |
| B | `{{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0}` | 13 位分支偏移，最低位 0 |
| J | `{{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0}` | 21 位跳转偏移，最低位 0 |

**行为要点**：

- 必须做**符号扩展**：负数偏移（如 `addi x5,x0,-1`、`lw x6,-4(x5)`）要得到 `0xFFFF_FFFF` 一类结果。
- B/J 型最低位强制 0；测试程序所有跳转目标 4 字节对齐。
- `imm_sel` 默认分支给 `imm_i` 或 0，避免组合逻辑产生锁存器。
- 不负责判断指令类型；`imm_sel` 由 `control` 给出。

**验证要点**：I/S/B/J 各取正数、负数、最大/最小边界；逐位核对 B/J 的位序；确认 `imm[1:0]` 在 B/J 下为 0。

### 4.4 数据存储器（负责人 D）

**职责**：`lw/sw` 的数据存储；字节地址到字索引的转换；异步读、同步写；越界/未对齐兜底。

| 端口 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `clk` | input | 1 | 上升沿写 |
| `re` | input | 1 | 读使能，接 `control.mem_read` |
| `we` | input | 1 | 写使能，接 `control.mem_write` |
| `addr` | input | 32 | 字节地址，接 `alu.result` |
| `wdata` | input | 32 | 写数据，接 `regfile.rs2_data` |
| `rdata` | output | 32 | 读数据 |

```verilog
module dmem (
    input  wire        clk,
    input  wire        re,
    input  wire        we,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    output wire [31:0] rdata
);
```

**行为要点**：

- 深度 256，字索引 `addr[9:2]`；有效范围 `0x0000_0000–0x0000_03FF`。
- 内部数组名固定为 `mem`（`reg [31:0] mem [0:255]`），供 `tb_cpu` 做 `dut.u_dmem.mem[i]` 观察；不要改名。
- 读：`rdata = (re && in_range && aligned) ? mem[addr[9:2]] : 32'b0;`，组合逻辑，不等到时钟沿。
- 写：`always @(posedge clk) if (we && in_range && aligned) mem[addr[9:2]] <= wdata;`
- `in_range = (addr < 32'h0000_0400)`；`aligned = (addr[1:0] == 2'b00)`。
- 无复位端口；上电 `initial` 清零，保证未写先读得到 0 而不是 X。
- `re` 与 `we` 不应同时为 1；若同时为 1，写仍会在上升沿生效，读口在该拍组合读出的是写之前的旧值，边沿后才变成新值。控制逻辑保证二者不同时为 1。
- 写数据必须接 `rs2_data`，**不是** `alu.result`，也不是 `alu_b`（`alu_b` 在 `sw` 时是立即数）。

**验证要点**：写后读、连续写、读使能为 0 返回 0、未对齐地址、越界地址、`sw` 后下一拍 `lw` 同地址、写数据与地址不串。

### 4.5 操作数选择（负责人 E）

**职责**：为 ALU 选择 A/B 输入。A 端默认 `rs1`，B 端在 `rs2/imm` 之间选择。

| 端口 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `rs1_data` | input | 32 | 寄存器读口 1 |
| `rs2_data` | input | 32 | 寄存器读口 2 |
| `pc` | input | 32 | 当前 PC，保留给后续 `AUIPC` 扩展 |
| `imm` | input | 32 | 立即数 |
| `alu_a_sel` | input | 1 | 0=`rs1_data`，1=`pc` |
| `alu_b_sel` | input | 1 | 0=`rs2_data`，1=`imm` |
| `alu_a` | output | 32 | ALU A 输入 |
| `alu_b` | output | 32 | ALU B 输入 |

```verilog
module opmux (
    input  wire [31:0] rs1_data,
    input  wire [31:0] rs2_data,
    input  wire [31:0] pc,
    input  wire [31:0] imm,
    input  wire        alu_a_sel,
    input  wire        alu_b_sel,
    output wire [31:0] alu_a,
    output wire [31:0] alu_b
);
```

**行为要点**：

- `alu_a = alu_a_sel ? pc : rs1_data;`
- `alu_b = alu_b_sel ? imm : rs2_data;`
- 本 10 条指令中 `alu_a_sel` 恒为 0；A 端保留 2:1 选择器是为后续 `AUIPC` 之类扩展，当前不接 `pc` 也能工作。
- `beq/bne` 必须选 `rs2_data`（`alu_b_sel=0`），让 ALU 做 `rs1-rs2`；如果误选 `imm`，比较对象就变成立即数。
- `addi/lw/sw` 选 `imm`（`alu_b_sel=1`）；R 型选 `rs2_data`。
- `jal` 不使用 ALU，选择值无所谓；控制给安全默认。

**验证要点**：4 种 `alu_a_sel/alu_b_sel` 组合；确认 `sw` 的 B 端是立即数、分支的 B 端是 `rs2`。

### 4.6 写回选择（负责人 E）

**职责**：在 ALU 结果、DMEM 读数据、`PC+4` 之间选择写回值。

| 端口 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `alu_result` | input | 32 | ALU 结果 |
| `mem_rdata` | input | 32 | DMEM 读数据 |
| `pc_plus4` | input | 32 | 当前指令的 `PC+4` |
| `wb_sel` | input | 2 | `00=ALU, 01=MEM, 10=PC+4, 11=0` |
| `wb_data` | output | 32 | 写回数据 |

```verilog
module wbmux (
    input  wire [31:0] alu_result,
    input  wire [31:0] mem_rdata,
    input  wire [31:0] pc_plus4,
    input  wire [1:0]  wb_sel,
    output reg  [31:0] wb_data
);
```

**行为要点**：

- `00`：R 型/`addi` 的 ALU 结果。
- `01`：`lw` 的 DMEM 读数据。
- `10`：`jal` 的链接值，必须是**当前 jal 指令的 `PC+4`**，不是跳转目标。
- `11`：保留，输出 0；`reg_write=0` 时选择值无所谓，但仍给默认值避免 X。
- 纯组合逻辑。

**验证要点**：4 个选择值；`jal` 的写回值是否等于 `jal` 地址 +4；`lw` 是否选 DMEM 而不是 ALU。

---

## 5. 控制与集成组模块接口

### 5.1 PC 寄存器（负责人 1）

**职责**：只做 PC 的时序寄存；下一地址逻辑全部在 `next_pc.v`，不要塞进本模块。

| 端口 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `clk` | input | 1 | 上升沿更新 |
| `rst` | input | 1 | 高有效同步复位，PC 清 0 |
| `pc_next` | input | 32 | 来自 `next_pc` |
| `pc` | output | 32 | 当前 PC |

```verilog
module pc (
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] pc_next,
    output reg  [31:0] pc
);
```

**行为**：`always @(posedge clk) if (rst) pc <= 32'h0000_0000; else pc <= pc_next;`

**验证要点**：复位后 PC=0；每个上升沿装入 `pc_next`；没有使能时也持续更新；不要出现组合环。

### 5.2 指令存储器（负责人 1）

**职责**：按 PC 异步读出 32 位指令；上电装载测试程序。**无时钟、无复位端口**。

| 端口 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `addr` | input | 32 | PC 字节地址 |
| `instr` | output | 32 | 当前指令 |

```verilog
module imem #(
    parameter INIT_FILE = "program/test_program.hex"
) (
    input  wire [31:0] addr,
    output wire [31:0] instr
);
```

**行为要点**：

- 深度 256，字索引 `addr[9:2]`；有效范围 `0x0000_0000–0x0000_03FF`。
- 内部数组名固定为 `mem`（`reg [31:0] mem [0:255]`），便于 `tb_imem` 观察。
- `assign instr = (addr < 32'h0000_0400) ? mem[addr[9:2]] : 32'b0;`
- `initial` 先把 256 个字清零，再 `$readmemh(INIT_FILE, mem);`，避免文件较短时尾部是 X。
- **不要加 `clk` 做同步读**；否则 `pc` 与 `instr` 差一拍，第一条指令就错。
- 文件路径相对“仿真运行目录”。Vivado 下把仿真工作目录设为工程根目录，或在 Tcl 里先 `cd` 到根目录；不要写死某台电脑的绝对路径。
- 若文件没找到，Vivado 会告警，IMEM 全 0，`control.illegal=1`；这是路径问题的典型现象。

**验证要点**：PC=0/4/8 时读出 HEX 的前 3 个字；越界返回 0；改 `INIT_FILE` 能装载不同程序；无时钟仍能随 `addr` 变化。

### 5.3 统一译码器（负责人 2；#3 提供访存/控制流补丁）

**职责**：唯一译码模块，把 32 位指令翻译成第 6 节的全部控制信号。纯组合逻辑，无 `clk/rst`。

| 端口 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `instr` | input | 32 | 当前指令 |
| `alu_op` | output | 3 | ALU 操作 |
| `alu_a_sel` | output | 1 | ALU A 选择 |
| `alu_b_sel` | output | 1 | ALU B 选择 |
| `imm_sel` | output | 2 | 立即数类型 |
| `reg_write` | output | 1 | 寄存器写使能 |
| `wb_sel` | output | 2 | 写回来源 |
| `mem_read` | output | 1 | DMEM 读使能 |
| `mem_write` | output | 1 | DMEM 写使能 |
| `branch` | output | 1 | 条件分支指令标志 |
| `branch_ne` | output | 1 | 0=`beq`，1=`bne`；仅 `branch=1` 时有效 |
| `jump` | output | 1 | `jal` 标志 |
| `illegal` | output | 1 | 非法/未实现指令，仅用于仿真诊断 |

```verilog
module control (
    input  wire [31:0] instr,
    output reg  [2:0]  alu_op,
    output reg         alu_a_sel,
    output reg         alu_b_sel,
    output reg  [1:0]  imm_sel,
    output reg         reg_write,
    output reg  [1:0]  wb_sel,
    output reg         mem_read,
    output reg         mem_write,
    output reg         branch,
    output reg         branch_ne,
    output reg         jump,
    output reg         illegal
);
```

**分工约定**：

- #2 维护 `control.v` 主体：`add/sub/and/or/addi`、默认值、非法指令处理。
- #3 实现 `lw/sw/beq/bne/jal` 的 5 个 `case` 分支，以补丁形式交给 #2 合并；同时提交 `sim/tb_control_mem.v`。
- 合并后 #2 是唯一写入者；#3 只做评审和定向验证，避免两人同时改同一 `case`。

**行为要点**：

- 所有输出在 `always @(*)` 开头给默认值；每个合法指令显式赋值；非法指令统一安全值。
- `illegal=1` 时：`reg_write/mem_read/mem_write/branch/branch_ne/jump` 全部清 0，PC 顺序 +4；不写寄存器、不写内存、不跳转。
- `illegal` 只做诊断，不实现异常 trap；TB 发现 `illegal=1` 应报错。
- `control` 不输出 `rs1/rs2/rd` 地址；这三个地址由 `cpu.v` 直接从 `instr` 位段切出，减少端口和接错机会。

### 5.4 下一地址逻辑（负责人 4）

**职责**：计算 `PC+4`、分支目标、`jal` 目标，并选择下一拍 PC。纯组合逻辑。

| 端口 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `pc` | input | 32 | 当前 PC |
| `imm` | input | 32 | B 型或 J 型立即数 |
| `zero` | input | 1 | ALU 减法结果是否为 0 |
| `branch` | input | 1 | 当前是 `beq/bne` |
| `branch_ne` | input | 1 | 0=`beq`，1=`bne` |
| `jump` | input | 1 | 当前是 `jal` |
| `pc_plus4` | output | 32 | `pc + 4`，供 `jal` 写回 |
| `pc_next` | output | 32 | 下一拍 PC |

```verilog
module next_pc (
    input  wire [31:0] pc,
    input  wire [31:0] imm,
    input  wire        zero,
    input  wire        branch,
    input  wire        branch_ne,
    input  wire        jump,
    output wire [31:0] pc_plus4,
    output wire [31:0] pc_next
);
```

**行为要点**：

```verilog
wire branch_taken = branch && (branch_ne ? ~zero : zero);
assign pc_plus4 = pc + 32'd4;
assign pc_next  = (jump || branch_taken) ? (pc + imm) : pc_plus4;
```

- `beq`：`branch=1, branch_ne=0`，`zero=1` 时跳转。
- `bne`：`branch=1, branch_ne=1`，`zero=0` 时跳转。
- `jal`：`jump=1`，目标 `pc + J-imm`；同时输出 `pc_plus4` 作为链接值。
- 分支/跳转偏移都是相对**当前 PC**，不是相对 `PC+4`。
- 不实现 `jalr`；不要在这里加 `rs1 + imm` 的路径。
- `jump` 与 `branch_taken` 同时为 1 属于控制错误；本设计让 `jump` 优先，但 TB 应判错。

**验证要点**：`pc+4`；`beq` 相等/不等；`bne` 相等/不等；`jal` 正/负偏移；`pc_plus4` 与 `jal` 链接值；分支不跳时 PC+4。

### 5.5 顶层 `cpu.v`（负责人 5；#6 提供接线补丁）

**职责**：纯结构顶层，只做实例化和连线；不实现运算、不写译码 `case`、不写存储器行为。

| 端口 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `clk` | input | 1 | 全局时钟 |
| `rst` | input | 1 | 高有效同步复位 |
| `pc` | output | 32 | 当前 PC，供 TB/波形观察 |
| `instr` | output | 32 | 当前指令，供 TB/波形观察 |
| `illegal` | output | 1 | 译码非法标志，供 TB 检查 |

```verilog
module cpu (
    input  wire        clk,
    input  wire        rst,
    output wire [31:0] pc,
    output wire [31:0] instr,
    output wire        illegal
);
```

**固定实例名（TB 会按这些名字做层次化引用）**：

| 实例 | 模块 |
|---|---|
| `u_pc` | `pc` |
| `u_next_pc` | `next_pc` |
| `u_imem` | `imem` |
| `u_control` | `control` |
| `u_regfile` | `regfile` |
| `u_immgen` | `immgen` |
| `u_opmux` | `opmux` |
| `u_alu` | `alu` |
| `u_dmem` | `dmem` |
| `u_wbmux` | `wbmux` |

**给 TB 的观察约定**：

- `dut.u_regfile.regs[i]`：第 i 个寄存器。
- `dut.u_dmem.mem[i]`：第 i 个数据字。
- `dut.u_pc.pc`：PC 寄存器。
- 这些数组/实例名是验证接口的一部分；不要随意改名。确需改名时，同步修改 `tb_cpu.v` 并在接口变更记录中登记。

---

## 6. 控制信号编码与译码表

### 6.1 编码常量

```verilog
// ALU
localparam [2:0] ALU_ADD = 3'b000;
localparam [2:0] ALU_SUB = 3'b001;
localparam [2:0] ALU_AND = 3'b010;
localparam [2:0] ALU_OR  = 3'b011;

// 立即数类型
localparam [1:0] IMM_I = 2'b00;
localparam [1:0] IMM_S = 2'b01;
localparam [1:0] IMM_B = 2'b10;
localparam [1:0] IMM_J = 2'b11;

// 写回来源
localparam [1:0] WB_ALU = 2'b00;
localparam [1:0] WB_MEM = 2'b01;
localparam [1:0] WB_PC4 = 2'b10;
localparam [1:0] WB_ZERO = 2'b11;
```

### 6.2 译码键与数据通路选择

| 指令 | opcode | funct3 | funct7 | `alu_op` | `alu_a_sel` | `alu_b_sel` | `imm_sel` | `wb_sel` |
|---|---|---|---|---|---|---|---|---|
| `add` | `0110011` | `000` | `0000000` | `ADD(000)` | 0 | 0 | `I(00)*` | `ALU(00)` |
| `sub` | `0110011` | `000` | `0100000` | `SUB(001)` | 0 | 0 | `I(00)*` | `ALU(00)` |
| `and` | `0110011` | `111` | `0000000` | `AND(010)` | 0 | 0 | `I(00)*` | `ALU(00)` |
| `or` | `0110011` | `110` | `0000000` | `OR(011)` | 0 | 0 | `I(00)*` | `ALU(00)` |
| `addi` | `0010011` | `000` | — | `ADD(000)` | 0 | 1 | `I(00)` | `ALU(00)` |
| `lw` | `0000011` | `010` | — | `ADD(000)` | 0 | 1 | `I(00)` | `MEM(01)` |
| `sw` | `0100011` | `010` | — | `ADD(000)` | 0 | 1 | `S(01)` | `ALU(00)*` |
| `beq` | `1100011` | `000` | — | `SUB(001)` | 0 | 0 | `B(10)` | `ALU(00)*` |
| `bne` | `1100011` | `001` | — | `SUB(001)` | 0 | 0 | `B(10)` | `ALU(00)*` |
| `jal` | `1101111` | — | — | `ADD(000)*` | 0 | 0* | `J(11)` | `PC4(10)` |

`*` 表示该指令不使用此选择，但必须给安全值，不能留 X。`jal` 的 `alu_*` 不影响结果；`sw/beq/bne` 的 `wb_sel` 因 `reg_write=0` 也不影响结果。

### 6.3 写使能、访存与 PC 控制

| 指令 | `reg_write` | `mem_read` | `mem_write` | `branch` | `branch_ne` | `jump` | `illegal` |
|---|---|---|---|---|---|---|---|
| `add` | 1 | 0 | 0 | 0 | 0 | 0 | 0 |
| `sub` | 1 | 0 | 0 | 0 | 0 | 0 | 0 |
| `and` | 1 | 0 | 0 | 0 | 0 | 0 | 0 |
| `or` | 1 | 0 | 0 | 0 | 0 | 0 | 0 |
| `addi` | 1 | 0 | 0 | 0 | 0 | 0 | 0 |
| `lw` | 1 | 1 | 0 | 0 | 0 | 0 | 0 |
| `sw` | 0 | 0 | 1 | 0 | 0 | 0 | 0 |
| `beq` | 0 | 0 | 0 | 1 | 0 | 0 | 0 |
| `bne` | 0 | 0 | 0 | 1 | 1 | 0 | 0 |
| `jal` | 1 | 0 | 0 | 0 | 0 | 1 | 0 |
| 非法/默认 | 0 | 0 | 0 | 0 | 0 | 0 | 1 |

### 6.4 非法指令的安全默认

`control.v` 开头统一给默认值，`case` 只覆盖合法指令；未命中或字段不合法时置 `illegal=1`，并在末尾强制清掉所有写使能和跳转：

```verilog
// 默认值（每个输出都必须有）
alu_op    = ALU_ADD;
alu_a_sel = 1'b0;
alu_b_sel = 1'b0;
imm_sel   = IMM_I;
reg_write = 1'b0;
wb_sel    = WB_ALU;
mem_read  = 1'b0;
mem_write = 1'b0;
branch    = 1'b0;
branch_ne = 1'b0;
jump      = 1'b0;
illegal   = 1'b0;

case (instr[6:0])
    // ... 合法指令 ...
    default: illegal = 1'b1;
endcase

if (illegal) begin
    reg_write = 1'b0;
    mem_read  = 1'b0;
    mem_write = 1'b0;
    branch    = 1'b0;
    branch_ne = 1'b0;
    jump      = 1'b0;
end
```

**要判非法的字段**：

- R 型：`funct3/funct7` 不在表 6.2 的 4 种组合内。
- `addi`：`funct3 != 000`。
- `lw/sw`：`funct3 != 010`（本设计只做整字）。
- `beq/bne`：`funct3` 不是 `000/001`。
- 未知 `opcode`。
- `jal` 不检查 `funct3`（它是立即数的一部分）。

### 6.5 推荐的 `control.v` 参考骨架

> 这段是给 #2 的起点、给 #3 的补丁落点。最终以合并后的文件为准。

```verilog
module control (
    input  wire [31:0] instr,
    output reg  [2:0]  alu_op,
    output reg         alu_a_sel,
    output reg         alu_b_sel,
    output reg  [1:0]  imm_sel,
    output reg         reg_write,
    output reg  [1:0]  wb_sel,
    output reg         mem_read,
    output reg         mem_write,
    output reg         branch,
    output reg         branch_ne,
    output reg         jump,
    output reg         illegal
);

    localparam [2:0] ALU_ADD = 3'b000, ALU_SUB = 3'b001,
                     ALU_AND = 3'b010, ALU_OR  = 3'b011;
    localparam [1:0] IMM_I = 2'b00, IMM_S = 2'b01,
                     IMM_B = 2'b10, IMM_J = 2'b11;
    localparam [1:0] WB_ALU = 2'b00, WB_MEM = 2'b01,
                     WB_PC4 = 2'b10, WB_ZERO = 2'b11;

    wire [6:0] opcode = instr[6:0];
    wire [2:0] funct3 = instr[14:12];
    wire [6:0] funct7 = instr[31:25];

    always @(*) begin
        // 安全默认值
        alu_op    = ALU_ADD;
        alu_a_sel = 1'b0;
        alu_b_sel = 1'b0;
        imm_sel   = IMM_I;
        reg_write = 1'b0;
        wb_sel    = WB_ALU;
        mem_read  = 1'b0;
        mem_write = 1'b0;
        branch    = 1'b0;
        branch_ne = 1'b0;
        jump      = 1'b0;
        illegal   = 1'b0;

        case (opcode)
            7'b0110011: begin // R 型
                reg_write = 1'b1;
                wb_sel    = WB_ALU;
                case ({funct7, funct3})
                    10'b0000000_000: alu_op = ALU_ADD;
                    10'b0100000_000: alu_op = ALU_SUB;
                    10'b0000000_111: alu_op = ALU_AND;
                    10'b0000000_110: alu_op = ALU_OR;
                    default: illegal = 1'b1;
                endcase
            end

            7'b0010011: begin // addi
                if (funct3 == 3'b000) begin
                    reg_write = 1'b1;
                    alu_op    = ALU_ADD;
                    alu_b_sel = 1'b1;
                    imm_sel   = IMM_I;
                end else illegal = 1'b1;
            end

            7'b0000011: begin // lw
                if (funct3 == 3'b010) begin
                    reg_write = 1'b1;
                    alu_op    = ALU_ADD;
                    alu_b_sel = 1'b1;
                    imm_sel   = IMM_I;
                    mem_read  = 1'b1;
                    wb_sel    = WB_MEM;
                end else illegal = 1'b1;
            end

            7'b0100011: begin // sw
                if (funct3 == 3'b010) begin
                    alu_op    = ALU_ADD;
                    alu_b_sel = 1'b1;
                    imm_sel   = IMM_S;
                    mem_write = 1'b1;
                end else illegal = 1'b1;
            end

            7'b1100011: begin // beq / bne
                alu_op  = ALU_SUB;
                imm_sel = IMM_B;
                case (funct3)
                    3'b000: begin branch = 1'b1; branch_ne = 1'b0; end
                    3'b001: begin branch = 1'b1; branch_ne = 1'b1; end
                    default: illegal = 1'b1;
                endcase
            end

            7'b1101111: begin // jal
                reg_write = 1'b1;
                wb_sel    = WB_PC4;
                imm_sel   = IMM_J;
                jump      = 1'b1;
            end

            default: illegal = 1'b1;
        endcase

        if (illegal) begin
            reg_write = 1'b0;
            mem_read  = 1'b0;
            mem_write = 1'b0;
            branch    = 1'b0;
            branch_ne = 1'b0;
            jump      = 1'b0;
        end
    end
endmodule
```

### 6.6 译码常见错误

1. **分支时 `alu_b_sel=1`**：变成 `rs1` 和立即数比较，`beq/bne` 结果随机错。
2. **`sw` 的写回/写使能弄反**：`sw` 不该写寄存器，但必须写 DMEM。
3. **`jal` 的 `wb_sel` 选 ALU**：链接值变成无意义的 ALU 结果；必须选 `PC+4`。
4. **R 型不检查 `funct7`**：`sub` 和 `add` 都是 `funct3=000`，不查 `funct7` 会把 `sub` 当 `add`。
5. **`and/or` 的 `funct3` 写反**：`and=111`，`or=110`。
6. **`jal` 去检查 `funct3`**：`funct3` 位段是 J 型立即数的一部分，不是功能码。
7. **非法指令没有清写使能**：未知 opcode 可能误写寄存器/内存；必须先默认安全值，再在末尾统一清。

---

## 7. 顶层接线

### 7.1 固定信号名

`cpu.v` 内部统一使用下面这些名字；实例端口都接这些网线，方便 #5/#6 对照和 TB 观察。

> `pc`、`instr`、`illegal` 是 `cpu.v` 的输出端口，已在 5.5 声明；下面只列**内部网线**，落地时不要再重复声明这三个名字。

```verilog
wire [31:0] pc_next, pc_plus4;
wire [31:0] rs1_data, rs2_data, imm;
wire [31:0] alu_a, alu_b, alu_result;
wire        alu_zero;
wire [31:0] mem_rdata, wb_data;
wire [4:0]  rs1_addr, rs2_addr, rd_addr;

wire [2:0]  alu_op;
wire        alu_a_sel, alu_b_sel;
wire [1:0]  imm_sel, wb_sel;
wire        reg_write, mem_read, mem_write;
wire        branch, branch_ne, jump;
```

### 7.2 逐根接线表

| 源 | 目的 | 说明 |
|---|---|---|
| `u_pc.pc` | `u_imem.addr`、`u_next_pc.pc`、`u_opmux.pc`、输出 `pc` | 当前 PC |
| `u_imem.instr` | `u_control.instr`、`u_immgen.instr`、输出 `instr` | 当前指令 |
| `instr[19:15]` | `u_regfile.rs1_addr` | rs1 |
| `instr[24:20]` | `u_regfile.rs2_addr` | rs2 |
| `instr[11:7]` | `u_regfile.rd_addr` | rd |
| `u_regfile.rs1_data` | `u_opmux.rs1_data` | ALU A 来源 |
| `u_regfile.rs2_data` | `u_opmux.rs2_data`、`u_dmem.wdata` | ALU B 来源；store 数据 |
| `u_immgen.imm` | `u_opmux.imm`、`u_next_pc.imm` | 立即数 |
| `u_control.alu_op` | `u_alu.alu_op` | ALU 操作 |
| `u_control.alu_a_sel` | `u_opmux.alu_a_sel` | A 选择 |
| `u_control.alu_b_sel` | `u_opmux.alu_b_sel` | B 选择 |
| `u_control.imm_sel` | `u_immgen.imm_sel` | 立即数类型 |
| `u_control.reg_write` | `u_regfile.we` | 写寄存器 |
| `u_control.wb_sel` | `u_wbmux.wb_sel` | 写回来源 |
| `u_control.mem_read` | `u_dmem.re` | 读 DMEM |
| `u_control.mem_write` | `u_dmem.we` | 写 DMEM |
| `u_control.branch` | `u_next_pc.branch` | 条件分支 |
| `u_control.branch_ne` | `u_next_pc.branch_ne` | beq/bne 选择 |
| `u_control.jump` | `u_next_pc.jump` | jal |
| `u_control.illegal` | 输出 `illegal` | TB 诊断 |
| `u_opmux.alu_a` | `u_alu.a` | ALU A |
| `u_opmux.alu_b` | `u_alu.b` | ALU B |
| `u_alu.result` | `u_dmem.addr`、`u_wbmux.alu_result` | 访存地址；ALU 写回 |
| `u_alu.zero` | `u_next_pc.zero` | 分支比较结果 |
| `u_dmem.rdata` | `u_wbmux.mem_rdata` | lw 数据 |
| `u_next_pc.pc_plus4` | `u_wbmux.pc_plus4` | jal 链接值 |
| `u_wbmux.wb_data` | `u_regfile.rd_data` | 写回数据 |
| `u_next_pc.pc_next` | `u_pc.pc_next` | 下一拍 PC |
| `clk` | `u_pc.clk`、`u_regfile.clk`、`u_dmem.clk` | 单时钟 |
| `rst` | `u_pc.rst`、`u_regfile.rst` | 同步复位 |

### 7.3 顶层应保持“纯接线”

- `cpu.v` 里只允许：位段切片、实例化、`assign` 连接、输出观察信号。
- 不要把 `control` 的 `case`、ALU 运算、DMEM 读写逻辑复制到顶层。
- 不要为了“省一个模块”把 `next_pc` 塞进 `pc`；那会让 #1/#4 抢文件，也让单周期时序不清晰。
- 所有实例使用具名连接；`cpu.v` 的端口顺序变化不应影响内部实例。

### 7.4 最容易接错的 6 根线

1. `dmem.wdata` 接了 `alu_result` 或 `alu_b`，而不是 `rs2_data` → `sw` 写进去的是地址/偏移。
2. `dmem.addr` 接了 `pc`，而不是 `alu_result` → `lw/sw` 全落在指令区。
3. `wbmux.pc_plus4` 接了跳转目标，而不是 `PC+4` → `jal` 链接值错。
4. `next_pc.imm` 接了 I 型立即数，而不是 B/J 型 → 分支/跳转目标错。
5. `regfile.we` 接了 `mem_write` 或常 1 → 所有指令都写寄存器，或 `sw` 误写。
6. `imem` 加了 `clk` 做同步读 → `instr` 比 `pc` 晚一拍，第一条指令就错位。

---

## 8. 时序、复位与联调

### 8.1 复位与采样

推荐的 TB 复位序列：

```verilog
rst = 1'b1;
repeat (2) @(posedge clk);
@(negedge clk);
rst = 1'b0;
```

- 复位期间 `pc` 在第一个上升沿后为 0；不要在第一个上升沿之前检查 PC/寄存器值。
- 第一个 `rst=0` 的上升沿：执行 PC=0 的指令，并更新 PC 到 4；之后每拍一条。
- TB 在 **negedge** 采样最稳：组合逻辑已稳定，寄存器已完成上一拍写入，不会和 DUT 的 NBA 抢同一时间点。
- 如果必须在 `posedge` 后采样，加 `#1` 等 NBA 更新；不要和 DUT 在同一 `posedge` 用阻塞赋值抢信号。

### 8.2 两条 `addi` 冒烟测试（#5 首轮联调）

HEX（放到 `program/test_program.hex`）：

```text
00500293
00728313
0000006f
```

| 地址 | 汇编 | 机器码 | 预期 |
|---|---|---|---|
| `0x00` | `addi x5, x0, 5` | `00500293` | `x5=5` |
| `0x04` | `addi x6, x5, 7` | `00728313` | `x6=12`，验证跨拍读到新 `x5` |
| `0x08` | `jal x0, 0` | `0000006f` | 停机，PC 保持 `0x08` |

**通过标准**：`x5=5`、`x6=12`、`PC=0x08`、`illegal=0`；波形上 `pc` 依次为 `0,4,8,8,...`，`instr` 与上表一致。

### 8.3 `sw → lw` 冒烟测试（#6 第二轮联调）

```text
10000293
02a00313
0062a023
0002a383
0000006f
```

| 地址 | 汇编 | 机器码 | 预期 |
|---|---|---|---|
| `0x00` | `addi x5, x0, 0x100` | `10000293` | `x5=0x100`（数据基址） |
| `0x04` | `addi x6, x0, 0x2a` | `02a00313` | `x6=0x2a`（42） |
| `0x08` | `sw x6, 0(x5)` | `0062a023` | `DMEM[0x100]=0x2a` |
| `0x0c` | `lw x7, 0(x5)` | `0002a383` | `x7=0x2a` |
| `0x10` | `jal x0, 0` | `0000006f` | 停机，PC 保持 `0x10` |

**通过标准**：`x5=0x100`、`x6=0x2a`、`x7=0x2a`、`DMEM[0x100]=0x2a`、`PC=0x10`、`illegal=0`。重点查 `dmem.addr = alu_result`、`dmem.wdata = rs2_data`、`wb_sel = MEM`。

### 8.4 分支/跳转定向测试要求（#4/#6/#7）

至少覆盖下面 6 种情况，不能只测“跳”或只测“不跳”：

| 用例 | 预期 |
|---|---|
| `beq` 相等 | 跳到 `PC+B-imm` |
| `beq` 不等 | 顺序 `PC+4` |
| `bne` 相等 | 顺序 `PC+4` |
| `bne` 不等 | 跳到 `PC+B-imm` |
| `jal` 正偏移 | 目标正确，`rd=PC+4` |
| `jal` 负偏移/自跳 | 目标正确；`jal x0,0` 停机 |

如果想先跑一个最短的分支/跳转序列，可以用下面这组（已按本文编码核对）：

```text
00100293
00100313
00628463
06300393
00629463
00700413
008000ef
06300493
0000006f
```

| 地址 | 汇编 | 机器码 | 预期 |
|---|---|---|---|
| `0x00` | `addi x5, x0, 1` | `00100293` | `x5=1` |
| `0x04` | `addi x6, x0, 1` | `00100313` | `x6=1` |
| `0x08` | `beq x5, x6, +8` | `00628463` | 跳到 `0x10`，跳过 `0x0c` |
| `0x0c` | `addi x7, x0, 99` | `06300393` | 不应执行，`x7=0` |
| `0x10` | `bne x5, x6, +8` | `00629463` | 相等，不跳，顺序到 `0x14` |
| `0x14` | `addi x8, x0, 7` | `00700413` | `x8=7` |
| `0x18` | `jal x1, +8` | `008000ef` | 跳到 `0x20`，`x1=0x1c` |
| `0x1c` | `addi x9, x0, 99` | `06300493` | 不应执行，`x9=0` |
| `0x20` | `jal x0, 0` | `0000006f` | 停机，PC 保持 `0x20` |

**通过标准**：`x1=0x1c`、`x5=1`、`x6=1`、`x7=0`、`x8=7`、`x9=0`、`PC=0x20`、`illegal=0`。这组覆盖 `beq` 跳、`bne` 不跳、`jal` 目标与链接；还需按上表补 `beq` 不跳、`bne` 跳。

检查点：`pc_next`、`pc`、`zero`、`branch_taken`、`wb_data`（jal 的链接值）。`beq/bne` 不能写寄存器；只有 `jal` 写链接值。

### 8.5 单元测试矩阵

| 模块 | TB | 负责人 | 最低覆盖 |
|---|---|---|---|
| ALU | `tb_alu.v` | A | 4 种运算、`zero` 0/1、回绕、负数 |
| regfile | `tb_regfile.v` | B | 复位、`x0` 读写、双读、写后读、同址读旧写新 |
| immgen | `tb_immgen.v` | C | I/S/B/J 正负数、边界、B/J 低位 0 |
| dmem | `tb_dmem.v` | D | 写后读、`re=0`、未对齐、越界、连续写 |
| opmux | `tb_opmux.v` | E | 4 种选择组合 |
| wbmux | `tb_wbmux.v` | E | 4 种 `wb_sel` |
| control | `tb_control.v` | 2 | 10 条指令 + 非法 opcode/funct3/funct7，逐信号检查 |
| control（访存/控制流） | `tb_control_mem.v` | 3 | `lw/sw/beq/bne/jal` 全部信号 |
| pc | `tb_pc.v` | 1 | 复位、连续装入 `pc_next` |
| imem | `tb_imem.v` | 1 | PC 0/4/8 映射、越界 0、文件装载 |
| next_pc | `tb_next_pc.v` | 4 | PC+4、beq/bne 四种、jal、pc_plus4 |
| cpu | `tb_cpu.v` | 7 | 冒烟 1/2、分支/jal、全程序、复位、`x0`、illegal |
| cpu（访存/分支/jal） | `tb_cpu_mem_branch.v` | 6 | 定向联调用例，作为 #7 的补充 |

**单元 TB 的通过标准**：自动检查、打印 `PASS/FAIL`、失败时给出 `time/信号/期望/实际`；不能只靠人眼看波形。

### 8.6 分轮联调与出口条件

| 轮次 | 参与人 | 目标 | 出口条件 |
|---|---|---|---|
| 第 0 轮：骨架 | #5 | 建 Vivado 工程、放全部空模块、端口按本文 | `xvlog` 全通过；端口名/位宽与本文一致 |
| 第 1 轮：取指+运算 | 1/2/4/5/7 | 跑通两条 `addi` | PC 序列正确、`instr` 正确、`x5/x6` 正确、能停机 |
| 第 2 轮：访存+分支+jal | 3/4/5/6/7 | `sw→lw`、beq/bne 四种、jal 目标/链接 | 8.3/8.4 全过；`illegal=0` |
| 第 3 轮：全程序 | 7/8/验证组 | 10 条指令综合测试程序 | 最终寄存器/内存/PC 与预期表一致；全部单元 TB 通过 |
| 第 4 轮：冻结 | 全体 | 报告、PPT、波形归档 | 代码不再改；提交 ZIP 前按第 9 节签收 |

**注意**：#6 不要在第 2 轮直接改 `cpu.v`；把接线改动 + `tb_cpu_mem_branch.v` 交给 #5 合并。#5 合并后 #6 复跑定向 TB。

### 8.7 全程序测试要求（#8）

`program/test_program.asm` / `.hex` 至少满足：

1. 10 条必做指令每条至少出现一次；`add/sub/and/or/addi` 要有正数和负数用例。
2. `lw/sw` 至少一组“先写后读”，并检查 DMEM 最终值；地址落在 `0x100–0x3FF`。
3. `beq/bne` 各覆盖跳与不跳；`jal` 覆盖正偏移、链接值写回；最后 `jal x0,0`。
4. `x0` 至少被写一次（如 `addi x0,x0,1`），确认仍为 0。
5. 预期结果表至少包含：最终 32 个寄存器值（或“仅列非零+关键寄存器”）、关键 DMEM 字、最终 PC、每条指令的预期控制信号/关键中间值。
6. 机器码与汇编逐条对应；HEX 行数、地址、最后停机字正确。
7. 预期表由 #8 和验证组独立核对，不能直接用 DUT 跑出来的结果反填。

### 8.8 验证组（2 人）的独立职责

- **独立参考模型**：用 Python/表格按 ISA 逐条解释程序，算出最终寄存器/内存/PC；不要调用 DUT 内部信号生成预期值。
- **覆盖矩阵**：10 条指令 × 关键控制信号 × 数据通路路径；标出“已测/未测/不适用”。
- **回归脚本**：一键跑全部 TB，收集 PASS/FAIL；每次合并后跑一遍。
- **对抗性检查**：`x0`、同址读写、未对齐/越界、分支边界、`jal` 链接值、复位后第一拍、`illegal`。
- **不改 RTL**：发现问题提给对应 owner，附最小复现用例和波形时间点。

### 8.9 失败时怎么报“哪一拍”

`tb_cpu.v` 建议统一打印：

```text
ERROR cycle=12 pc=00000030 instr=00628463 signal=pc_next exp=00000038 act=00000034
```

至少包含：周期号、PC、指令、信号名、期望值、实际值。波形至少保留：

`clk, rst, pc, instr, rs1_addr, rs1_data, rs2_addr, rs2_data, imm, alu_a, alu_b, alu_result, alu_zero, mem_read, mem_write, dmem_addr, dmem_wdata, dmem_rdata, wb_sel, wb_data, reg_write, rd_addr, branch, branch_ne, jump, pc_next, illegal`

---

## 9. 交付与签收

### 9.1 提交前检查清单

- [ ] `rtl/` 下 11 个文件与本文命名一致；`next_pc.v` 已加入工程。
- [ ] 所有实例使用具名连接；`xvlog` 全工程 0 error。
- [ ] `pc`/`regfile` 使用 `rst` 高有效同步复位，无 `rst_n` 混用。
- [ ] `imem`/`dmem` 异步读、`dmem` 同步写；`imem` 没有多余时钟。
- [ ] `control.v` 10 条指令 + 非法指令全部覆盖；`tb_control.v` 逐信号通过。
- [ ] 两条 `addi`、`sw→lw`、beq/bne 四种、jal 正/负偏移全部通过。
- [ ] 全程序最终寄存器/内存/PC 与 `expected_results.md` 一致；`illegal` 全程为 0。
- [ ] `x0` 写入无效；同址读写为“读旧写新”；未对齐/越界有明确行为。
- [ ] 波形、日志、预期表已放入 `report/仿真结果/`。
- [ ] 接口变更记录（附录 B）已更新；没有未公告的端口改动。

### 9.2 报告素材交接

每个模块 owner 在 `report/设计说明/` 放一页以内的模块说明：

- 模块功能与接口（可直接引用本文表格）；
- 关键实现思路（1–2 段）；
- 单元测试用例与结果；
- 一张关键波形截图；
- 遇到的问题与解决方法。

#5 维护“集成日志”（日期、改动、参与人、跑的测试）；#7 维护“回归结果”；#8 维护“程序与预期表”。后期报告/PPT 抽人时，直接拿这些素材，不用再挨个问。

**维护人**：#5（集成）、#2（译码）、#7（验证）共同维护；任何接口改动先改本文，再改代码。

---

## 附录 A：一页速查

| 项目 | 值 |
|---|---|
| 复位 | `rst` 高有效同步；PC=0；regfile 全 0 |
| IMEM/DMEM | 256×32；IMEM 只读异步读；DMEM 异步读、同步写；范围 `0x000–0x3FF` |
| 字索引 | `addr[9:2]`；`addr[1:0]=00` |
| 代码/数据基址 | 代码 0；数据 `0x100` |
| 停机 | `jal x0,0` = `0000006f` |
| R 型 opcode | `0110011` |
| `addi` opcode | `0010011` |
| `lw` / `sw` | `0000011` / `0100011`，funct3=`010` |
| `beq` / `bne` | `1100011`，funct3=`000` / `001` |
| `jal` | `1101111` |
| ALU 编码 | ADD=000, SUB=001, AND=010, OR=011 |
| 立即数编码 | I=00, S=01, B=10, J=11 |
| 写回编码 | ALU=00, MEM=01, PC4=10, ZERO=11 |
| 分支比较 | ALU 做 SUB，`zero=1` 表示相等 |
| `jal` 链接 | `PC+4`，不是跳转目标 |

## 附录 B：接口变更记录

| 版本 | 日期 | 变更内容 | 提出人 | 影响文件/TB | 验证结果 |
|---|---|---|---|---|---|
| v1.0 | 2026-12-01 | 初版接口冻结 | — | 全工程 | 待第 0 轮骨架编译 |

## 附录 C：常见问题速查

| 现象 | 优先检查 |
|---|---|
| 第一条指令就错位 | `imem` 是否被加成了同步读；`pc` 与 `instr` 是否差一拍 |
| `x6` 在两条 `addi` 后仍是 0 | `regfile.we` 是否接对；`rd_addr` 是否接 `instr[11:7]`；写回 `wb_sel` 是否 ALU |
| `sw` 写进去的是地址 | `dmem.wdata` 是否误接 `alu_result/alu_b`，应为 `rs2_data` |
| `lw` 读不到刚写的值 | `dmem` 写是否在上升沿；`lw` 是否在下一拍；`wb_sel` 是否 MEM |
| `beq` 永远不跳 | `alu_b_sel` 是否为 0；`zero` 是否接 `next_pc`；`branch` 是否为 1 |
| `bne` 逻辑反了 | `branch_ne` 是否 1；`next_pc` 是否 `branch_ne ? ~zero : zero` |
| `jal` 链接值错 | `pc_plus4` 是否当前 PC+4；`wb_sel` 是否 PC4；`rd` 是否为 `instr[11:7]` |
| 分支目标差 4 | 偏移是否相对当前 PC，而不是 PC+4 |
| 仿真一开始全是 X | 是否在第一个上升沿前采样；IMEM 文件是否找到；DMEM 是否初始化 |
| `illegal` 一直为 1 | HEX 路径/格式；opcode/funct3/funct7 是否与表 6.2 一致 |
| 综合出锁存器 | 组合 `always` 是否所有分支都给输出赋值；是否漏 default |


