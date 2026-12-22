#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
riscv_ref.py - 32 位 RISC-V 单周期 CPU 独立参考模型（RV32I 子集）

覆盖本项目必做的 10 条指令：
    add  sub  and  or  addi  lw  sw  beq  bne  jal

设计原则（对应《架构与接口定义》8.8）：
  * 纯 ISA 级：只按 RISC-V 规范解释 .hex 里的指令流，完全不引用 DUT 的
    任何内部信号。预期值必须由本模型独立算出，不允许拿 DUT 跑出来的
    结果反填。
  * 与硬件约定对齐：IMEM/DMEM 各 256 x 32 bit，字节地址，IMEM 异步读、
    DMEM 异步读同步写，x0 恒为 0，32 位加法自然回绕。
  * 停机约定：遇到 0x0000006F（jal x0, 0）即停机，PC 保持不变。

子命令：
    asm     把 .asm 汇编成 .hex
    run     解释执行 .hex，打印最终状态
    report  解释执行 .hex，写出 expected_results.md
    suite   对一个工程目录里的全部用例做 asm + report

用法示例：
    python riscv_ref.py asm    program/cases/full.asm -o program/cases/full.hex
    python riscv_ref.py run    program/cases/full.hex
    python riscv_ref.py report program/cases/full.hex --name full -o program/expected/full.md
    python riscv_ref.py suite  .
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sys
from dataclasses import dataclass, field
from typing import Optional

# --------------------------------------------------------------------------
# 基础常量
# --------------------------------------------------------------------------

XLEN = 32
MASK32 = 0xFFFFFFFF
MEM_WORDS = 256           # IMEM / DMEM 各 256 字
MEM_BYTES = MEM_WORDS * 4  # 0x000 ~ 0x3FF
HALT_WORD = 0x0000006F     # jal x0, 0
MMIO_ADDR = 0x00000400     # 可选 MMIO 输出寄存器（接口 v1.1 草案，只写）
CODE_LIMIT = 0x100         # 约定代码区 0x000~0x0FF（64 条）
DATA_BASE = 0x100          # 约定数据区 0x100~0x3FF

# 操作码
OP_R = 0b0110011   # 0x33
OP_I = 0b0010011   # 0x13  addi
OP_LOAD = 0b0000011   # 0x03  lw
OP_STORE = 0b0100011   # 0x23  sw
OP_BRANCH = 0b1100011   # 0x63  beq/bne
OP_JAL = 0b1101111   # 0x6F  jal

ABI = {
    "zero": 0, "ra": 1, "sp": 2, "gp": 3, "tp": 4,
    "t0": 5, "t1": 6, "t2": 7,
    "s0": 8, "fp": 8, "s1": 9,
    "a0": 10, "a1": 11, "a2": 12, "a3": 13, "a4": 14, "a5": 15,
    "a6": 16, "a7": 17,
    "s2": 18, "s3": 19, "s4": 20, "s5": 21, "s6": 22, "s7": 23,
    "s8": 24, "s9": 25, "s10": 26, "s11": 27,
    "t3": 28, "t4": 29, "t5": 30, "t6": 31,
}

ALU_NAMES = {0b000: "ADD", 0b001: "SUB", 0b010: "AND", 0b011: "OR"}
IMM_NAMES = {0b00: "I", 0b01: "S", 0b10: "B", 0b11: "J"}
WB_NAMES = {0b00: "ALU", 0b01: "MEM", 0b10: "PC4", 0b11: "ZERO"}


class AsmError(Exception):
    pass


# --------------------------------------------------------------------------
# 位工具
# --------------------------------------------------------------------------

def s32(v: int) -> int:
    """把 32 位无符号值解释成有符号整数。"""
    v &= MASK32
    return v - (1 << 32) if v & 0x80000000 else v


def sext(v: int, bits: int) -> int:
    """把 bits 位值符号扩展到 32 位。"""
    sign = 1 << (bits - 1)
    v &= (1 << bits) - 1
    return (v ^ sign) - sign


def u32(v: int) -> int:
    return v & MASK32


def fmt_off(imm: int) -> str:
    """把偏移格式化成 +8 / -8 / 0 这类写法。"""
    if imm > 0:
        return f"+{imm}"
    return str(imm)


# --------------------------------------------------------------------------
# 汇编器
# --------------------------------------------------------------------------

R_FUNCT = {
    "add": (0b0000000, 0b000),
    "sub": (0b0100000, 0b000),
    "and": (0b0000000, 0b111),
    "or":  (0b0000000, 0b110),
}

BRANCH_FUNCT3 = {"beq": 0b000, "bne": 0b001}


def parse_reg(tok: str) -> int:
    t = tok.strip().lower()
    if t in ABI:
        return ABI[t]
    if t.startswith("x") and t[1:].isdigit():
        n = int(t[1:])
        if 0 <= n < 32:
            return n
    raise AsmError(f"无法识别的寄存器 '{tok}'")


