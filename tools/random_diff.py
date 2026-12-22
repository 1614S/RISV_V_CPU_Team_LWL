#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Random differential test for the single-cycle RISC-V CPU.

What it does
------------
1. Generates random programs using ONLY the ten required instructions.
2. Runs each program on the RTL through Vivado xsim using sim/tb_cpu_state.v.
3. Runs the same program through the independent Python ISA model
   (tools/ref_model.py, function run()).
4. Compares final PC, all 32 registers, and all 256 DMEM words.

The generated program uses x5 as a fixed data base (0x100), so x5 is never
written by random instructions.  Random branches/jumps are forward-only, and
an optional fixed loop exercises a backward branch.  Therefore every program
is guaranteed to terminate at a jal x0,0 halt.

Usage
-----
    # from the repository root
    python tools/random_diff.py --count 20 --seed 1
    python tools/random_diff.py --count 50 --seed 42 --vivado-bin "D:\\Vivado\\...\\Vivado\\bin"

    # if xvlog.bat is already on PATH / VIVADO_BIN is set, --vivado-bin can be omitted
    python tools/random_diff.py --count 20
    python tools/random_diff.py --count 20 --no-loop
    python tools/random_diff.py --count 20 --keep-work

Exit code 0 = all generated programs passed; 1 = a mismatch or tool error.
"""
from __future__ import annotations

import argparse
import os
import random
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools"
sys.path.insert(0, str(TOOLS))

import ref_model  # noqa: E402  (independent ISA model; does not use the DUT)


# ---------------------------------------------------------------------------
# RV32I encoders (only the ten course instructions)
# ---------------------------------------------------------------------------
def r_type(rd: int, rs1: int, rs2: int, funct3: int, funct7: int) -> int:
    return (
        ((funct7 & 0x7F) << 25)
        | ((rs2 & 0x1F) << 20)
        | ((rs1 & 0x1F) << 15)
        | ((funct3 & 0x7) << 12)
        | ((rd & 0x1F) << 7)
        | 0x33
    )


def i_type(imm: int, rs1: int, funct3: int, rd: int, opcode: int) -> int:
    return (
        ((imm & 0xFFF) << 20)
        | ((rs1 & 0x1F) << 15)
        | ((funct3 & 0x7) << 12)
        | ((rd & 0x1F) << 7)
        | (opcode & 0x7F)
    )


def s_type(imm: int, rs2: int, rs1: int, funct3: int, opcode: int) -> int:
    imm &= 0xFFF
    return (
        (((imm >> 5) & 0x7F) << 25)
        | ((rs2 & 0x1F) << 20)
        | ((rs1 & 0x1F) << 15)
        | ((funct3 & 0x7) << 12)
        | ((imm & 0x1F) << 7)
        | (opcode & 0x7F)
    )


def b_type(imm: int, rs2: int, rs1: int, funct3: int, opcode: int) -> int:
    imm &= 0x1FFF
    return (
        (((imm >> 12) & 1) << 31)
        | (((imm >> 5) & 0x3F) << 25)
        | ((rs2 & 0x1F) << 20)
        | ((rs1 & 0x1F) << 15)
        | ((funct3 & 0x7) << 12)
        | (((imm >> 1) & 0xF) << 8)
        | (((imm >> 11) & 1) << 7)
        | (opcode & 0x7F)
    )


def j_type(imm: int, rd: int, opcode: int) -> int:
    imm &= 0x1FFFFF
    return (
        (((imm >> 20) & 1) << 31)
        | (((imm >> 1) & 0x3FF) << 21)
        | (((imm >> 11) & 1) << 20)
        | (((imm >> 12) & 0xFF) << 12)
        | ((rd & 0x1F) << 7)
        | (opcode & 0x7F)
    )


def add(rd: int, rs1: int, rs2: int) -> int:
    return r_type(rd, rs1, rs2, 0b000, 0x00)


def sub(rd: int, rs1: int, rs2: int) -> int:
    return r_type(rd, rs1, rs2, 0b000, 0x20)


def and_(rd: int, rs1: int, rs2: int) -> int:
    return r_type(rd, rs1, rs2, 0b111, 0x00)


def or_(rd: int, rs1: int, rs2: int) -> int:
    return r_type(rd, rs1, rs2, 0b110, 0x00)


def addi(rd: int, rs1: int, imm: int) -> int:
    return i_type(imm, rs1, 0b000, rd, 0x13)


def lw(rd: int, rs1: int, imm: int) -> int:
    return i_type(imm, rs1, 0b010, rd, 0x03)


def sw(rs2: int, rs1: int, imm: int) -> int:
    return s_type(imm, rs2, rs1, 0b010, 0x23)


def beq(rs1: int, rs2: int, imm: int) -> int:
    return b_type(imm, rs2, rs1, 0b000, 0x63)


def bne(rs1: int, rs2: int, imm: int) -> int:
    return b_type(imm, rs2, rs1, 0b001, 0x63)


def jal(rd: int, imm: int) -> int:
    return j_type(imm, rd, 0x6F)


HALT = jal(0, 0)              # 0000006f
BASE_REG = 5                  # x5 = 0x100, never written by random code
RD_CANDIDATES = [r for r in range(32) if r != BASE_REG]
LOOP_PROLOGUE_WORDS = 5       # a0=x0, x5=0x100, x6=0, x7=4, x6+=1, bne loop


def make_random_program(seed: int, use_loop: bool = True) -> list[int]:
    """Return a legal program that uses only the ten required instructions.

    The program always begins with `addi x5, x0, 0x100`.  If use_loop is set,
    it then executes a fixed four-iteration loop (addi/bne backward branch) to
    exercise the backward-branch path.  The remaining instructions are random
    arithmetic / load-store / forward branch / jal instructions; the final
    instruction is always `jal x0, 0`.
    """
    rng = random.Random(seed)
    length = rng.randint(22, 48)   # total words, including prologue and halt

    words: list[int] = []

    # x5 = 0x100, used as the data-memory base for all lw/sw instructions.
    words.append(addi(BASE_REG, 0, 0x100))

    if use_loop:
        # x6 = 0; x7 = 4; loop: x6 += 1; bne x6,x7,loop
        words.append(addi(6, 0, 0))
        words.append(addi(7, 0, 4))
        words.append(addi(6, 6, 1))
        words.append(bne(6, 7, -4))
        start = len(words)
    else:
        start = len(words)

    # Fill all positions before the halt.  Branch/jal targets are always
    # forward, so random programs cannot form an infinite loop.
    for i in range(start, length - 1):
        kind = rng.choices(
            ["r", "addi", "lw", "sw", "beq", "bne", "jal"],
            weights=[30, 20, 10, 10, 10, 10, 10],
            k=1,
        )[0]

        rd = rng.choice(RD_CANDIDATES)

        if kind == "r":
            op = rng.choice([add, sub, and_, or_])
            words.append(op(rd, rng.randrange(32), rng.randrange(32)))
        elif kind == "addi":
            words.append(addi(rd, rng.randrange(32), rng.randint(-2048, 2047)))
        elif kind == "lw":
            off = rng.randrange(0, 0x300, 4)       # 0x100..0x3FC
            words.append(lw(rd, BASE_REG, off))
        elif kind == "sw":
            off = rng.randrange(0, 0x300, 4)
            words.append(sw(rng.randrange(32), BASE_REG, off))
        elif kind == "beq":
            target = rng.randint(i + 1, length - 1)
            words.append(beq(rng.randrange(32), rng.randrange(32), (target - i) * 4))
        elif kind == "bne":
            target = rng.randint(i + 1, length - 1)
            words.append(bne(rng.randrange(32), rng.randrange(32), (target - i) * 4))
        else:  # jal
            target = rng.randint(i + 1, length - 1)
            words.append(jal(rd, (target - i) * 4))

    words.append(HALT)

    # Defensive validation: every word must decode to one of the ten legal
    # instructions under the frozen decoder.
    for idx, word in enumerate(words):
        d = ref_model.decode(word)
        if d["ctrl"]["illegal"]:
            raise RuntimeError(
                f"generator produced illegal word 0x{word:08X} at 0x{idx * 4:08X}"
            )
        if idx == len(words) - 1 and d["name"] != "jal":
            raise RuntimeError("program does not end in jal")

    return words


# ---------------------------------------------------------------------------
# Build and run with Vivado xsim
# ---------------------------------------------------------------------------
def find_vivado_bin(explicit: str | None) -> Path:
    candidates: list[Path] = []
    if explicit:
        candidates.append(Path(explicit))
    if os.environ.get("VIVADO_BIN"):
        candidates.append(Path(os.environ["VIVADO_BIN"]))
    if os.environ.get("XILINX_VIVADO"):
        candidates.append(Path(os.environ["XILINX_VIVADO"]) / "bin")
    for name in ("xvlog.bat", "xvlog"):
        found = shutil.which(name)
        if found:
            candidates.append(Path(found).parent)
    for c in candidates:
        if (c / "xvlog.bat").exists() or (c / "xvlog").exists():
            return c
    raise SystemExit(
        "无法定位 xvlog/xsim。\n"
        "请用 --vivado-bin 指定 Vivado 的 bin 目录，例如：\n"
        "  --vivado-bin \"D:\\\\Vivado\\\\Vivado_Installer\\\\2026.1\\\\Vivado\\\\bin\"\n"
        "或先设置环境变量 VIVADO_BIN / XILINX_VIVADO。"
    )


def run_cmd(cmd: list[str], cwd: Path, label: str) -> str:
    """Run one tool; return combined stdout/stderr, raise on non-zero status."""
    proc = subprocess.run(
        cmd,
        cwd=str(cwd),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="ignore",
    )
    if proc.returncode != 0:
        print(f"\n--- {label} failed (exit {proc.returncode}) ---")
        print(proc.stdout)
        raise SystemExit(1)
    return proc.stdout


def compile_snapshot(vivado_bin: Path, work: Path) -> None:
    """Compile all RTL + tb_cpu_state once inside the work directory."""
    xvlog = vivado_bin / ("xvlog.bat" if os.name == "nt" else "xvlog")
    xelab = vivado_bin / ("xelab.bat" if os.name == "nt" else "xelab")
    if not xvlog.exists() or not xelab.exists():
        raise SystemExit(f"找不到 xvlog/xelab: {vivado_bin}")

    rtl = sorted((ROOT / "rtl").glob("*.v"))
    expected_rtl = 12 if (ROOT / "rtl" / "mmio.v").exists() else 11
    if len(rtl) != expected_rtl:
        print(f"警告：rtl/ 下有 {len(rtl)} 个 .v，预期 {expected_rtl} 个")

    if os.name == "nt":
        cmd = ["cmd", "/c", str(xvlog), *map(str, rtl), str(ROOT / "sim" / "tb_cpu_state.v")]
        run_cmd(cmd, work, "xvlog")
        cmd = ["cmd", "/c", str(xelab), "tb_cpu_state", "-s", "random_diff_sim",
               "--timescale", "1ns/1ps"]
        run_cmd(cmd, work, "xelab")
    else:
        run_cmd([str(xvlog), *map(str, rtl), str(ROOT / "sim" / "tb_cpu_state.v")],
                work, "xvlog")
        run_cmd([str(xelab), "tb_cpu_state", "-s", "random_diff_sim",
                 "--timescale", "1ns/1ps"], work, "xelab")


def run_xsim(vivado_bin: Path, work: Path) -> str:
    xsim = vivado_bin / ("xsim.bat" if os.name == "nt" else "xsim")
    if not xsim.exists():
        raise SystemExit(f"找不到 xsim: {vivado_bin}")
    if os.name == "nt":
        return run_cmd(["cmd", "/c", str(xsim), "random_diff_sim", "-runall"],
                       work, "xsim")
    return run_cmd([str(xsim), "random_diff_sim", "-runall"], work, "xsim")


# ---------------------------------------------------------------------------
# Parse TB state and compare with the independent model
# ---------------------------------------------------------------------------
def parse_state(output: str) -> dict:
    pc = None
    cycles = None
    regs: list[int | None] = [None] * 32
    dmem = [0] * 256
    end = False

    for line in output.splitlines():
        line = line.strip()
        m = re.match(r"^STATE PC ([0-9A-Fa-f]{8})$", line)
        if m:
            pc = int(m.group(1), 16)
            continue
        m = re.match(r"^STATE CYCLES (\d+)$", line)
        if m:
            cycles = int(m.group(1))
            continue
        m = re.match(r"^STATE REG ([0-9A-Fa-f]{2}) ([0-9A-Fa-f]{8})$", line)
        if m:
            regs[int(m.group(1), 16)] = int(m.group(2), 16)
            continue
        m = re.match(r"^STATE DMEM ([0-9A-Fa-f]{8}) ([0-9A-Fa-f]{8})$", line)
        if m:
            addr = int(m.group(1), 16)
            if not (addr & 3) and addr < 0x400:
                dmem[addr >> 2] = int(m.group(2), 16)
            continue
        if line == "STATE END":
            end = True

    if pc is None or cycles is None or not end or any(r is None for r in regs):
        raise RuntimeError("TB STATE dump is incomplete")
    return {"pc": pc, "cycles": cycles, "regs": regs, "dmem": dmem}


def compare(rtl: dict, ref: dict) -> list[str]:
    diffs: list[str] = []
    if rtl["pc"] != ref["pc"]:
        diffs.append(f"PC: RTL 0x{rtl['pc']:08X}, model 0x{ref['pc']:08X}")
    if rtl["cycles"] != len(ref["steps"]):
        diffs.append(f"CYCLES: RTL {rtl['cycles']}, model {len(ref['steps'])}")
    for i in range(32):
        if rtl["regs"][i] != ref["regs"][i]:
            diffs.append(f"x{i}: RTL 0x{rtl['regs'][i]:08X}, model 0x{ref['regs'][i]:08X}")
    for i in range(256):
        if rtl["dmem"][i] != ref["dmem"][i]:
            diffs.append(f"DMEM[0x{i*4:08X}]: RTL 0x{rtl['dmem'][i]:08X}, model 0x{ref['dmem'][i]:08X}")
    return diffs


def main() -> int:
    ap = argparse.ArgumentParser(description="Random differential test for the RISC-V CPU")
    ap.add_argument("--count", type=int, default=20, help="number of random programs")
    ap.add_argument("--seed", type=int, default=1, help="base random seed")
    ap.add_argument("--vivado-bin", default=None, help="Vivado bin directory containing xvlog.bat/xsim.bat")
    ap.add_argument("--no-loop", action="store_true", help="disable the fixed backward-branch loop")
    ap.add_argument("--keep-work", action="store_true", help="keep the temporary simulation work directory")
    ap.add_argument("--verbose", action="store_true", help="print one line per program")
    args = ap.parse_args()

    vivado_bin = find_vivado_bin(args.vivado_bin)
    if not (ROOT / "sim" / "tb_cpu_state.v").exists():
        raise SystemExit("缺少 sim/tb_cpu_state.v；请先把 TB 放入 sim/")

    # Work directory holds xsim.dir and random_program.hex.  The TB uses the
    # relative path random_program.hex, so xsim must run inside work/.
    # Use a fixed directory instead of tempfile.mkdtemp(): on some Windows
    # sandboxes the latter can create a directory that xsim cannot write to.
    work = ROOT / "sim" / "random_work"
    if work.exists():
        shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True, exist_ok=True)
    prog_path = work / "random_program.hex"

    print(f"Vivado bin : {vivado_bin}")
    print(f"Programs   : {args.count}  (seed {args.seed}, loop={'off' if args.no_loop else 'on'})")
    print(f"Work dir   : {work}")

    compile_snapshot(vivado_bin, work)

    passed = 0
    failed = 0
    try:
        for i in range(args.count):
            seed = args.seed + i
            words = make_random_program(seed, use_loop=not args.no_loop)
            prog_path.write_text(
                "\n".join(f"{w:08x}" for w in words) + "\n", encoding="ascii"
            )

            output = run_xsim(vivado_bin, work)
            try:
                rtl_state = parse_state(output)
                ref = ref_model.run(words)
                diffs = compare(rtl_state, ref)
            except Exception as exc:
                print(f"[{i+1:03d}/{args.count}] seed={seed} ERROR: {exc}")
                print(output[-4000:])
                failed += 1
                break

            if diffs:
                print(f"[{i+1:03d}/{args.count}] seed={seed} FAIL ({len(diffs)} diff(s))")
                for line in diffs[:8]:
                    print("   ", line)
                fail_path = ROOT / "sim" / f"random_fail_seed{seed}.hex"
                shutil.copyfile(prog_path, fail_path)
                print("    程序已保存:", fail_path)
                failed += 1
                break

            passed += 1
            if args.verbose:
                print(f"[{i+1:03d}/{args.count}] seed={seed} PASS "
                      f"(cycles={rtl_state['cycles']}, words={len(words)})")
    finally:
        if args.keep_work:
            print("保留工作目录:", work)
        else:
            shutil.rmtree(work, ignore_errors=True)

    print(f"\nRESULT: {passed}/{args.count} PASS"
          + (f", {failed} FAIL" if failed else ""))
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
