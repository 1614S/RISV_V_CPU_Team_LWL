# 变异测试结果（自动生成）

| ID | 模块 | 变异 | 结果 | 杀手测试 |
|---|---|---|---|---|
| A1 | alu.v | sub 实现成 add | KILLED | full |
| A2 | alu.v | and 实现成 or | KILLED | full |
| A3 | alu.v | or 实现成 and | KILLED | full |
| A4 | alu.v | zero 标志取反 | KILLED | full |
| C1 | control.v | sub 译码成 ADD | KILLED | full |
| C2 | control.v | and 译码成 OR | KILLED | full |
| C3 | control.v | or 译码成 AND | KILLED | full |
| C4 | control.v | lw 不使能读 | KILLED | full |
| C5 | control.v | sw 不使能写 | KILLED | full |
| C6 | control.v | sw 用 I 型立即数 | KILLED | full |
| C7 | control.v | beq 当 bne 用 | KILLED | full |
| C8 | control.v | jal 不跳转 | KILLED | full |
| C9 | control.v | jal 链接值写 ALU 结果 | KILLED | full |
| N1 | next_pc.v | PC+4 变 PC+8 | KILLED | full |
| N2 | next_pc.v | 分支极性取反 | KILLED | full |
| N3 | next_pc.v | 丢掉 jump | KILLED | full |
| N4 | next_pc.v | 分支/跳转目标多 +4 | KILLED | full |
| I1 | immgen.v | S 型选成 I 型立即数 | KILLED | full |
| I2 | immgen.v | B 型选成 I 型立即数 | KILLED | full |
| I3 | immgen.v | J 型选成 B 型立即数 | KILLED | full |
| O1 | opmux.v | B 操作数选择取反 | KILLED | full |
| O2 | opmux.v | A 操作数选择取反（恒走的 rs1_data 分支被换成 pc） | KILLED | full |
| W1 | wbmux.v | lw 写回地址而非数据 | KILLED | full |
| W2 | wbmux.v | jal 写回 ALU 结果 | KILLED | full |
| E1 | opmux.v | A 选择器 alu_a_sel=1 分支（永不触发 → 等价） | SURVIVED | - |
| E2 | alu.v | ALU default 分支（alu_op 恒合法 → 等价） | SURVIVED | - |
| E3 | wbmux.v | WB mux default 分支（wb_sel 恒合法 → 等价） | SURVIVED | - |
| B1 | dmem.v | 未对齐读不再返回 0（全程序无未对齐 → 存活；对抗测试有 → 杀） | KILLED | adv |
| B2 | dmem.v | 未对齐写不再忽略（全程序无未对齐 → 存活；对抗测试有 → 杀） | KILLED | adv |
| M1 | mmio.v | MMIO 地址比较错成 0x404 | KILLED | tb_mmio |
| M2 | mmio.v | MMIO 地址比较错成 0x3FC | KILLED | tb_mmio |
| M3 | mmio.v | 同步复位不清零 | KILLED | tb_mmio |
| M4 | mmio.v | MMIO 写使能条件取反 | KILLED | tb_mmio |
| M5 | mmio.v | MMIO 写入值取成地址 | KILLED | tb_mmio |
| M6 | mmio.v | MMIO 写忽略 we 条件 | KILLED | tb_mmio |

- killed = 32 / survived = 3 / bad-spec = 0 / total = 35
- 原始 kill rate = 32/35
- 注：等价变异体需人工标注后再算修正后的 kill rate。