def parse_imm(tok: str) -> int:
    t = tok.strip().replace("_", "")
    try:
        return int(t, 0)
    except ValueError:
        raise AsmError(f"无法识别的立即数 '{tok}'")


def enc_r(funct7: int, rs2: int, rs1: int, funct3: int, rd: int) -> int:
    return (u32(funct7 & 0x7F) << 25) | (rs2 << 20) | (rs1 << 15) | (funct3 << 12) | (rd << 7) | OP_R


def enc_i(imm: int, rs1: int, funct3: int, rd: int, opcode: int) -> int:
    if not (-2048 <= imm <= 2047):
        raise AsmError(f"I 型立即数 {imm} 超出 12 位有符号范围")
    return ((imm & 0xFFF) << 20) | (rs1 << 15) | (funct3 << 12) | (rd << 7) | opcode


def enc_s(imm: int, rs2: int, rs1: int, funct3: int) -> int:
    if not (-2048 <= imm <= 2047):
        raise AsmError(f"S 型立即数 {imm} 超出 12 位有符号范围")
    i = imm & 0xFFF
    return ((i >> 5) << 25) | (rs2 << 20) | (rs1 << 15) | (funct3 << 12) | ((i & 0x1F) << 7) | OP_STORE


def enc_b(imm: int, rs2: int, rs1: int, funct3: int) -> int:
    if imm % 2 != 0:
        raise AsmError(f"B 型偏移 {imm} 必须是偶数")
    if not (-4096 <= imm <= 4094):
        raise AsmError(f"B 型偏移 {imm} 超出 13 位范围")
    i = imm & 0x1FFF
    return (((i >> 12) & 1) << 31) | (((i >> 5) & 0x3F) << 25) | (rs2 << 20) | \
           (rs1 << 15) | (funct3 << 12) | (((i >> 1) & 0xF) << 8) | \
           (((i >> 11) & 1) << 7) | OP_BRANCH


def enc_j(imm: int, rd: int) -> int:
    if imm % 2 != 0:
        raise AsmError(f"J 型偏移 {imm} 必须是偶数")
    if not (-(1 << 20) <= imm <= (1 << 20) - 2):
        raise AsmError(f"J 型偏移 {imm} 超出 21 位范围")
    i = imm & 0x1FFFFF
    return (((i >> 20) & 1) << 31) | (((i >> 1) & 0x3FF) << 21) | \
           (((i >> 11) & 1) << 20) | (((i >> 12) & 0xFF) << 12) | \
           (rd << 7) | OP_JAL


def split_operands(s: str) -> list[str]:
    """按逗号切分操作数，但保留 imm(rs1) 这种形式。"""
    parts, depth, cur = [], 0, ""
    for ch in s:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            parts.append(cur.strip())
            cur = ""
        else:
            cur += ch
    if cur.strip():
        parts.append(cur.strip())
    return [p for p in parts if p]


def assemble(src: str) -> tuple[list[int], list[str]]:
    """两遍汇编。返回 (机器码列表, 源行快照)。"""
    raw_lines = src.splitlines()

    # ---- 第一遍：计算标签地址 ----
    labels: dict[str, int] = {}
    pc = 0
    items: list[tuple[int, str, str]] = []   # (addr, mnemonic, operand_text)
    for lineno, raw in enumerate(raw_lines, 1):
        line = raw.split("#", 1)[0].split(";", 1)[0].strip()
        if not line:
            continue
        # 前导标签（允许 label: 后面直接跟指令）
        while True:
            head, sep, rest = line.partition(":")
            if not sep:
                break
            name = head.strip()
            if not name or " " in name or "(" in name:
                raise AsmError(f"第 {lineno} 行标签格式错误：{raw.strip()}")
            if name in labels:
                raise AsmError(f"第 {lineno} 行标签 '{name}' 重复定义")
            labels[name] = pc
            line = rest.strip()
        if not line:
            continue
        toks = line.split(None, 1)
        mnem = toks[0].lower()
        operands = toks[1] if len(toks) > 1 else ""
        items.append((pc, mnem, operands))
        pc += 4

    if pc > MEM_BYTES:
        raise AsmError(f"程序共 {pc // 4} 条指令，超出 IMEM 容量 {MEM_WORDS} 字")

    # ---- 第二遍：编码 ----
    code: list[int] = []
    for addr, mnem, operands in items:
        ops = split_operands(operands)
        try:
            code.append(encode(mnem, ops, addr, labels))
        except AsmError as e:
            raise AsmError(f"地址 0x{addr:03X}  {mnem} {operands}：{e}")
    return code, [f"{a:03X} {m} {o}" for a, m, o in items]


