#!/usr/bin/env python3
"""Assemble the full-program test and generate independent expected results.

This script is intentionally self-contained (standard library only).  It
implements the ten RV32I instructions used by the course project, assembles
program/test_program.asm into program/test_program.hex, and runs a small
instruction-level reference model to produce program/expected_results.md and
program/coverage_matrix.md.

The model is independent of the RTL: it does not read any DUT output.
"""

from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
ASM_PATH = ROOT / "program" / "test_program.asm"
HEX_PATH = ROOT / "program" / "test_program.hex"
EXPECTED_PATH = ROOT / "program" / "expected_results.md"
COVERAGE_PATH = ROOT / "program" / "coverage_matrix.md"

MASK = 0xFFFFFFFF
REG_RE = re.compile(r"^(?:x|X)(\d+)$")
LABEL_RE = re.compile(r"^[A-Za-z_]\w*$")
MEM_RE = re.compile(r"^\s*(-?(?:0[xX][0-9a-fA-F]+|\d+))\s*\(\s*(?:x|X)(\d+)\s*\)\s*$")

R_OPS = {
    "add": (0, 0x00),
    "sub": (0, 0x20),
    "and": (7, 0x00),
    "or":  (6, 0x00),
}
R_DECODE = {(funct7, funct3): op for op, (funct3, funct7) in R_OPS.items()}

ALU_NAME = {"add": "ADD", "sub": "SUB", "and": "AND", "or": "OR"}
ALU_CODE = {"ADD": "000", "SUB": "001", "AND": "010", "OR": "011"}
IMM_CODE = {"I": "00", "S": "01", "B": "10", "J": "11"}
WB_CODE = {"ALU": "00", "MEM": "01", "PC4": "10", "ZERO": "11"}


def hx(value):
    return f"0x{value & MASK:08X}"


def signed(value):
    value &= MASK
    return value if value < 0x80000000 else value - 0x100000000


def signed_hex(value):
    return f"{signed(value)} / {hx(value)}"


def reg_num(text):
    m = REG_RE.fullmatch(text.strip())
    if not m:
        raise ValueError(f"bad register: {text!r}")
    n = int(m.group(1))
    if not 0 <= n <= 31:
        raise ValueError(f"register out of range: {text!r}")
    return n


def parse_int(text):
    return int(text.strip(), 0)


def sext(value, bits):
    value &= (1 << bits) - 1
    if value & (1 << (bits - 1)):
        value -= 1 << bits
    return value


def enc_r(opcode, rd, funct3, rs1, rs2, funct7):
    return (
        ((funct7 & 0x7F) << 25)
        | ((rs2 & 0x1F) << 20)
        | ((rs1 & 0x1F) << 15)
        | ((funct3 & 0x7) << 12)
        | ((rd & 0x1F) << 7)
        | (opcode & 0x7F)
    )


def enc_i(opcode, rd, funct3, rs1, imm):
    if not -2048 <= imm <= 2047:
        raise ValueError(f"I-immediate out of range: {imm}")
    return (
        ((imm & 0xFFF) << 20)
        | ((rs1 & 0x1F) << 15)
        | ((funct3 & 0x7) << 12)
        | ((rd & 0x1F) << 7)
        | (opcode & 0x7F)
    )


def enc_s(opcode, rs2, funct3, rs1, imm):
    if not -2048 <= imm <= 2047:
        raise ValueError(f"S-immediate out of range: {imm}")
    u = imm & 0xFFF
    return (
        (((u >> 5) & 0x7F) << 25)
        | ((rs2 & 0x1F) << 20)
        | ((rs1 & 0x1F) << 15)
        | ((funct3 & 0x7) << 12)
        | ((u & 0x1F) << 7)
        | (opcode & 0x7F)
    )


def enc_b(opcode, rs2, funct3, rs1, imm):
    if imm % 2:
        raise ValueError(f"B-immediate must be even: {imm}")
    if not -4096 <= imm <= 4094:
        raise ValueError(f"B-immediate out of range: {imm}")
    u = imm & 0x1FFF
    b12 = (u >> 12) & 1
    b11 = (u >> 11) & 1
    b10_5 = (u >> 5) & 0x3F
    b4_1 = (u >> 1) & 0xF
    return (
        (b12 << 31)
        | (b10_5 << 25)
        | ((rs2 & 0x1F) << 20)
        | ((rs1 & 0x1F) << 15)
        | ((funct3 & 0x7) << 12)
        | (b4_1 << 8)
        | (b11 << 7)
        | (opcode & 0x7F)
    )


