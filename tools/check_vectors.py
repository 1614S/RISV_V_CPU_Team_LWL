#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Static consistency check for sim/tb_cpu.v and its exp_*.vh vectors.

Checks:
  - every EXP_* / N_STEPS / N_DMEM symbol used by the TB is declared;
  - every vector array has exactly N_STEPS assignments;
  - every `include "sim/exp_*.vh"` exists and its N_STEPS matches its arrays.

Exit code: 0 = PASS, 1 = at least one problem (CI must not ignore this).
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TB = ROOT / "sim" / "tb_cpu.v"
VEC = ROOT / "sim" / "exp_full.vh"

ARRAY_FIELDS = (
    "EXP_PC", "EXP_INSTR", "EXP_PCN", "EXP_ALU_OP", "EXP_ALU_A_SEL",
    "EXP_ALU_B_SEL", "EXP_IMM_SEL", "EXP_WB_SEL", "EXP_MEM_READ",
    "EXP_MEM_WRITE", "EXP_BRANCH", "EXP_BRANCH_NE", "EXP_JUMP",
    "EXP_REG_WRITE", "EXP_ILLEGAL", "EXP_RD", "EXP_WB", "EXP_MEM_ADDR",
    "EXP_MEM_WDATA",
)

problems = []


def fail(message: str) -> None:
    problems.append(message)
    print("FAIL:", message)


def read(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8")
    except FileNotFoundError:
        fail(f"missing {path.relative_to(ROOT)}")
        return ""


def declared_names(text: str) -> set[str]:
    names = set(re.findall(r"^reg\s+\[[^\]]+\]\s+(\w+)\s+\[", text, re.M))
    names |= set(re.findall(
        r"^localparam\s+(?:\s*\[[^\]]+\]\s*)?(\w+)", text, re.M))
    return names


def check_vector_file(path: Path) -> None:
    text = read(path)
    if not text:
        return
    m = re.search(r"localparam N_STEPS = (\d+);", text)
    if not m:
        fail(f"{path.name}: no 'localparam N_STEPS'")
        return
    n = int(m.group(1))
    for name in ARRAY_FIELDS:
        c = len(re.findall(rf"^\s+{name}\[", text, re.M))
        if c != n:
            fail(f"{path.name}: {name} has {c} assignments, expected {n}")
    print(f"  {path.name}: N_STEPS={n} OK" if not any(
        p.startswith(path.name + ":") for p in problems) else f"  {path.name}: BAD")


def main() -> int:
    tb = read(TB)
    vec = read(VEC)
    if not tb or not vec:
        print("RESULT: FAIL")
        return 1

    declared = declared_names(vec)
    used = set(re.findall(r"\b(EXP_[A-Z0-9_]+|N_STEPS|N_DMEM|EXP_HALT_PC)\b", tb))
    missing = sorted(used - declared)
    unused = sorted(declared - used)

    print("used    :", ", ".join(sorted(used)))
    print("unused  :", ", ".join(unused) if unused else "(none)")
    if missing:
        fail(f"symbols used by TB but not declared in exp_full.vh: {missing}")

    n = int(re.search(r"localparam N_STEPS = (\d+);", vec).group(1))
    print(f"N_STEPS={n}, vector lines={len(vec.splitlines())}")

    includes = re.findall(r'`include\s+"([^"]+)"', tb)
    for inc in includes:
        path = ROOT / inc
        if not path.exists():
            fail(f"include not found: {inc}")
            continue
        print("include:", inc, "exists")
        check_vector_file(path)

    print("RESULT:", "PASS" if not problems else f"FAIL ({len(problems)} problems)")
    return 0 if not problems else 1


if __name__ == "__main__":
    sys.exit(main())