def encode(mnem: str, ops: list[str], addr: int, labels: dict[str, int]) -> int:
    def need(n: int):
        if len(ops) != n:
            raise AsmError(f"需要 {n} 个操作数，实际 {len(ops)} 个")

    # ---- R 型 ----
    if mnem in R_FUNCT:
        need(3)
        funct7, funct3 = R_FUNCT[mnem]
        return enc_r(funct7, parse_reg(ops[2]), parse_reg(ops[1]), funct3, parse_reg(ops[0]))

    # ---- addi ----
    if mnem == "addi":
        need(3)
        return enc_i(parse_imm(ops[2]), parse_reg(ops[1]), 0b000, parse_reg(ops[0]), OP_I)

    # ---- lw rd, imm(rs1) ----
    if mnem == "lw":
        need(2)
        rd = parse_reg(ops[0])
        imm, rs1 = parse_mem_operand(ops[1])
        return enc_i(imm, rs1, 0b010, rd, OP_LOAD)

    # ---- sw rs2, imm(rs1) ----
    if mnem == "sw":
        need(2)
        rs2 = parse_reg(ops[0])
        imm, rs1 = parse_mem_operand(ops[1])
        return enc_s(imm, rs2, rs1, 0b010)

    # ---- beq / bne rs1, rs2, target ----
    if mnem in BRANCH_FUNCT3:
        need(3)
        off = branch_offset(ops[2], addr, labels)
        return enc_b(off, parse_reg(ops[1]), parse_reg(ops[0]), BRANCH_FUNCT3[mnem])

    # ---- jal rd, target ----
    if mnem == "jal":
        need(2)
        off = branch_offset(ops[1], addr, labels)
        return enc_j(off, parse_reg(ops[0]))

    raise AsmError(f"不支持的助记符 '{mnem}'")


def parse_mem_operand(tok: str) -> tuple[int, int]:
    tok = tok.strip()
    lp = tok.find("(")
    if lp < 0 or not tok.endswith(")"):
        raise AsmError(f"访存操作数应为 imm(rs1) 形式，实际 '{tok}'")
    imm = parse_imm(tok[:lp]) if tok[:lp].strip() else 0
    rs1 = parse_reg(tok[lp + 1:-1])
    return imm, rs1


def branch_offset(tok: str, addr: int, labels: dict[str, int]) -> int:
    """标签 -> 目标绝对地址 -> 相对当前 PC 的偏移；数字 -> 直接当偏移用。"""
    t = tok.strip()
    if t in labels:
        return labels[t] - addr
    return parse_imm(t)


# --------------------------------------------------------------------------
# HEX 读写
# --------------------------------------------------------------------------

