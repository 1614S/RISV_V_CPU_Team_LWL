#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Compare the STATE dump printed by sim/tb_cpu.v with an independent model.

Both logs use the format agreed in docs/TB_CONTRACT.md:

    CYCLES=30
    STATE PC 00000084
    STATE CYCLES 30
    STATE MMIO 0000002A
    STATE REG 00 00000000
    STATE REG 01 0000006C
    ...
    STATE DMEM 00000100 0000002A
    STATE DMEM 00000104 FFFFFFFE
    STATE END
    PASS

Usage:

    python tools/compare_final.py sim/logs/full.log model_final.log

The model only has to print the same STATE PC / STATE REG / STATE DMEM /
STATE CYCLES / STATE MMIO / STATE END lines.  Logs may be UTF-8 or UTF-16
(with or without BOM): PowerShell `xsim ... *> log` writes UTF-16LE, so the
reader auto-detects.
Exit code 0 = identical, 1 = mismatch.

This is the "second layer" checker: TB does the per-cycle checks and prints
the state; the Python ISA model independently recomputes it; this script diffs
the two dumps.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

PC_RE = re.compile(r"^STATE PC ([0-9a-fA-F]{8})\s*$", re.M)
CYCLES_RE = re.compile(r"^STATE CYCLES (\d+)\s*$", re.M)
MMIO_RE = re.compile(r"^STATE MMIO ([0-9a-fA-F]{8})\s*$", re.M)
REG_RE = re.compile(r"^STATE REG ([0-9a-fA-F]{2}) ([0-9a-fA-F]{8})\s*$", re.M)
DMEM_RE = re.compile(r"^STATE DMEM ([0-9a-fA-F]{8}) ([0-9a-fA-F]{8})\s*$", re.M)
END_RE = re.compile(r"^STATE END\s*$", re.M)

BOM_UTF8 = b"\xef\xbb\xbf"
BOM_UTF16_LE = b"\xff\xfe"
BOM_UTF16_BE = b"\xfe\xff"


def read_text_auto(path: str) -> str:
    """Read UTF-8 / UTF-16 logs.

    PowerShell `xsim ... *> log` writes UTF-16LE with a BOM; plain
    `>` in some shells writes UTF-8.  Accept both, with or without BOM.
    """
    raw = Path(path).read_bytes()

    if raw.startswith(BOM_UTF16_LE) or raw.startswith(BOM_UTF16_BE):
        return raw.decode("utf-16")
    if raw.startswith(BOM_UTF8):
        return raw.decode("utf-8-sig")

    # UTF-16 without a BOM: lots of NUL bytes.
    if raw.count(b"\x00") > max(8, len(raw) // 4):
        for enc in ("utf-16-le", "utf-16-be"):
            try:
                text = raw.decode(enc)
            except UnicodeDecodeError:
                continue
            if "STATE" in text:
                return text

    for enc in ("utf-8", "gbk"):
        try:
            return raw.decode(enc)
        except UnicodeDecodeError:
            pass
    return raw.decode("cp1252", errors="replace")


def parse(path: str) -> dict:
    text = read_text_auto(path)
    if not END_RE.search(text):
        raise SystemExit(
            f"{path}: missing 'STATE END' (log truncated, or unsupported "
            f"encoding; accepted: UTF-8/UTF-16, with or without BOM)"
        )

    pc_match = PC_RE.search(text)
    cycles_match = CYCLES_RE.search(text)

    regs = {}
    for idx, val in REG_RE.findall(text):
        regs[int(idx, 16)] = int(val, 16)

    dmem = {}
    for addr, val in DMEM_RE.findall(text):
        dmem[int(addr, 16)] = int(val, 16)

    mmio_match = MMIO_RE.search(text)

    return {
        "path": path,
        "pc": int(pc_match.group(1), 16) if pc_match else None,
        "cycles": int(cycles_match.group(1)) if cycles_match else None,
        "mmio": int(mmio_match.group(1), 16) if mmio_match else None,
        "regs": regs,
        "dmem": dmem,
        "pass": any(line.strip() == "PASS" for line in text.splitlines()),
    }


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: python tools/compare_final.py <tb.log> <model.log>")
        return 2

    tb = parse(sys.argv[1])
    model = parse(sys.argv[2])

    problems = []

    def bad(label, exp, act):
        problems.append((label, exp, act))

    if not tb["pass"]:
        bad("TB PASS line", "present", "missing")

    if tb["pc"] is None or model["pc"] is None:
        bad("STATE PC", "present in both", "missing")
    elif tb["pc"] != model["pc"]:
        bad("STATE PC", f"0x{model['pc']:08X}", f"0x{tb['pc']:08X}")

    if tb["mmio"] is None or model["mmio"] is None:
        bad("STATE MMIO", "present in both", "missing")
    elif tb["mmio"] != model["mmio"]:
        bad("STATE MMIO", f"0x{model['mmio']:08X}", f"0x{tb['mmio']:08X}")

    for i in range(32):
        if i not in tb["regs"]:
            bad(f"x{i}", "present in TB", "missing")
        elif i not in model["regs"]:
            bad(f"x{i}", "present in model", "missing")
        elif tb["regs"][i] != model["regs"][i]:
            bad(f"x{i}", f"0x{model['regs'][i]:08X}", f"0x{tb['regs'][i]:08X}")

    for addr in sorted(set(tb["dmem"]) | set(model["dmem"])):
        act = tb["dmem"].get(addr, 0)
        exp = model["dmem"].get(addr, 0)
        if act != exp:
            bad(f"DMEM[0x{addr:08X}]", f"0x{exp:08X}", f"0x{act:08X}")

    if tb["cycles"] is not None and model["cycles"] is not None:
        if tb["cycles"] != model["cycles"]:
            bad("STATE CYCLES", str(model["cycles"]), str(tb["cycles"]))

    for label, exp, act in problems[:20]:
        print(f"MISMATCH {label}: model={exp} tb={act}")
    if len(problems) > 20:
        print(f"... and {len(problems) - 20} more mismatches")

    print(f"TB    : {tb['path']}  regs={len(tb['regs'])} dmem={len(tb['dmem'])} mmio=0x{tb['mmio']:08X}" if tb['mmio'] is not None else
          f"TB    : {tb['path']}  regs={len(tb['regs'])} dmem={len(tb['dmem'])} mmio=missing")
    print(f"MODEL : {model['path']}  regs={len(model['regs'])} dmem={len(model['dmem'])} mmio=0x{model['mmio']:08X}" if model['mmio'] is not None else
          f"MODEL : {model['path']}  regs={len(model['regs'])} dmem={len(model['dmem'])} mmio=missing")

    if problems:
        print(f"RESULT: FAIL ({len(problems)} mismatches)")
        return 1
    print(f"RESULT: PASS (pc, 32 regs, {len(tb['dmem'])} dmem words, mmio)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