def enc_j(opcode, rd, imm):
    if imm % 2:
        raise ValueError(f"J-immediate must be even: {imm}")
    if not -(1 << 20) <= imm <= (1 << 20) - 2:
        raise ValueError(f"J-immediate out of range: {imm}")
    u = imm & 0x1FFFFF
    b20 = (u >> 20) & 1
    b19_12 = (u >> 12) & 0xFF
    b11 = (u >> 11) & 1
    b10_1 = (u >> 1) & 0x3FF
    return (
        (b20 << 31)
        | (b10_1 << 21)
        | (b11 << 20)
        | (b19_12 << 12)
        | ((rd & 0x1F) << 7)
        | (opcode & 0x7F)
    )


class Assembler:
    def __init__(self, text):
        self.labels = {}
        self.items = []
        self.words = []
        self.pc_to_asm = {}
        self._first_pass(text)
        self._second_pass()

    def _first_pass(self, text):
        pc = 0
        for lineno, raw in enumerate(text.splitlines(), 1):
            line = raw.split("#", 1)[0].strip()
            if not line:
                continue
            if line.startswith("."):
                continue
            while ":" in line:
                label, rest = line.split(":", 1)
                label = label.strip()
                if label:
                    if not LABEL_RE.fullmatch(label):
                        raise ValueError(f"line {lineno}: bad label {label!r}")
                    if label in self.labels:
                        raise ValueError(f"line {lineno}: duplicate label {label!r}")
                    self.labels[label] = pc
                line = rest.strip()
                if not line:
                    break
            if line:
                self.items.append((pc, line, lineno))
                pc += 4

    def _second_pass(self):
        for pc, line, lineno in self.items:
            try:
                word = self._encode(line, pc)
            except Exception as exc:
                raise ValueError(f"line {lineno}: {line!r}: {exc}") from exc
            self.words.append(word)
            self.pc_to_asm[pc] = line

    def _resolve(self, text, pc):
        text = text.strip()
        if text in self.labels:
            return self.labels[text] - pc
        return parse_int(text)

    def _mem(self, text):
        m = MEM_RE.fullmatch(text)
        if not m:
            raise ValueError(f"bad memory operand: {text!r}")
        return parse_int(m.group(1)), reg_num("x" + m.group(2))

    def _encode(self, text, pc):
        parts = text.split(None, 1)
        op = parts[0].lower()
        rest = parts[1] if len(parts) > 1 else ""
        ops = [x.strip() for x in rest.split(",")] if rest.strip() else []

        if op in R_OPS:
            if len(ops) != 3:
                raise ValueError("R-type needs rd, rs1, rs2")
            rd, rs1, rs2 = map(reg_num, ops)
            funct3, funct7 = R_OPS[op]
            return enc_r(0x33, rd, funct3, rs1, rs2, funct7)

        if op == "addi":
            if len(ops) != 3:
                raise ValueError("addi needs rd, rs1, imm")
            rd, rs1 = reg_num(ops[0]), reg_num(ops[1])
            imm = parse_int(ops[2])
            return enc_i(0x13, rd, 0, rs1, imm)

        if op == "lw":
            if len(ops) != 2:
                raise ValueError("lw needs rd, imm(rs1)")
            rd = reg_num(ops[0])
            imm, rs1 = self._mem(ops[1])
            return enc_i(0x03, rd, 2, rs1, imm)

        if op == "sw":
            if len(ops) != 2:
                raise ValueError("sw needs rs2, imm(rs1)")
            rs2 = reg_num(ops[0])
            imm, rs1 = self._mem(ops[1])
            return enc_s(0x23, rs2, 2, rs1, imm)

        if op in ("beq", "bne"):
            if len(ops) != 3:
                raise ValueError(f"{op} needs rs1, rs2, target")
            rs1, rs2 = reg_num(ops[0]), reg_num(ops[1])
            imm = self._resolve(ops[2], pc)
            funct3 = 0 if op == "beq" else 1
            return enc_b(0x63, rs2, funct3, rs1, imm)

        if op == "jal":
            if len(ops) != 2:
                raise ValueError("jal needs rd, target")
            rd = reg_num(ops[0])
            imm = self._resolve(ops[1], pc)
            return enc_j(0x6F, rd, imm)

        raise ValueError(f"unsupported instruction {op!r}")