def write_hex(path: str, words: list[int]) -> None:
    os.makedirs(os.path.dirname(os.path.abspath(path)) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        for w in words:
            f.write(f"{w & MASK32:08x}\n")


def read_hex(path: str) -> list[int]:
    words: list[int] = []
    with open(path, "r", encoding="utf-8") as f:
        for lineno, raw in enumerate(f, 1):
            line = raw.strip()
            if not line or line.startswith("#") or line.startswith("//"):
                continue
            tok = line.split()[0]
            if len(tok) != 8:
                raise AsmError(f"{path}:{lineno} 每行应为 8 个十六进制字符，实际 '{tok}'")
            words.append(int(tok, 16))
    if len(words) > MEM_WORDS:
        raise AsmError(f"{path} 共 {len(words)} 行，超出 IMEM 容量 {MEM_WORDS}")
    words += [0] * (MEM_WORDS - len(words))
    return words


# --------------------------------------------------------------------------
# 译码：机器码 -> 汇编文本 + 控制信号
# --------------------------------------------------------------------------

@dataclass
class Decode:
    valid: bool
    asm: str
    rd: int = 0
    rs1: int = 0
    rs2: int = 0
    imm: int = 0
    alu_op: int = 0b000
    alu_a_sel: int = 0
    alu_b_sel: int = 0
    imm_sel: int = 0b00
    reg_write: int = 0
    wb_sel: int = 0b00
    mem_read: int = 0
    mem_write: int = 0
    branch: int = 0
    branch_ne: int = 0
    jump: int = 0
    illegal: int = 1
    kind: str = "illegal"


def decode(instr: int) -> Decode:
    """完全按《架构与接口定义》6.2/6.3 两张表译码，用于生成预期控制信号。"""
    opcode = instr & 0x7F
    rd = (instr >> 7) & 0x1F
    funct3 = (instr >> 12) & 0x7
    rs1 = (instr >> 15) & 0x1F
    rs2 = (instr >> 20) & 0x1F
    funct7 = (instr >> 25) & 0x7F

    def base() -> Decode:
        return Decode(valid=False, asm="<illegal>")

    s = lambda v: s32(v)  # noqa: E731

    # ---- R 型 ----
    if opcode == OP_R:
        table = {
            (0b0000000, 0b000): ("add", 0b000),
            (0b0100000, 0b000): ("sub", 0b001),
            (0b0000000, 0b111): ("and", 0b010),
            (0b0000000, 0b110): ("or",  0b011),
        }
        hit = table.get((funct7, funct3))
        if not hit:
            return base()
        name, alu = hit
        return Decode(True, f"{name} x{rd}, x{rs1}, x{rs2}",
                      rd=rd, rs1=rs1, rs2=rs2,
                      alu_op=alu, alu_a_sel=0, alu_b_sel=0, imm_sel=0b00,
                      reg_write=1, wb_sel=0b00, illegal=0, kind="R")

    # ---- I 型：addi / lw ----
    if opcode == OP_I:
        if funct3 != 0b000:
            return base()
        imm = sext(instr >> 20, 12)
        return Decode(True, f"addi x{rd}, x{rs1}, {imm}",
                      rd=rd, rs1=rs1, imm=imm,
                      alu_op=0b000, alu_a_sel=0, alu_b_sel=1, imm_sel=0b00,
                      reg_write=1, wb_sel=0b00, illegal=0, kind="addi")

    if opcode == OP_LOAD:
        if funct3 != 0b010:
            return base()
        imm = sext(instr >> 20, 12)
        return Decode(True, f"lw x{rd}, {imm}(x{rs1})",
                      rd=rd, rs1=rs1, imm=imm,
                      alu_op=0b000, alu_a_sel=0, alu_b_sel=1, imm_sel=0b00,
                      reg_write=1, wb_sel=0b01, mem_read=1, illegal=0, kind="lw")

    # ---- S 型：sw ----
    if opcode == OP_STORE:
        if funct3 != 0b010:
            return base()
        imm = sext(((instr >> 25) << 5) | ((instr >> 7) & 0x1F), 12)
        return Decode(True, f"sw x{rs2}, {imm}(x{rs1})",
                      rs1=rs1, rs2=rs2, imm=imm,
                      alu_op=0b000, alu_a_sel=0, alu_b_sel=1, imm_sel=0b01,
                      reg_write=0, wb_sel=0b00, mem_write=1, illegal=0, kind="sw")

    # ---- B 型：beq / bne ----
    if opcode == OP_BRANCH:
        if funct3 not in (0b000, 0b001):
            return base()
        b12 = (instr >> 31) & 1
        b11 = (instr >> 7) & 1
        b10_5 = (instr >> 25) & 0x3F
        b4_1 = (instr >> 8) & 0xF
        imm = sext((b12 << 12) | (b11 << 11) | (b10_5 << 5) | (b4_1 << 1), 13)
        name = "beq" if funct3 == 0b000 else "bne"
        return Decode(True, f"{name} x{rs1}, x{rs2}, {fmt_off(imm)}",
                      rs1=rs1, rs2=rs2, imm=imm,
                      alu_op=0b001, alu_a_sel=0, alu_b_sel=0, imm_sel=0b10,
                      reg_write=0, wb_sel=0b00,
                      branch=1, branch_ne=1 if funct3 == 0b001 else 0,
                      illegal=0, kind="branch")

    # ---- J 型：jal（不检查 funct3，它属于立即数） ----
    if opcode == OP_JAL:
        b20 = (instr >> 31) & 1
        b10_1 = (instr >> 21) & 0x3FF
        b11 = (instr >> 20) & 1
        b19_12 = (instr >> 12) & 0xFF
        imm = sext((b20 << 20) | (b19_12 << 12) | (b11 << 11) | (b10_1 << 1), 21)
        return Decode(True, f"jal x{rd}, {fmt_off(imm)}",
                      rd=rd, imm=imm,
                      alu_op=0b000, alu_a_sel=0, alu_b_sel=0, imm_sel=0b11,
                      reg_write=1, wb_sel=0b10, jump=1, illegal=0, kind="jal")

    return base()


# --------------------------------------------------------------------------
# 参考模型
# --------------------------------------------------------------------------

@dataclass
class Trace:
    cycle: int
    pc: int
    instr: int
    asm: str


@dataclass
class Result:
    case: str = ""
    hex_path: str = ""
    words: list[int] = field(default_factory=list)
    x: list[int] = field(default_factory=lambda: [0] * 32)
    dmem: list[int] = field(default_factory=lambda: [0] * MEM_WORDS)
    mmio_out: int = 0
    final_pc: int = 0
    cycles: int = 0
    halted: bool = False
    illegal_at: Optional[int] = None
    trace: list[Trace] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)

    def dmem_nonzero(self) -> list[tuple[int, int]]:
        return [(i * 4, w) for i, w in enumerate(self.dmem) if w != 0]


