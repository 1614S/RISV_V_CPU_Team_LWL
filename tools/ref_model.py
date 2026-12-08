#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Independent RV32I-subset reference model for the single-cycle CPU project.

Owner: member #7 (control & integration / testbench).

This script is deliberately independent of the team's RTL and of #8's
generator script.  It:

  1. validates program/test_program.hex (format, size, SHA-256, last word);
  2. decodes all static instructions and checks they belong to the 10 required
     instructions and follow the frozen control encoding (contract v1.0 sec. 6);
  3. simulates the program instruction by instruction (RV32I semantics);
  4. cross-checks every table inside program/expected_results.md;
  5. emits sim/exp_*.vh vectors consumed by sim/tb_cpu.v;
  6. emits docs/程序反汇编_v1.0.txt for the report.

Run from anywhere:

    python tools/ref_model.py

Exit code 0 = every check passed, 1 = at least one mismatch.
"""

from __future__ import annotations

import hashlib
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROG_DIR = ROOT / "program"
SIM_DIR = ROOT / "sim"
DOC_DIR = ROOT / "docs"

# SHA-256 published in the "#8 全程序 v1.0 冻结" message (2026-12-08).
EXPECTED_SHA256 = "79D9A114CCDCD6FF3CC033BA0A15C327E230F09036BBA66568B3ECAD38A64F91"

MASK = 0xFFFFFFFF

# Frozen encodings, contract v1.0 sec. 6.1.
ALU_ADD, ALU_SUB, ALU_AND, ALU_OR = 0, 1, 2, 3
IMM_I, IMM_S, IMM_B, IMM_J = 0, 1, 2, 3
WB_ALU, WB_MEM, WB_PC4, WB_ZERO = 0, 1, 2, 3

OP_RTYPE = 0x33
OP_ADDI = 0x13
OP_LOAD = 0x03
OP_STORE = 0x23
OP_BRANCH = 0x63
OP_JAL = 0x6F

HALT_WORD = 0x0000006F


def u32(x: int) -> int:
    return x & MASK


def sext(value: int, bits: int) -> int:
    sign = 1 << (bits - 1)
    value &= (1 << bits) - 1
    return (value ^ sign) - sign


def decode(word: int) -> dict:
    """Decode one word using the frozen subset.  Returns name/fields/control."""
    word = u32(word)
    opcode = word & 0x7F
    rd = (word >> 7) & 0x1F
    funct3 = (word >> 12) & 0x7
    rs1 = (word >> 15) & 0x1F
    rs2 = (word >> 20) & 0x1F
    funct7 = (word >> 25) & 0x7F

    # Safe defaults: every output driven, no latch, no X (contract sec. 6.4).
    ctrl = dict(
        alu_op=ALU_ADD,
        alu_a_sel=0,
        alu_b_sel=0,
        imm_sel=IMM_I,
        reg_write=0,
        wb_sel=WB_ALU,
        mem_read=0,
        mem_write=0,
        branch=0,
        branch_ne=0,
        jump=0,
        illegal=0,
    )
    name = "illegal"

    if opcode == OP_RTYPE:
        ctrl["reg_write"] = 1
        ctrl["wb_sel"] = WB_ALU
        key = (funct7, funct3)
        table = {
            (0x00, 0b000): ("add", ALU_ADD),
            (0x20, 0b000): ("sub", ALU_SUB),
            (0x00, 0b111): ("and", ALU_AND),
            (0x00, 0b110): ("or", ALU_OR),
        }
        if key in table:
            name, ctrl["alu_op"] = table[key]
        else:
            ctrl["illegal"] = 1
    elif opcode == OP_ADDI:
        if funct3 == 0b000:
            name = "addi"
            ctrl.update(alu_op=ALU_ADD, alu_b_sel=1, imm_sel=IMM_I, reg_write=1)
        else:
            ctrl["illegal"] = 1
    elif opcode == OP_LOAD:
        if funct3 == 0b010:
            name = "lw"
            ctrl.update(
                alu_op=ALU_ADD, alu_b_sel=1, imm_sel=IMM_I,
                reg_write=1, mem_read=1, wb_sel=WB_MEM,
            )
        else:
            ctrl["illegal"] = 1
    elif opcode == OP_STORE:
        if funct3 == 0b010:
            name = "sw"
            ctrl.update(alu_op=ALU_ADD, alu_b_sel=1, imm_sel=IMM_S, mem_write=1)
        else:
            ctrl["illegal"] = 1
    elif opcode == OP_BRANCH:
        ctrl.update(alu_op=ALU_SUB, imm_sel=IMM_B)
        if funct3 == 0b000:
            name = "beq"
            ctrl.update(branch=1, branch_ne=0)
        elif funct3 == 0b001:
            name = "bne"
            ctrl.update(branch=1, branch_ne=1)
        else:
            ctrl["illegal"] = 1
    elif opcode == OP_JAL:
        name = "jal"
        ctrl.update(
            alu_op=ALU_ADD, alu_b_sel=0, imm_sel=IMM_J,
            reg_write=1, wb_sel=WB_PC4, jump=1,
        )
    else:
        ctrl["illegal"] = 1

    if ctrl["illegal"]:
        for key in ("reg_write", "mem_read", "mem_write",
                    "branch", "branch_ne", "jump"):
            ctrl[key] = 0

    imm_i = sext((word >> 20) & 0xFFF, 12)
    imm_s = sext(((word >> 25) << 5) | ((word >> 7) & 0x1F), 12)
    imm_b = sext(
        (((word >> 31) & 1) << 12)
        | (((word >> 7) & 1) << 11)
        | (((word >> 25) & 0x3F) << 5)
        | (((word >> 8) & 0xF) << 1),
        13,
    )
    imm_j = sext(
        (((word >> 31) & 1) << 20)
        | (((word >> 12) & 0xFF) << 12)
        | (((word >> 20) & 1) << 11)
        | (((word >> 21) & 0x3FF) << 1),
        21,
    )
    imm_table = {IMM_I: imm_i, IMM_S: imm_s, IMM_B: imm_b, IMM_J: imm_j}
    imm = imm_table[ctrl["imm_sel"]]

    # Which register fields are real operands (I/J immediates overlap rs2/rs1).
    uses_rs1 = name in ("add", "sub", "and", "or", "addi", "lw", "sw", "beq", "bne")
    uses_rs2 = name in ("add", "sub", "and", "or", "sw", "beq", "bne")

    return dict(
        word=word, opcode=opcode, rd=rd, rs1=rs1, rs2=rs2,
        funct3=funct3, funct7=funct7, name=name,
        imm=u32(imm), imm_signed=imm, ctrl=ctrl,
        uses_rs1=uses_rs1, uses_rs2=uses_rs2,
    )


def fmt_instr(d: dict) -> str:
    n, rd, rs1, rs2, imm = d["name"], d["rd"], d["rs1"], d["rs2"], d["imm_signed"]
    if n == "illegal":
        return f".word 0x{d['word']:08X}"
    if n in ("add", "sub", "and", "or"):
        return f"{n} x{rd}, x{rs1}, x{rs2}"
    if n == "addi":
        return f"addi x{rd}, x{rs1}, {imm}"
    if n == "lw":
        return f"lw x{rd}, {imm}(x{rs1})"
    if n == "sw":
        return f"sw x{rs2}, {imm}(x{rs1})"
    if n in ("beq", "bne"):
        return f"{n} x{rs1}, x{rs2}, {imm}"
    if n == "jal":
        return f"jal x{rd}, {imm}"
    return f".word 0x{d['word']:08X}"


def run(words: list[int], max_steps: int = 512) -> dict:
    """Cycle-accurate (single-cycle) architectural simulation."""
    regs = [0] * 32
    dmem = [0] * 256
    pc = 0
    steps = []

    for _ in range(max_steps):
        if pc & 3:
            raise RuntimeError(f"misaligned PC 0x{pc:08X}")
        idx = pc >> 2
        word = words[idx] if idx < len(words) else 0
        d = decode(word)
        c = d["ctrl"]

        rs1_val = regs[d["rs1"]] if d["uses_rs1"] else 0
        rs2_val = regs[d["rs2"]] if d["uses_rs2"] else 0
        alu_a = pc if c["alu_a_sel"] else rs1_val
        alu_b = d["imm"] if c["alu_b_sel"] else rs2_val

        if c["alu_op"] == ALU_ADD:
            alu_res = u32(alu_a + alu_b)
        elif c["alu_op"] == ALU_SUB:
            alu_res = u32(alu_a - alu_b)
        elif c["alu_op"] == ALU_AND:
            alu_res = alu_a & alu_b
        else:
            alu_res = alu_a | alu_b
        zero = alu_res == 0

        addr = alu_res
        aligned = (addr & 3) == 0
        in_range = addr < 0x400
        mem_valid = aligned and in_range
        mem_rdata = dmem[addr >> 2] if (c["mem_read"] and mem_valid) else 0
        wb_data = {
            WB_ALU: alu_res,
            WB_MEM: mem_rdata,
            WB_PC4: u32(pc + 4),
            WB_ZERO: 0,
        }[c["wb_sel"]]

        branch_taken = bool(c["branch"]) and (
            (not zero) if c["branch_ne"] else zero
        )
        pc_next = u32(pc + d["imm"]) if (c["jump"] or branch_taken) else u32(pc + 4)

        step = dict(
            pc=pc, word=word, name=d["name"],
            rs1=d["rs1"], rs2=d["rs2"], rd=d["rd"],
            rs1_val=rs1_val, rs2_val=rs2_val,
            imm=d["imm"], alu_res=alu_res, zero=zero,
            pc_next=pc_next,
            mem_addr=addr if (c["mem_read"] or c["mem_write"]) else None,
            mem_wdata=rs2_val if c["mem_write"] else None,
            mem_rdata=mem_rdata if c["mem_read"] else None,
            wb_data=wb_data if c["reg_write"] else None,
            ctrl=dict(c),
        )
        steps.append(step)

        # Commit (all at the posedge in hardware).
        if c["reg_write"] and d["rd"] != 0:
            regs[d["rd"]] = wb_data
        if c["mem_write"] and mem_valid:
            dmem[addr >> 2] = rs2_val
        regs[0] = 0
        pc = pc_next

        if word == HALT_WORD:
            break
    else:
        raise RuntimeError("program did not halt within %d steps" % max_steps)

    return dict(steps=steps, regs=regs, dmem=dmem, pc=pc)


# --------------------------------------------------------------------------
# expected_results.md parsing (independent of the model above)
# --------------------------------------------------------------------------

def md_table(lines: list[str], prefix: str) -> list[list[str]]:
    start = None
    for i, line in enumerate(lines):
        if line.strip().startswith(prefix):
            start = i
            break
    if start is None:
        raise RuntimeError(f"table not found: {prefix}")

    rows = []
    for line in lines[start + 1:]:
        s = line.strip()
        if not s.startswith("|"):
            if rows:
                break
            continue
        cells = [c.strip() for c in s.strip("|").split("|")]
        if all(re.fullmatch(r":?-{3,}:?", c) for c in cells if c):
            continue
        if cells[0].replace("`", "") in ("PC", "#", "寄存器", "地址", "项目", "指令"):
            continue
        rows.append(cells)
    return rows


def clean(cell: str) -> str:
    return cell.replace("`", "").strip()


def hex_cell(cell: str):
    cell = clean(cell)
    if cell in ("—", "-", ""):
        return None
    if "/" in cell:
        cell = cell.split("/")[-1].strip()
    return int(cell, 16)


def dec_cell(cell: str):
    cell = clean(cell)
    if cell in ("—", "-", ""):
        return None
    if "/" in cell:
        cell = cell.split("/")[0].strip()
    return int(cell, 10)


def ctrl_code(cell: str) -> int:
    cell = clean(cell)
    m = re.search(r"\(([01]+)\)", cell)
    if m:
        return int(m.group(1), 2)
    return int(cell, 0)


# --------------------------------------------------------------------------
# Verification
# --------------------------------------------------------------------------

class Report:
    def __init__(self):
        self.checks = 0
        self.mismatches = []

    def eq(self, label: str, exp, act):
        self.checks += 1
        if exp != act:
            self.mismatches.append((label, exp, act))


def verify_static(rep: Report, static: dict[int, dict], rows: list[list[str]]):
    for row in rows:
        pc = hex_cell(row[0])
        if pc not in static:
            rep.mismatches.append((f"static 0x{pc:08X}", "present", "missing"))
            rep.checks += 1
            continue
        d = static[pc]
        c = d["ctrl"]
        rep.eq(f"0x{pc:08X} alu_op", ctrl_code(row[2]), c["alu_op"])
        rep.eq(f"0x{pc:08X} alu_a_sel", ctrl_code(row[3]), c["alu_a_sel"])
        rep.eq(f"0x{pc:08X} alu_b_sel", ctrl_code(row[4]), c["alu_b_sel"])
        rep.eq(f"0x{pc:08X} imm_sel", ctrl_code(row[5]), c["imm_sel"])
        rep.eq(f"0x{pc:08X} reg_write", ctrl_code(row[6]), c["reg_write"])
        rep.eq(f"0x{pc:08X} wb_sel", ctrl_code(row[7]), c["wb_sel"])


def verify_static_ctrl2(rep: Report, static: dict[int, dict], rows: list[list[str]]):
    for row in rows:
        pc = hex_cell(row[0])
        d = static[pc]
        c = d["ctrl"]
        rep.eq(f"0x{pc:08X} mem_read", ctrl_code(row[2]), c["mem_read"])
        rep.eq(f"0x{pc:08X} mem_write", ctrl_code(row[3]), c["mem_write"])
        rep.eq(f"0x{pc:08X} branch", ctrl_code(row[4]), c["branch"])
        rep.eq(f"0x{pc:08X} branch_ne", ctrl_code(row[5]), c["branch_ne"])
        rep.eq(f"0x{pc:08X} jump", ctrl_code(row[6]), c["jump"])
        rep.eq(f"0x{pc:08X} illegal", ctrl_code(row[7]), c["illegal"])


def verify_dynamic(rep: Report, steps: list[dict],
                   t31: list[list[str]], t32: list[list[str]]):
    for i, s in enumerate(steps):
        row1 = t31[i]
        rep.eq(f"step{i+1} pc", hex_cell(row1[1]), s["pc"])
        if hex_cell(row1[3]) is not None:
            rep.eq(f"step{i+1} rs1", hex_cell(row1[3]), s["rs1_val"])
        if hex_cell(row1[4]) is not None:
            rep.eq(f"step{i+1} rs2", hex_cell(row1[4]), s["rs2_val"])
        if hex_cell(row1[5]) is not None:
            rep.eq(f"step{i+1} imm", hex_cell(row1[5]), s["imm"])
        if hex_cell(row1[6]) is not None:
            rep.eq(f"step{i+1} alu", hex_cell(row1[6]), s["alu_res"])
        rep.eq(f"step{i+1} pc_next", hex_cell(row1[7]), s["pc_next"])

        row2 = t32[i]
        if hex_cell(row2[3]) is not None:
            rep.eq(f"step{i+1} mem_addr", hex_cell(row2[3]), s["mem_addr"])
        if hex_cell(row2[4]) is not None:
            rep.eq(f"step{i+1} mem_wdata", hex_cell(row2[4]), s["mem_wdata"])
        if hex_cell(row2[5]) is not None:
            rep.eq(f"step{i+1} mem_rdata", hex_cell(row2[5]), s["mem_rdata"])
        if hex_cell(row2[6]) is not None:
            rep.eq(f"step{i+1} wb_data", hex_cell(row2[6]), s["wb_data"])


def verify_final(rep: Report, res: dict, t4, t5, t6):
    for row in t4:
        name = clean(row[0])
        idx = int(name[1:])
        rep.eq(f"final {name}", hex_cell(row[2]), res["regs"][idx])

    for row in t5:
        addr = hex_cell(row[0])
        rep.eq(f"dmem[0x{addr:03X}]", hex_cell(row[3]), res["dmem"][addr >> 2])

    # every other DMEM word must stay 0 (program only writes the listed ones)
    listed = {hex_cell(row[0]) >> 2 for row in t5}
    for i, val in enumerate(res["dmem"]):
        if i not in listed and val != 0:
            rep.mismatches.append((f"dmem[0x{i*4:03X}] unexpected", 0, val))
            rep.checks += 1

    for row in t6:
        key = clean(row[0])
        val = clean(row[1])
        if key == "最终 PC":
            rep.eq("final pc", int(val, 16), res["pc"])
        elif key == "动态指令数":
            rep.eq("dynamic count", int(val, 10), len(res["steps"]))
        elif key == "illegal":
            rep.eq("illegal", int(val.split("（")[0]), 0)


def verify_program(name: str, words: list[int], expected: dict | None,
                   vectors: Path, label: str) -> Report:
    rep = Report()
    static = {i * 4: decode(w) for i, w in enumerate(words)}
    illegal = [pc for pc, d in static.items() if d["ctrl"]["illegal"]]
    if illegal:
        rep.mismatches.append(
            (name + " illegal words",
             "none", ", ".join(f"0x{pc:08X}" for pc in illegal)))
        rep.checks += 1
    if words[-1] != HALT_WORD:
        rep.mismatches.append((name + " last word", f"{HALT_WORD:08x}",
                               f"{words[-1]:08x}"))
        rep.checks += 1

    res = run(words)
    static_word_checks = len(words) * 12
    rep.checks += static_word_checks

    if expected is not None:
        verify_static(rep, static, expected["t21"])
        verify_static_ctrl2(rep, static, expected["t22"])
        verify_dynamic(rep, res["steps"], expected["t31"], expected["t32"])
        verify_final(rep, res, expected["t4"], expected["t5"], expected["t6"])

    emit_vectors(vectors, label, res)
    return rep


# --------------------------------------------------------------------------
# Vector emission
# --------------------------------------------------------------------------

VECTOR_FIELDS = [
    ("EXP_PC", 32, lambda s: s["pc"]),
    ("EXP_INSTR", 32, lambda s: s["word"]),
    ("EXP_PCN", 32, lambda s: s["pc_next"]),
    ("EXP_ALU_OP", 3, lambda s: s["ctrl"]["alu_op"]),
    ("EXP_ALU_A_SEL", 1, lambda s: s["ctrl"]["alu_a_sel"]),
    ("EXP_ALU_B_SEL", 1, lambda s: s["ctrl"]["alu_b_sel"]),
    ("EXP_IMM_SEL", 2, lambda s: s["ctrl"]["imm_sel"]),
    ("EXP_WB_SEL", 2, lambda s: s["ctrl"]["wb_sel"]),
    ("EXP_MEM_READ", 1, lambda s: s["ctrl"]["mem_read"]),
    ("EXP_MEM_WRITE", 1, lambda s: s["ctrl"]["mem_write"]),
    ("EXP_BRANCH", 1, lambda s: s["ctrl"]["branch"]),
    ("EXP_BRANCH_NE", 1, lambda s: s["ctrl"]["branch_ne"]),
    ("EXP_JUMP", 1, lambda s: s["ctrl"]["jump"]),
    ("EXP_REG_WRITE", 1, lambda s: s["ctrl"]["reg_write"]),
    ("EXP_ILLEGAL", 1, lambda s: s["ctrl"]["illegal"]),
    ("EXP_RD", 5, lambda s: s["rd"]),
    ("EXP_WB", 32, lambda s: s["wb_data"] or 0),
    ("EXP_MEM_ADDR", 32, lambda s: s["mem_addr"] or 0),
    ("EXP_MEM_WDATA", 32, lambda s: s["mem_wdata"] or 0),
]


def emit_vectors(path: Path, label: str, res: dict):
    steps = res["steps"]
    n = len(steps)
    dmem = [(i * 4, v) for i, v in enumerate(res["dmem"]) if v != 0]

    out = []
    out.append("// ---------------------------------------------------------------------------")
    out.append("// AUTO-GENERATED by tools/ref_model.py -- DO NOT EDIT BY HAND.")
    out.append(f"// {label}")
    out.append(f"// dynamic steps = {n}, halt PC = 0x{res['pc']:08X}")
    out.append("// ---------------------------------------------------------------------------")
    out.append(f"localparam N_STEPS = {n};")
    out.append(f"localparam [31:0] EXP_HALT_PC = 32'h{res['pc']:08X};")
    out.append(f"localparam N_DMEM = {len(dmem)};")
    out.append("")
    for name, width, _ in VECTOR_FIELDS:
        out.append(f"reg [{width - 1}:0] {name} [0:N_STEPS-1];")
    out.append("")
    out.append("reg [31:0] EXP_REGS      [0:31];")
    out.append("reg [31:0] EXP_DMEM_ADDR [0:7];")
    out.append("reg [31:0] EXP_DMEM_VAL  [0:7];")
    out.append("")
    out.append("initial begin")
    for name, width, getter in VECTOR_FIELDS:
        for i, step in enumerate(steps):
            val = getter(step)
            if width == 1:
                out.append(f"  {name}[{i}] = 1'b{val & 1};")
            elif width <= 8:
                out.append(f"  {name}[{i}] = {width}'d{val};")
            else:
                out.append(f"  {name}[{i}] = 32'h{val & MASK:08X};")
    for i, val in enumerate(res["regs"]):
        out.append(f"  EXP_REGS[{i}] = 32'h{val & MASK:08X};")
    for i, (addr, val) in enumerate(dmem):
        out.append(f"  EXP_DMEM_ADDR[{i}] = 32'h{addr:08X};")
        out.append(f"  EXP_DMEM_VAL[{i}]  = 32'h{val & MASK:08X};")
    for i in range(len(dmem), 8):
        out.append(f"  EXP_DMEM_ADDR[{i}] = 32'h00000000;")
        out.append(f"  EXP_DMEM_VAL[{i}]  = 32'h00000000;")
    out.append("end")
    out.append("")
    path.write_text("\n".join(out), encoding="utf-8")


def write_step_table(res: dict):
    """One-line-per-cycle lookup table for debugging a real ERROR line."""
    steps = res["steps"]
    out = [
        "# 逐拍速查表（test_program v1.0）",
        "",
        "> 由 `tools/ref_model.py` 从 HEX 自动生成；`#` 就是 TB 的 `cycle`（从 1 开始）。",
        "> 拿到 `ERROR cycle=N` 后先查第 N 行：如果 pc/instr 对不上，是程序装载或 cycle 计数问题，",
        "> 不要先改 RTL。契约 §8.9 里的 `cycle=12 pc=0x30` 只是格式示意，不是本程序的真实输出。",
        "",
        "| # | PC | instr | 汇编 | pc_next | 本条效果 |",
        "|---|---|---|---|---|---|",
    ]
    for i, s in enumerate(steps, 1):
        d = decode(s["word"])
        c = s["ctrl"]
        if s["word"] == HALT_WORD:
            effect = "停机（PC 保持）"
        elif c["reg_write"] and d["rd"] != 0:
            effect = f"x{d['rd']} = 0x{s['wb_data']:08X}"
            if c["jump"]:
                effect += f"；跳 0x{s['pc_next']:08X}"
        elif c["reg_write"] and d["rd"] == 0:
            effect = "写 x0 忽略"
        elif c["mem_write"]:
            effect = f"DMEM[0x{s['mem_addr']:03X}] = 0x{s['mem_wdata']:08X}"
        elif c["branch"]:
            effect = "跳转" if s["pc_next"] != u32(s["pc"] + 4) else "不跳"
        elif c["jump"]:
            effect = f"跳 0x{s['pc_next']:08X}"
        else:
            effect = ""
        out.append(
            f"| {i} | `0x{s['pc']:08X}` | `{s['word']:08x}` | `{fmt_instr(d)}` | "
            f"`0x{s['pc_next']:08X}` | {effect} |"
        )
    (DOC_DIR / "逐拍速查表.md").write_text("\n".join(out) + "\n", encoding="utf-8")


# --------------------------------------------------------------------------
# Program loading / checks
# --------------------------------------------------------------------------

def load_hex(path: Path) -> tuple[list[int], list[str]]:
    raw = path.read_bytes()
    text = raw.decode("ascii")
    lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
    problems = []
    if len(lines) != 34:
        problems.append(f"line count {len(lines)} != 34")
    for i, ln in enumerate(lines, 1):
        if not re.fullmatch(r"[0-9A-Fa-f]{8}", ln):
            problems.append(f"line {i} not 8 hex digits: {ln!r}")
    if lines and lines[-1].lower() != "0000006f":
        problems.append("last word is not 0000006f")
    words = [int(ln, 16) for ln in lines]
    return words, problems


def write_hex(path: Path, words: list[int]):
    path.write_text("\n".join(f"{w:08x}" for w in words) + "\n", encoding="ascii")


def load_expected_md() -> dict:
    text = (PROG_DIR / "expected_results.md").read_text(encoding="utf-8")
    lines = text.splitlines()
    return dict(
        t21=md_table(lines, "### 2.1"),
        t22=md_table(lines, "### 2.2"),
        t31=md_table(lines, "### 3.1"),
        t32=md_table(lines, "### 3.2"),
        t4=md_table(lines, "## 4."),
        t5=md_table(lines, "## 5."),
        t6=md_table(lines, "## 6."),
    )


def load_coverage_counts() -> dict:
    text = (PROG_DIR / "coverage_matrix.md").read_text(encoding="utf-8")
    rows = md_table(text.splitlines(), "## 1.")
    counts = {}
    for row in rows:
        op = clean(row[0])
        counts[op] = (int(clean(row[1])), int(clean(row[2])))
    return counts


# --------------------------------------------------------------------------
# Smoke programs from contract v1.0 sec. 8.2 / 8.3 / 8.4
# --------------------------------------------------------------------------

SMOKE = {
    "addi": dict(
        lines=["00500293", "00728313", "0000006f"],
        checks="x5=5 x6=12 pc=0x08",
    ),
    "swlw": dict(
        lines=["10000293", "02a00313", "0062a023", "0002a383", "0000006f"],
        checks="x5=0x100 x6=0x2a x7=0x2a DMEM[0x100]=0x2a pc=0x10",
    ),
    "branch": dict(
        lines=["00100293", "00100313", "00628463", "06300393",
               "00629463", "00700413", "008000ef", "06300493", "0000006f"],
        checks="x1=0x1c x5=1 x6=1 x7=0 x8=7 x9=0 pc=0x20",
    ),
}


def check_smoke(name: str, res: dict):
    r = res["regs"]
    pc = res["pc"]
    if name == "addi":
        assert (r[5], r[6], pc) == (5, 12, 0x08), (name, r[5], r[6], hex(pc))
    elif name == "swlw":
        assert (r[5], r[6], r[7], res["dmem"][0x40], pc) == (0x100, 0x2A, 0x2A, 0x2A, 0x10), name
    elif name == "branch":
        expect = {1: 0x1C, 5: 1, 6: 1, 7: 0, 8: 7, 9: 0}
        for k, v in expect.items():
            assert r[k] == v, (name, k, r[k], v)
        assert pc == 0x20, (name, hex(pc))


# --------------------------------------------------------------------------
# main
# --------------------------------------------------------------------------

def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

    DOC_DIR.mkdir(exist_ok=True)
    SIM_DIR.mkdir(exist_ok=True)

    hex_path = PROG_DIR / "test_program.hex"
    words, problems = load_hex(hex_path)
    sha = hashlib.sha256(hex_path.read_bytes()).hexdigest().upper()
    size = hex_path.stat().st_size

    print("== 1. HEX file ==")
    print(f"  lines={len(words)} bytes={size}")
    print(f"  sha256={sha}")
    print(f"  frozen={'OK' if sha == EXPECTED_SHA256 else 'MISMATCH'}")
    for p in problems:
        print(f"  [FAIL] {p}")

    if words[-1] != HALT_WORD:
        print("  cannot simulate: last word is not the halt instruction")
        return 1

    print("\n== 2. decode ==")
    static = {i * 4: decode(w) for i, w in enumerate(words)}
    illegal = [pc for pc, d in static.items() if d["ctrl"]["illegal"]]
    names = {d["name"] for d in static.values()}
    print(f"  static instructions={len(words)} code=0x00000000..0x{(len(words)-1)*4:08X}")
    print(f"  illegal={illegal if illegal else 'none'}")
    print(f"  mnemonics={sorted(names)}")

    print("\n== 3. simulation ==")
    res = run(words)
    print(f"  dynamic steps={len(res['steps'])} final_pc=0x{res['pc']:08X}")
    print(f"  x1=0x{res['regs'][1]:08X} x22={res['regs'][22]} x24={res['regs'][24]}")

    print("\n== 4. cross-check expected_results.md ==")
    expected = load_expected_md()
    rep = Report()
    verify_static(rep, static, expected["t21"])
    verify_static_ctrl2(rep, static, expected["t22"])
    verify_dynamic(rep, res["steps"], expected["t31"], expected["t32"])
    verify_final(rep, res, expected["t4"], expected["t5"], expected["t6"])
    print(f"  table rows: static {len(expected['t21'])}/{len(expected['t22'])}, "
          f"dynamic {len(expected['t31'])}/{len(expected['t32'])}, "
          f"regs {len(expected['t4'])}, dmem {len(expected['t5'])}")
    print(f"  checks={rep.checks} mismatches={len(rep.mismatches)}")
    for label, exp, act in rep.mismatches[:20]:
        print(f"    [MISMATCH] {label}: expected {exp!r}, actual {act!r}")

    print("\n== 4b. coverage_matrix.md counts ==")
    cov = load_coverage_counts()
    static_counts = Counter(d["name"] for d in static.values())
    dynamic_counts = Counter(s["name"] for s in res["steps"])
    coverage_ok = True
    for op in ("add", "sub", "and", "or", "addi", "lw", "sw", "beq", "bne", "jal"):
        s_exp, d_exp = cov.get(op, (-1, -1))
        s_act = static_counts.get(op, 0)
        d_act = dynamic_counts.get(op, 0)
        same = (s_exp, d_exp) == (s_act, d_act)
        coverage_ok = coverage_ok and same
        print(f"  {op:5s} static {s_act:2d} (matrix {s_exp:2d})   "
              f"dynamic {d_act:2d} (matrix {d_exp:2d})   {'OK' if same else 'DIFF'}")

    cov_text = (PROG_DIR / "coverage_matrix.md").read_text(encoding="utf-8")
    m = re.search(r"动态执行总数：(\d+) 条（静态 (\d+) 条", cov_text)
    if m:
        total_ok = (int(m.group(1)) == len(res["steps"])
                    and int(m.group(2)) == len(static))
        coverage_ok = coverage_ok and total_ok
        print(f"  total  static {len(static)} / dynamic {len(res['steps'])}   "
              f"{'OK' if total_ok else 'DIFF'}")
    else:
        coverage_ok = False
        print("  [FAIL] cannot parse the total line")

    print("\n== 5. TB vectors ==")
    emit_vectors(SIM_DIR / "exp_full.vh", "test_program.hex v1.0", res)
    print(f"  sim/exp_full.vh  steps={len(res['steps'])}")

    print("\n== 6. smoke programs ==")
    for name, spec in SMOKE.items():
        words_s = [int(x, 16) for x in spec["lines"]]
        hex_file = PROG_DIR / f"smoke_{name}.hex"
        write_hex(hex_file, words_s)
        res_s = run(words_s)
        check_smoke(name, res_s)
        emit_vectors(SIM_DIR / f"exp_{name}.vh", f"smoke_{name}.hex", res_s)
        print(f"  {hex_file.name}: steps={len(res_s['steps'])} pc=0x{res_s['pc']:02X} "
              f"-> sim/exp_{name}.vh")

    print("\n== 7. disassembly ==")
    dis = ["# test_program.hex v1.0 disassembly (from machine code, independent of #8)"]
    for pc, d in static.items():
        dis.append(f"0x{pc:08X}  {d['word']:08x}  {fmt_instr(d)}")
    (DOC_DIR / "程序反汇编_v1.0.txt").write_text("\n".join(dis) + "\n", encoding="utf-8")
    print(f"  docs/ disassembly written ({len(static)} lines)")
    write_step_table(res)
    print(f"  docs/ step lookup table written ({len(res['steps'])} rows)")

    ok = (not problems and sha == EXPECTED_SHA256 and not illegal
          and not rep.mismatches and coverage_ok)
    print("\n" + ("RESULT: PASS" if ok else "RESULT: FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