def decode(word):
    opcode = word & 0x7F
    rd = (word >> 7) & 0x1F
    funct3 = (word >> 12) & 0x7
    rs1 = (word >> 15) & 0x1F
    rs2 = (word >> 20) & 0x1F
    funct7 = (word >> 25) & 0x7F

    if opcode == 0x33:
        op = R_DECODE.get((funct7, funct3))
        if op is None:
            return {"op": "illegal"}
        return {"op": op, "rd": rd, "rs1": rs1, "rs2": rs2, "imm": 0}
    if opcode == 0x13 and funct3 == 0:
        return {"op": "addi", "rd": rd, "rs1": rs1, "rs2": 0,
                "imm": sext((word >> 20) & 0xFFF, 12)}
    if opcode == 0x03 and funct3 == 2:
        return {"op": "lw", "rd": rd, "rs1": rs1, "rs2": 0,
                "imm": sext((word >> 20) & 0xFFF, 12)}
    if opcode == 0x23 and funct3 == 2:
        imm = ((word >> 25) << 5) | ((word >> 7) & 0x1F)
        return {"op": "sw", "rd": 0, "rs1": rs1, "rs2": rs2,
                "imm": sext(imm, 12)}
    if opcode == 0x63 and funct3 in (0, 1):
        imm = (
            (((word >> 31) & 1) << 12)
            | (((word >> 7) & 1) << 11)
            | (((word >> 25) & 0x3F) << 5)
            | (((word >> 8) & 0xF) << 1)
        )
        return {"op": "beq" if funct3 == 0 else "bne", "rd": 0,
                "rs1": rs1, "rs2": rs2, "imm": sext(imm, 13)}
    if opcode == 0x6F:
        imm = (
            (((word >> 31) & 1) << 20)
            | (((word >> 12) & 0xFF) << 12)
            | (((word >> 20) & 1) << 11)
            | (((word >> 21) & 0x3FF) << 1)
        )
        return {"op": "jal", "rd": rd, "rs1": 0, "rs2": 0,
                "imm": sext(imm, 21)}
    return {"op": "illegal"}


def control_for(d):
    op = d["op"]
    c = {
        "alu_op": "ADD",
        "alu_a_sel": 0,
        "alu_b_sel": 0,
        "imm_sel": "I",
        "reg_write": 0,
        "wb_sel": "ALU",
        "mem_read": 0,
        "mem_write": 0,
        "branch": 0,
        "branch_ne": 0,
        "jump": 0,
        "illegal": 0,
    }
    if op in ("add", "sub", "and", "or"):
        c["alu_op"] = ALU_NAME[op]
        c["reg_write"] = 1
        c["wb_sel"] = "ALU"
    elif op == "addi":
        c["alu_op"] = "ADD"
        c["alu_b_sel"] = 1
        c["imm_sel"] = "I"
        c["reg_write"] = 1
        c["wb_sel"] = "ALU"
    elif op == "lw":
        c["alu_op"] = "ADD"
        c["alu_b_sel"] = 1
        c["imm_sel"] = "I"
        c["reg_write"] = 1
        c["wb_sel"] = "MEM"
        c["mem_read"] = 1
    elif op == "sw":
        c["alu_op"] = "ADD"
        c["alu_b_sel"] = 1
        c["imm_sel"] = "S"
        c["wb_sel"] = "ALU"
        c["mem_write"] = 1
    elif op in ("beq", "bne"):
        c["alu_op"] = "SUB"
        c["alu_b_sel"] = 0
        c["imm_sel"] = "B"
        c["branch"] = 1
        c["branch_ne"] = 1 if op == "bne" else 0
    elif op == "jal":
        c["alu_op"] = "ADD"
        c["alu_a_sel"] = 0
        c["alu_b_sel"] = 0
        c["imm_sel"] = "J"
        c["reg_write"] = 1
        c["wb_sel"] = "PC4"
        c["jump"] = 1
    else:
        c["illegal"] = 1
        c["reg_write"] = 0
        c["mem_read"] = 0
        c["mem_write"] = 0
        c["branch"] = 0
        c["branch_ne"] = 0
        c["jump"] = 0
    return c