def simulate(words: list[int], max_cycles: int = 4096, case: str = "", hex_path: str = "") -> Result:
    res = Result(case=case, hex_path=hex_path, words=words[:])
    x = res.x
    dmem = res.dmem
    mmio_out = 0
    pc = 0
    cycle = 0

    while cycle < max_cycles:
        # ---- 取指 ----
        if pc < 0 or pc + 4 > MEM_BYTES or pc % 4 != 0:
            res.illegal_at = pc
            res.warnings.append(f"PC=0x{pc:08X} 越界或未对齐，按取指 0 处理")
            instr = 0
        else:
            instr = words[pc >> 2]

        # ---- 停机标记 ----
        if instr == HALT_WORD:
            res.halted = True
            break

        d = decode(instr)
        res.trace.append(Trace(cycle, pc, instr, d.asm))
        if d.illegal:
            res.illegal_at = pc
            res.warnings.append(
                f"cycle={cycle} PC=0x{pc:08X} instr=0x{instr:08X} 是非法/未实现指令"
            )
            break

        # ---- 执行 ----
        a = x[d.rs1]
        b_rs2 = x[d.rs2]
        imm = u32(d.imm)
        alu_b = imm if d.alu_b_sel else b_rs2

        if d.alu_op == 0b000:
            alu = u32(a + alu_b)
        elif d.alu_op == 0b001:
            alu = u32(a - alu_b)
        elif d.alu_op == 0b010:
            alu = u32(a & alu_b)
        else:
            alu = u32(a | alu_b)
        zero = 1 if alu == 0 else 0

        # ---- 访存 ----
        mem_rdata = 0
        if d.kind == "lw":
            addr = alu
            if addr == MMIO_ADDR:
                # MMIO 输出寄存器是只写的；从 0x400 读回 0。
                mem_rdata = 0
            elif addr < MEM_BYTES and (addr & 3) == 0:
                mem_rdata = dmem[addr >> 2]
            else:
                res.warnings.append(
                    f"cycle={cycle} lw 地址 0x{addr:08X} 未对齐或越界，读回 0"
                )
        if d.kind == "sw":
            addr = alu
            if addr == MMIO_ADDR:
                # 可选 MMIO 扩展：写 0x400 只更新 mmio_out，不写 DMEM。
                mmio_out = u32(b_rs2)
            elif addr < MEM_BYTES and (addr & 3) == 0:
                dmem[addr >> 2] = u32(b_rs2)
            else:
                res.warnings.append(
                    f"cycle={cycle} sw 地址 0x{addr:08X} 未对齐或越界，写被忽略"
                )

        # ---- 写回 ----
        if d.reg_write:
            if d.wb_sel == 0b00:
                wb = alu
            elif d.wb_sel == 0b01:
                wb = mem_rdata
            elif d.wb_sel == 0b10:
                wb = u32(pc + 4)
            else:
                wb = 0
            if d.rd != 0:
                x[d.rd] = u32(wb)
        x[0] = 0

        # ---- 下一拍 PC ----
        if d.kind == "jal":
            pc_next = u32(pc + d.imm)
        elif d.kind == "branch":
            taken = (zero == 1) if d.branch_ne == 0 else (zero == 0)
            pc_next = u32(pc + d.imm) if taken else u32(pc + 4)
        else:
            pc_next = u32(pc + 4)

        pc = pc_next
        cycle += 1

    res.cycles = cycle
    res.final_pc = pc
    res.mmio_out = mmio_out

    if not res.halted and res.illegal_at is None:
        res.warnings.append(f"达到 MAX_CYCLES={max_cycles} 仍未停机")
    return res


# --------------------------------------------------------------------------
# 状态转储 / 比对（TB <-> 参考模型）
# --------------------------------------------------------------------------
#
# 契约格式：每行一条 `STATE <KIND> ...`，便于 TB 用 $display 打印、脚本按行解析。
#
#   STATE PC     00000080
#   STATE CYCLES 56
#   STATE MMIO   0000002a          (可选 MMIO 输出寄存器，写 0x400 后更新)
#   STATE REG    05 00000100        (寄存器号 2 位 hex，值 8 位 hex)
#   STATE DMEM   00000100 00000037  (字节地址，字值)
#   STATE END
#
# `STATE END` 必须出现，用来识别日志被截断。

def state_lines(res: Result) -> list[str]:
    out = [f"STATE PC {res.final_pc:08x}",
           f"STATE CYCLES {res.cycles}",
           f"STATE MMIO {res.mmio_out:08x}"]
    for i in range(32):
        out.append(f"STATE REG {i:02x} {res.x[i]:08x}")
    for addr, v in res.dmem_nonzero():
        out.append(f"STATE DMEM {addr:08x} {v:08x}")
    out.append("STATE END")
    return out


@dataclass
class State:
    pc: Optional[int] = None
    cycles: Optional[int] = None
    mmio: Optional[int] = None
    regs: dict[int, int] = field(default_factory=dict)
    dmem: dict[int, int] = field(default_factory=dict)
    ended: bool = False


def parse_state_text(text: str) -> State:
    st = State()
    for raw in text.splitlines():
        line = raw.strip()
        if not line.startswith("STATE"):
            continue
        parts = line.split()
        if len(parts) < 2:
            continue
        kind = parts[1].upper()
        try:
            if kind == "PC" and len(parts) >= 3:
                st.pc = int(parts[2], 16)
            elif kind == "CYCLES" and len(parts) >= 3:
                st.cycles = int(parts[2], 10)
            elif kind == "MMIO" and len(parts) >= 3:
                st.mmio = int(parts[2], 16)
            elif kind == "REG" and len(parts) >= 4:
                st.regs[int(parts[2], 16)] = int(parts[3], 16)
            elif kind == "DMEM" and len(parts) >= 4:
                st.dmem[int(parts[2], 16)] = int(parts[3], 16)
            elif kind == "END":
                st.ended = True
        except ValueError:
            continue
    return st


def cmd_dump(args) -> int:
    words = read_hex(args.hex)
    res = simulate(words, max_cycles=args.max_cycles, hex_path=args.hex)
    text = "\n".join(state_lines(res)) + "\n"
    if args.out:
        os.makedirs(os.path.dirname(os.path.abspath(args.out)) or ".", exist_ok=True)
        with open(args.out, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        print(f"[dump] {args.hex} -> {args.out}")
    else:
        sys.stdout.write(text)
    return 0


def cmd_compare(args) -> int:
    words = read_hex(args.hex)
    exp = simulate(words, max_cycles=args.max_cycles, hex_path=args.hex)
    with open(args.state, "r", encoding="utf-8-sig", errors="replace") as f:
        act = parse_state_text(f.read())

    diffs: list[str] = []

    if not act.ended:
        diffs.append("日志缺少 `STATE END`，可能 TB 被超时中断或提前退出")
    if act.pc is None:
        diffs.append("日志里没有 STATE PC")
    elif act.pc != exp.final_pc:
        diffs.append(f"PC       exp=0x{exp.final_pc:08X}  act=0x{act.pc:08X}")

    if act.mmio is None:
        diffs.append("日志里没有 STATE MMIO")
    elif (act.mmio & MASK32) != exp.mmio_out:
        diffs.append(f"MMIO_OUT exp=0x{exp.mmio_out:08X}  act=0x{act.mmio:08X}")

    for i in range(32):
        if i not in act.regs:
            diffs.append(f"x{i:<2}      缺失（TB 未打印）")
        elif (act.regs[i] & MASK32) != exp.x[i]:
            diffs.append(f"x{i:<2}      exp=0x{exp.x[i]:08X}  act=0x{act.regs[i]:08X}")

    exp_mem = dict(exp.dmem_nonzero())
    for addr in sorted(set(exp_mem) | set(act.dmem)):
        e = exp_mem.get(addr, 0)
        a = act.dmem.get(addr, 0) & MASK32
        if e != a:
            diffs.append(f"DMEM[0x{addr:03X}] exp=0x{e:08X}  act=0x{a:08X}")

    if act.cycles is not None and act.cycles != exp.cycles:
        # 条数不一致通常意味着跑飞了，但很多 TB 不计停机那一拍，只作提示
        print(f"[note] 执行条数 exp={exp.cycles} act={act.cycles}（不一致但寄存器/PC/内存全对时通常可接受）")

    if diffs:
        print(f"COMPARE FAIL  {os.path.basename(args.hex)}  共 {len(diffs)} 处不一致")
        for d in diffs[:40]:
            print("  " + d)
        if len(diffs) > 40:
            print(f"  ... 还有 {len(diffs) - 40} 处")
        return 1

    print(f"COMPARE PASS  {os.path.basename(args.hex)}  "
          f"32 个寄存器 / {len(exp_mem)} 个非零 DMEM 字 / MMIO_OUT=0x{exp.mmio_out:08X} / PC=0x{exp.final_pc:08X} 全部一致")
    return 0


# --------------------------------------------------------------------------
# 报告
# --------------------------------------------------------------------------

CN = {
    "R": "R 型", "addi": "I 型", "lw": "Load", "sw": "Store",
    "branch": "条件分支", "jal": "无条件跳转", "illegal": "非法",
}


def ctrl_cells(d: Decode) -> list[str]:
    return [
        ALU_NAMES.get(d.alu_op, "?"),
        str(d.alu_a_sel),
        str(d.alu_b_sel),
        IMM_NAMES.get(d.imm_sel, "?"),
        str(d.reg_write),
        WB_NAMES.get(d.wb_sel, "?"),
        str(d.mem_read),
        str(d.mem_write),
        str(d.branch),
        str(d.branch_ne),
        str(d.jump),
    ]


CTRL_HEAD = ["alu_op", "a_sel", "b_sel", "imm_sel", "reg_we", "wb_sel",
             "mem_re", "mem_we", "branch", "br_ne", "jump"]


def render_md(res: Result, name: str, hex_path: str) -> str:
    hex_path = hex_path.replace("\\", "/")
    # 程序有效长度 = 到第一个全 0 之前的指令数
    prog_len = 0
    for i, w in enumerate(res.words):
        if w == 0 and i > 0:
            break
        prog_len = i + 1

    sha = hashlib.sha256("".join(f"{w:08x}" for w in res.words[:prog_len]).encode()).hexdigest()

    L: list[str] = []
    L.append(f"# 预期结果：{name}\n")
    L.append(f"- 程序：`{hex_path}`")
    L.append(f"- 指令条数：{prog_len}")
    L.append(f"- 动态执行条数：{res.cycles}")
    L.append(f"- 最终 PC：`0x{res.final_pc:08X}`")
    L.append(f"- 停机：{'是（命中 0x0000006F）' if res.halted else '**否**'}")
    if res.illegal_at is not None:
        L.append(f"- 非法指令地址：`0x{res.illegal_at:08X}`")
    L.append(f"- 指令字 sha256（前 {prog_len} 条）：`{sha}`")
    L.append("")

    if res.warnings:
        L.append("## 告警\n")
        for w in res.warnings:
            L.append(f"- {w}")
        L.append("")

    # ---- 最终寄存器 ----
    L.append("## 最终寄存器\n")
    L.append("| 寄存器 | 十六进制 | 十进制(有符号) |")
    L.append("|---|---|---|")
    for i in range(32):
        v = res.x[i]
        mark = " **★**" if v != 0 else ""
        L.append(f"| x{i}{mark} | `0x{v:08X}` | {s32(v)} |")
    L.append("")

    # ---- DMEM ----
    L.append("## 最终数据存储器（仅非零字）\n")
    nz = res.dmem_nonzero()
    if not nz:
        L.append("（全部为 0）\n")
    else:
        L.append("| 字节地址 | 值 | 十进制(有符号) |")
        L.append("|---|---|---|")
        for addr, v in nz:
            L.append(f"| `0x{addr:08X}` | `0x{v:08X}` | {s32(v)} |")
        L.append("")

    # ---- 逐条指令 + 控制信号 ----
    L.append("## 逐条指令与预期控制信号\n")
    L.append("按地址顺序列出程序静态内容；控制信号按《架构与接口定义》6.2/6.3 生成。\n")
    L.append("| 地址 | 机器码 | 汇编 | 类型 | " + " | ".join(CTRL_HEAD) + " |")
    L.append("|---|---|---|---|" + "---|" * len(CTRL_HEAD))
    for i in range(prog_len):
        w = res.words[i]
        d = decode(w)
        addr = i * 4
        L.append(f"| `0x{addr:03X}` | `{w:08x}` | `{d.asm}` | {CN.get(d.kind, d.kind)} | "
                 + " | ".join(ctrl_cells(d)) + " |")
    L.append("")

    # ---- 关键检查点 ----
    L.append("## 关键检查点\n")
    L.append("| 检查项 | 预期 |")
    L.append("|---|---|")
    L.append(f"| x0 恒为 0 | `0x{res.x[0]:08X}` |")
    L.append(f"| 最终 PC | `0x{res.final_pc:08X}` |")
    L.append(f"| 动态执行条数 | {res.cycles} |")
    if res.dmem_nonzero():
        for addr, v in res.dmem_nonzero():
            L.append(f"| DMEM[`0x{addr:08X}`] | `0x{v:08X}`（{s32(v)}） |")
    L.append("")
    return "\n".join(L)


# --------------------------------------------------------------------------
# 子命令
# --------------------------------------------------------------------------

def cmd_asm(args) -> int:
    with open(args.src, "r", encoding="utf-8") as f:
        src = f.read()
    code, listing = assemble(src)
    write_hex(args.out, code)
    print(f"[asm] {args.src} -> {args.out}  共 {len(code)} 条指令")
    if args.listing:
        for line in listing:
            print("       " + line)
    return 0


def cmd_run(args) -> int:
    words = read_hex(args.hex)
    res = simulate(words, max_cycles=args.max_cycles, case=args.name or "", hex_path=args.hex)
    print(f"程序      : {args.hex}")
    print(f"执行条数  : {res.cycles}")
    print(f"停机      : {res.halted}")
    print(f"最终 PC   : 0x{res.final_pc:08X}")
    print("寄存器    :")
    for i in range(32):
        if res.x[i] != 0 or i == 0:
            print(f"  x{i:<2} = 0x{res.x[i]:08X}  ({s32(res.x[i])})")
    if res.dmem_nonzero():
        print("DMEM      :")
        for addr, v in res.dmem_nonzero():
            print(f"  [0x{addr:03X}] = 0x{v:08X}  ({s32(v)})")
    for w in res.warnings:
        print("WARN:", w)
    if args.json:
        with open(args.json, "w", encoding="utf-8") as f:
            json.dump({
                "case": args.name or "",
                "hex": args.hex,
                "cycles": res.cycles,
                "halted": res.halted,
                "final_pc": res.final_pc,
                "regs": res.x,
                "dmem": [{"addr": a, "value": v} for a, v in res.dmem_nonzero()],
                "warnings": res.warnings,
            }, f, ensure_ascii=False, indent=2)
        print(f"[json] -> {args.json}")
    return 0 if res.halted and res.illegal_at is None else 1


def cmd_report(args) -> int:
    words = read_hex(args.hex)
    res = simulate(words, max_cycles=args.max_cycles, case=args.name or "", hex_path=args.hex)
    md = render_md(res, args.name or os.path.basename(args.hex), args.hex)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)) or ".", exist_ok=True)
    with open(args.out, "w", encoding="utf-8", newline="\n") as f:
        f.write(md)
    print(f"[report] {args.hex} -> {args.out}  ({res.cycles} 条，halt={res.halted})")
    return 0 if res.halted and res.illegal_at is None else 1