def run_model(words, pc_to_asm):
    regs = [0] * 32
    dmem = [0] * 256
    pc = 0
    trace = []
    step = 0

    while True:
        if pc < 0 or pc % 4 != 0 or pc // 4 >= len(words):
            raise RuntimeError(f"PC out of instruction memory: {hx(pc)}")
        instr = words[pc // 4]
        d = decode(instr)
        if d["op"] == "illegal":
            raise RuntimeError(f"illegal instruction {instr:08x} at {hx(pc)}")

        op = d["op"]
        c = control_for(d)
        rs1_val = regs[d["rs1"]] if d["rs1"] != 0 else 0
        rs2_val = regs[d["rs2"]] if d["rs2"] != 0 else 0
        imm = d["imm"]

        alu_a = rs1_val
        alu_b = rs2_val
        alu_result = None
        zero = None
        branch_taken = 0
        mem_addr = None
        mem_wdata = None
        mem_rdata = None
        wb_data = None
        rd_write = 0
        rd_value = None
        effect = ""

        if op in ("add", "sub", "and", "or"):
            if op == "add":
                alu_result = (rs1_val + rs2_val) & MASK
            elif op == "sub":
                alu_result = (rs1_val - rs2_val) & MASK
            elif op == "and":
                alu_result = (rs1_val & rs2_val) & MASK
            else:
                alu_result = (rs1_val | rs2_val) & MASK
            wb_data = alu_result
            pc_next = (pc + 4) & MASK

        elif op == "addi":
            alu_b = imm
            alu_result = (rs1_val + imm) & MASK
            wb_data = alu_result
            pc_next = (pc + 4) & MASK

        elif op == "lw":
            alu_b = imm
            alu_result = (rs1_val + imm) & MASK
            mem_addr = alu_result
            if 0 <= mem_addr < 0x400 and mem_addr % 4 == 0:
                mem_rdata = dmem[mem_addr >> 2]
            else:
                mem_rdata = 0
            wb_data = mem_rdata
            pc_next = (pc + 4) & MASK

        elif op == "sw":
            alu_b = imm
            alu_result = (rs1_val + imm) & MASK
            mem_addr = alu_result
            mem_wdata = rs2_val
            if 0 <= mem_addr < 0x400 and mem_addr % 4 == 0:
                dmem[mem_addr >> 2] = mem_wdata & MASK
            pc_next = (pc + 4) & MASK
            effect = f"DMEM[{hx(mem_addr)}] <- {signed_hex(mem_wdata)}"

        elif op in ("beq", "bne"):
            alu_b = rs2_val
            alu_result = (rs1_val - rs2_val) & MASK
            zero = 1 if alu_result == 0 else 0
            taken = (zero == 1) if op == "beq" else (zero == 0)
            branch_taken = 1 if taken else 0
            pc_next = ((pc + imm) if taken else (pc + 4)) & MASK
            effect = ("taken" if taken else "not taken") + f" -> {hx(pc_next)}"

        elif op == "jal":
            wb_data = (pc + 4) & MASK
            pc_next = (pc + imm) & MASK
            effect = f"link {hx(pc + 4)}; jump {hx(pc_next)}"
        else:
            raise RuntimeError(f"unsupported op {op}")

        if op in ("add", "sub", "and", "or", "addi", "lw", "jal"):
            if d["rd"] != 0:
                rd_write = 1
                regs[d["rd"]] = wb_data & MASK
                rd_value = regs[d["rd"]]
            else:
                rd_write = 0
                rd_value = 0

        if op in ("add", "sub", "and", "or", "addi", "lw") and d["rd"] != 0:
            effect = f"x{d['rd']} <- {signed_hex(rd_value)}"
        elif op in ("addi", "lw") and d["rd"] == 0:
            effect = "rd=x0 write ignored"
        elif op == "jal" and d["rd"] != 0:
            effect = f"x{d['rd']} <- {signed_hex(pc + 4)}; jump {hx(pc_next)}"
        elif op == "jal" and d["rd"] == 0:
            effect = f"link {hx(pc + 4)}; rd=x0 ignored; jump {hx(pc_next)}"

        if op == "jal" and d["rd"] == 0 and imm == 0:
            effect += "; stop"

        trace.append({
            "step": step + 1,
            "pc": pc,
            "instr": instr,
            "asm": pc_to_asm.get(pc, "?"),
            "op": op,
            "rd": d["rd"],
            "rs1": d["rs1"],
            "rs2": d["rs2"],
            "rs1_val": rs1_val,
            "rs2_val": rs2_val,
            "imm": imm,
            "alu_result": alu_result,
            "zero": zero,
            "branch_taken": branch_taken,
            "mem_addr": mem_addr,
            "mem_wdata": mem_wdata,
            "mem_rdata": mem_rdata,
            "wb_data": wb_data,
            "rd_write": rd_write,
            "rd_value": rd_value,
            "pc_next": pc_next,
            "effect": effect,
            "ctrl": c,
        })

        step += 1
        regs[0] = 0
        if op == "jal" and d["rd"] == 0 and imm == 0:
            final_pc = pc
            break
        pc = pc_next
        if step > 1000:
            raise RuntimeError("program did not stop within 1000 instructions")

    return regs, dmem, final_pc, trace


def ctrl_name(value):
    if value is None:
        return "—"
    return str(value)


def static_rows(asm):
    rows = []
    for index, word in enumerate(asm.words):
        pc = index * 4
        d = decode(word)
        c = control_for(d)
        rows.append((pc, word, asm.pc_to_asm[pc], d, c))
    return rows


def write_hex(asm):
    lines = [f"{word:08x}" for word in asm.words]
    HEX_PATH.write_text("\n".join(lines) + "\n", encoding="ascii")
    return lines


def write_expected(asm, rows, regs, dmem, final_pc, trace):
    out = []
    out.append("# 全程序测试预期结果")
    out.append("")
    out.append("- 版本：v1.0（2026-12-08）")
    out.append(f"- 汇编源文件：`program/test_program.asm`")
    out.append(f"- 机器码文件：`program/test_program.hex`")
    out.append("- 生成脚本：`tools/build_test_program.py`（可重新生成 HEX 和本表）")
    out.append(f"- 指令条数：{len(asm.words)} 条（静态）")
    out.append(f"- 代码地址：`0x00000000`–`{hx(max(0, (len(asm.words) - 1) * 4))}`")
    out.append(f"- 停机指令：`{hx(final_pc)}`，机器码 `{asm.words[final_pc // 4]:08x}`")
    out.append(f"- 动态执行的指令数：{len(trace)} 条")
    out.append(f"- 建议 `MAX_CYCLES`：≥ 64（本程序动态执行 {len(trace)} 条指令，留足复位/停机余量）")
    out.append("")
    out.append("> 本表由独立 RV32I 子集参考模型按规范生成，未使用 DUT 输出。"
               "验证组仍需用另一套方法独立复算，不能拿本表直接当“已验证”。")
    out.append("")

    out.append("## 1. 程序结构")
    out.append("")
    out.append("| 区块 | 地址 | 内容 |")
    out.append("|---|---|---|")
    out.append(f"| 代码 | `0x00000000`–`{hx(max(0, (len(asm.words) - 1) * 4))}` | {len(asm.words)} 条指令，最后一条为 `jal x0,0` |")
    out.append("| 数据 | `0x00000100` | `DMEM[0x100] = 42` |")
    out.append("| 数据 | `0x00000104` | `DMEM[0x104] = -2` |")
    out.append("")
    out.append("DMEM 其余字保持上电初值 0。IMEM 从 `program/test_program.hex` 按行装入，"
               "第 1 行对应地址 0，之后每条加 4。")
    out.append("")

    out.append(f"## 2. 静态控制信号（全部 {len(asm.words)} 条，包含被跳过的哨兵指令）")
    out.append("")
    out.append("### 2.1 ALU、立即数、写回")
    out.append("")
    out.append("| PC | 指令 | alu_op | alu_a_sel | alu_b_sel | imm_sel | reg_write | wb_sel |")
    out.append("|---|---|---|---|---|---|---|---|")
    for pc, word, text, d, c in rows:
        out.append(
            f"| `{hx(pc)}` | `{text}` | {c['alu_op']}({ALU_CODE[c['alu_op']]}) | "
            f"{c['alu_a_sel']} | {c['alu_b_sel']} | {c['imm_sel']}({IMM_CODE[c['imm_sel']]}) | "
            f"{c['reg_write']} | {c['wb_sel']}({WB_CODE[c['wb_sel']]}) |"
        )
    out.append("")
    out.append("### 2.2 访存、分支、跳转、非法")
    out.append("")
    out.append("| PC | 指令 | mem_read | mem_write | branch | branch_ne | jump | illegal |")
    out.append("|---|---|---|---|---|---|---|---|")
    for pc, word, text, d, c in rows:
        out.append(
            f"| `{hx(pc)}` | `{text}` | {c['mem_read']} | {c['mem_write']} | "
            f"{c['branch']} | {c['branch_ne']} | {c['jump']} | {c['illegal']} |"
        )
    out.append("")
    out.append("未使用的信号按规范表 6.2/6.3 填安全默认值，不写 X。"
               "例如 `jal` 的 `alu_op=ADD`、`alu_a_sel=0`、`alu_b_sel=0`；"
               "`sw/beq/bne` 的 `wb_sel=ALU(00)`。")
    out.append("")

    out.append(f"## 3. 动态执行轨迹（{len(trace)} 条实际执行指令）")
    out.append("")
    out.append("### 3.1 操作数与 ALU 结果")
    out.append("")
    out.append("| # | PC | 指令 | rs1 | rs2 | imm | alu_result | pc_next |")
    out.append("|---|---|---|---|---|---|---|---|")
    for t in trace:
        imm_text = "—" if t["op"] in R_OPS else signed_hex(t["imm"])
        alu_text = "—" if t["alu_result"] is None else signed_hex(t["alu_result"])
        out.append(
            f"| {t['step']} | `{hx(t['pc'])}` | `{t['asm']}` | "
            f"{signed_hex(t['rs1_val'])} | {signed_hex(t['rs2_val'])} | {imm_text} | "
            f"{alu_text} | `{hx(t['pc_next'])}` |"
        )
    out.append("")
    out.append("### 3.2 访存、写回与效果")
    out.append("")
    out.append("| # | PC | 指令 | mem_addr | mem_wdata | mem_rdata | wb_data | 效果 |")
    out.append("|---|---|---|---|---|---|---|---|")
    for t in trace:
        def show(value):
            return "—" if value is None else signed_hex(value)

        out.append(
            f"| {t['step']} | `{hx(t['pc'])}` | `{t['asm']}` | "
            f"{'—' if t['mem_addr'] is None else hx(t['mem_addr'])} | "
            f"{show(t['mem_wdata'])} | {show(t['mem_rdata'])} | {show(t['wb_data'])} | "
            f"{t['effect']} |"
        )
    out.append("")

    out.append("## 4. 最终寄存器值")
    out.append("")
    out.append("上电复位后 32 个寄存器全为 0；下表是停机时的值。")
    out.append("")
    out.append("| 寄存器 | 十进制 | 十六进制 |")
    out.append("|---|---|---|")
    for i, value in enumerate(regs):
        out.append(f"| x{i} | {signed(value)} | `{hx(value)}` |")
    out.append("")
    out.append("关键点：`x0=0`；若 TB 观察 `dut.u_regfile.regs[0]`，它也必须仍为 0"
               "（写 x0 被忽略，不能只靠读口返回 0）。`x1=0x6C`（`jal` 的链接值）；"
               "`x21=0`、`x23=0`（跳转跳过哨兵）；`x22=99`、`x24=99`（哨兵被执行）；"
               "`x25=0`、`x26=0`；`x27=-2`、`x28=2`、`x29=-2`（补充负数/正数结果）。")
    out.append("")

    out.append("## 5. 关键 DMEM")
    out.append("")
    out.append("| 地址 | 字索引 | 十进制 | 十六进制 |")
    out.append("|---|---|---|---|")
    for addr in (0x100, 0x104):
        value = dmem[addr >> 2]
        out.append(f"| `{hx(addr)}` | {addr >> 2} | {signed(value)} | `{hx(value)}` |")
    out.append("")
    out.append("其余 DMEM 字为 0。")
    out.append("")

    out.append("## 6. 最终状态")
    out.append("")
    out.append("| 项目 | 期望值 |")
    out.append("|---|---|")
    out.append(f"| 最终 PC | `{hx(final_pc)}` |")
    out.append(f"| 最终 instr | `{asm.words[final_pc // 4]:08x}`（`jal x0,0`） |")
    out.append("| illegal | 0（全程） |")
    out.append(f"| 动态指令数 | {len(trace)} |")
    out.append(f"| 停机行为 | `jal x0,0` 写 x0 被忽略，PC 保持 `{hx(final_pc)}` |")
    out.append("")
    out.append("## 7. 核对要点")
    out.append("")
    out.append("1. `add/sub/and/or/addi` 都同时有正数和负数用例；")
    out.append("2. `sw -> lw` 覆盖 `0x100` 和 `0x104` 两个字，且地址 4 字节对齐；")
    out.append("3. `beq` 覆盖跳和不跳，`bne` 覆盖跳和不跳；")
    out.append("4. `jal x1` 的链接值是 `0x6C`，不是跳转目标 `0x70`；")
    out.append("5. `addi x0,x0,1` 的 `reg_write` 仍为 1，但写 x0 必须被忽略；")
    out.append(f"6. 最后一条必须是 `0000006f`，PC 停在 `{hx(final_pc)}`；")
    out.append("7. 如果 DUT 与上表不一致，先定位是程序/预期错还是 RTL 错，"
               "不要把 DUT 输出反填进本表。")
    out.append("")

    EXPECTED_PATH.write_text("\n".join(out) + "\n", encoding="utf-8")


def write_coverage(asm, trace):
    static_counts = {}
    dynamic_counts = {}
    for pc, text in asm.pc_to_asm.items():
        op = text.split(None, 1)[0].lower()
        static_counts[op] = static_counts.get(op, 0) + 1
    for t in trace:
        dynamic_counts[t["op"]] = dynamic_counts.get(t["op"], 0) + 1

    step_by_pc = {t["pc"]: t["step"] for t in trace}

    def pc_for(fragment):
        for pc, text in asm.pc_to_asm.items():
            if fragment in text:
                return pc
        raise KeyError(fragment)

    out = []
    out.append("# 全程序覆盖矩阵")
    out.append("")
    out.append("程序：`program/test_program.asm` / `program/test_program.hex`")
    out.append("")
    out.append("## 1. 指令覆盖计数")
    out.append("")
    out.append("| 指令 | 静态条数 | 动态执行条数 | 覆盖结论 |")
    out.append("|---|---|---|---|")
    for op in ("add", "sub", "and", "or", "addi", "lw", "sw", "beq", "bne", "jal"):
        s = static_counts.get(op, 0)
        d = dynamic_counts.get(op, 0)
        out.append(f"| {op} | {s} | {d} | {'已覆盖' if d else '未执行'} |")
    out.append("")
    out.append(f"动态执行总数：{len(trace)} 条（静态 {len(asm.words)} 条，"
               "其中 3 条哨兵被跳转跳过）。")
    out.append("")

    out.append("## 2. 用例矩阵")
    out.append("")
    out.append("| 覆盖点 | 用例 | 地址 | 动态步骤 | 预期结果 |")
    out.append("|---|---|---|---|---|")

    def add_row(point, fragment, expected, dynamic=True):
        pc = pc_for(fragment)
        step = step_by_pc.get(pc, "—") if dynamic else "—"
        out.append(f"| {point} | `{asm.pc_to_asm[pc]}` | `{hx(pc)}` | {step} | {expected} |")

    add_row("add 正数结果", "add x10", "x10=12")
    add_row("add 负数操作数", "add x14", "x14=4")
    add_row("add 负数结果", "add x27", "x27=-2")
    add_row("sub 负数结果", "sub x11", "x11=-2")
    add_row("sub 负数操作数", "sub x15", "x15=-6")
    add_row("sub 正数结果", "sub x28", "x28=2")
    add_row("and 正数结果", "and x12", "x12=5")
    add_row("and 负数操作数", "and x16", "x16=5")
    add_row("and 负数结果", "and x29", "x29=-2")
    add_row("or 正数结果", "or  x13", "x13=7")
    add_row("or 负数结果", "or  x17", "x17=-1")
    add_row("addi 正数", "addi x5", "x5=5")
    add_row("addi 负数", "addi x7", "x7=-1")
    add_row("addi 正数（地址）", "addi x8", "x8=0x100")
    add_row("addi 正数（数据）", "addi x9", "x9=0x2A")
    add_row("addi 负数（数据）", "addi x18", "x18=-2")
    add_row("sw 写 0x100", "sw  x9", "DMEM[0x100]=42")
    add_row("lw 读 0x100", "lw  x19", "x19=42")
    add_row("sw 写 0x104", "sw  x18", "DMEM[0x104]=-2")
    add_row("lw 读 0x104", "lw  x20", "x20=-2")
    add_row("beq 跳", "beq x5, x5", "跳到 0x50，x21 保持 0")
    add_row("beq 不跳", "beq x5, x6", "顺序到 0x54，x22=99")
    add_row("bne 跳", "bne x5, x6", "跳到 0x60，x23 保持 0")
    add_row("bne 不跳", "bne x5, x5", "顺序到 0x64，x24=99")
    add_row("jal 正偏移/链接", "jal x1", "x1=0x6C，跳到 0x70，x26 保持 0")
    add_row("x0 写忽略", "addi x0", "x0 保持 0")
    add_row("x0 读回", "addi x25", "x25=0")
    add_row("停机", "jal x0, 0", f"PC 保持 {hx(trace[-1]['pc'])}")
    out.append("")
    out.append("## 3. 未在本全程序里硬塞的覆盖项")
    out.append("")
    out.append("- `jal` 负偏移：属于规范 8.4 的定向测试项，建议由 #4/#6/#7 的 "
               "`tb_next_pc.v` / `tb_cpu_mem_branch.v` 覆盖；全程序里只保留正偏移 + 链接 + 自跳停机，"
               "避免写成死循环。")
    out.append("- `illegal` 指令：全程序必须全程 `illegal=0`；非法 opcode/funct3/funct7 "
               "由 `tb_control.v` 覆盖，不要塞进全程序。")
    out.append("- 未对齐/越界访存：由 `tb_dmem.v` 和验证组的对抗性用例覆盖；"
               "本全程序只使用 `0x100/0x104` 两个对齐地址。")
    out.append("")

    COVERAGE_PATH.write_text("\n".join(out) + "\n", encoding="utf-8")


def main():
    text = ASM_PATH.read_text(encoding="utf-8")
    asm = Assembler(text)
    lines = write_hex(asm)
    rows = static_rows(asm)
    regs, dmem, final_pc, trace = run_model(asm.words, asm.pc_to_asm)
    write_expected(asm, rows, regs, dmem, final_pc, trace)
    write_coverage(asm, trace)

    print(f"assembled {len(asm.words)} instructions, {len(lines)} hex lines")
    print(f"code range 0x00000000..0x{max(0, (len(asm.words) - 1) * 4):08X}")
    print(f"final PC 0x{final_pc:08X}, dynamic instructions {len(trace)}")
    print(f"wrote {HEX_PATH.relative_to(ROOT)}")
    print(f"wrote {EXPECTED_PATH.relative_to(ROOT)}")
    print(f"wrote {COVERAGE_PATH.relative_to(ROOT)}")
    print("final non-zero registers:")
    for i, value in enumerate(regs):
        if value:
            print(f"  x{i} = 0x{value:08X} ({signed(value)})")
    print("final non-zero DMEM:")
    for i, value in enumerate(dmem):
        if value:
            print(f"  [{i}] 0x{i * 4:08X} = 0x{value:08X} ({signed(value)})")


if __name__ == "__main__":
    main()