def cmd_suite(args) -> int:
    root = os.path.abspath(args.root)
    manifest = os.path.join(root, "program", "cases.manifest.json")
    with open(manifest, "r", encoding="utf-8") as f:
        man = json.load(f)
    outdir = os.path.join(root, "program", "expected")
    os.makedirs(outdir, exist_ok=True)
    rc = 0
    for case in man["cases"]:
        name = case["name"]
        asm = os.path.join(root, "program", "cases", name + ".asm")
        hexp = os.path.join(root, "program", "cases", name + ".hex")
        if not os.path.exists(asm):
            print(f"[skip] 缺少 {asm}", file=sys.stderr)
            rc = 1
            continue
        with open(asm, "r", encoding="utf-8") as f:
            code, _ = assemble(f.read())
        write_hex(hexp, code)
        words = read_hex(hexp)
        res = simulate(words, max_cycles=case.get("maxCycles", 4096), case=name, hex_path=hexp)
        md = render_md(res, name, os.path.join("program", "cases", name + ".hex"))
        with open(os.path.join(outdir, name + ".md"), "w", encoding="utf-8", newline="\n") as f:
            f.write(md)
        status = "OK" if (res.halted and res.illegal_at is None) else "FAIL"
        if status == "FAIL":
            rc = 1
        print(f"[suite] {name:<14} instr={len(code):<3} cycles={res.cycles:<5} "
              f"pc=0x{res.final_pc:04X} halt={res.halted} {status}")

    default = man.get("default")
    if default:
        pairs = [
            (os.path.join(root, "program", "cases", default + ".asm"),
             os.path.join(root, "program", "test_program.asm")),
            (os.path.join(root, "program", "cases", default + ".hex"),
             os.path.join(root, "program", "test_program.hex")),
            (os.path.join(outdir, default + ".md"),
             os.path.join(root, "program", "expected_results.md")),
        ]
        for s, d in pairs:
            if os.path.exists(s):
                shutil.copyfile(s, d)
        print(f"[suite] 默认程序 '{default}' 已同步为 program/test_program.asm / .hex / expected_results.md")
    return rc


def main(argv: list[str]) -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass

    ap = argparse.ArgumentParser(description="RV32I 子集独立参考模型 / 汇编器")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("asm", help="汇编 .asm -> .hex")
    p.add_argument("src")
    p.add_argument("-o", "--out", required=True)
    p.add_argument("--listing", action="store_true", help="同时打印地址/助记符清单")
    p.set_defaults(func=cmd_asm)

    p = sub.add_parser("run", help="解释执行 .hex")
    p.add_argument("hex")
    p.add_argument("--name", default="")
    p.add_argument("--max-cycles", type=int, default=4096)
    p.add_argument("--json", default="")
    p.set_defaults(func=cmd_run)

    p = sub.add_parser("report", help="生成 expected_results.md")
    p.add_argument("hex")
    p.add_argument("--name", default="")
    p.add_argument("-o", "--out", required=True)
    p.add_argument("--max-cycles", type=int, default=4096)
    p.set_defaults(func=cmd_report)

    p = sub.add_parser("suite", help="对工程内全部用例做 asm + report")
    p.add_argument("root", nargs="?", default=".")
    p.set_defaults(func=cmd_suite)

    p = sub.add_parser("dump", help="输出参考模型的 STATE 转储（供 TB 对齐 / 自测）")
    p.add_argument("hex")
    p.add_argument("-o", "--out", default="")
    p.add_argument("--max-cycles", type=int, default=4096)
    p.set_defaults(func=cmd_dump)

    p = sub.add_parser("compare", help="把 TB 打出的 STATE 日志和参考模型比对")
    p.add_argument("hex")
    p.add_argument("state")
    p.add_argument("--max-cycles", type=int, default=4096)
    p.set_defaults(func=cmd_compare)

    args = ap.parse_args(argv)
    try:
        return args.func(args)
    except AsmError as e:
        print(f"ERROR: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
