#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Reproducibility check for #8's program package (owner: #7).

Runs tools/build_test_program.py in an isolated temporary copy and compares its
three outputs byte-for-byte with the frozen files in program/:

    test_program.hex
    expected_results.md
    coverage_matrix.md

Run from anywhere:

    python tools/check_reproducibility.py

Exit code 0 = all three files reproduce exactly, 1 = mismatch.
"""

from __future__ import annotations

import hashlib
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "tools" / "build_test_program.py"
ASM = ROOT / "program" / "test_program.asm"

FILES = [
    ("test_program.hex", "program/test_program.hex"),
    ("expected_results.md", "program/expected_results.md"),
    ("coverage_matrix.md", "program/coverage_matrix.md"),
]


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

    if not SCRIPT.exists():
        print(f"ERROR: missing {SCRIPT}")
        return 1
    if not ASM.exists():
        print(f"ERROR: missing {ASM}")
        return 1

    print("build script :", SCRIPT.relative_to(ROOT).as_posix())
    print("source asm   :", ASM.relative_to(ROOT).as_posix())
    print("script sha256:", sha256(SCRIPT))
    print()

    ok = True
    # Do not use tempfile here: its mkdtemp() directory inherits a restrictive
    # ACL that makes nested mkdir fail under the DSH Windows sandbox.
    scratch = ROOT / "tools" / "_repro_scratch"
    if scratch.exists():
        # Files copied from WeChat/read-only sources can carry the read-only
        # attribute; clear it before overwriting or deleting.
        for p in scratch.rglob("*"):
            try:
                p.chmod(0o666)
            except OSError:
                pass
    (scratch / "tools").mkdir(parents=True, exist_ok=True)
    (scratch / "program").mkdir(exist_ok=True)
    tmp_root = scratch
    try:
        # copyfile (not copy2): do not inherit the read-only attribute.
        shutil.copyfile(SCRIPT, tmp_root / "tools" / "build_test_program.py")
        shutil.copyfile(ASM, tmp_root / "program" / "test_program.asm")

        # No pipe capture here: the DSH sandbox may block stdio pipes.
        proc = subprocess.run(
            [sys.executable, str(tmp_root / "tools" / "build_test_program.py")],
            cwd=str(tmp_root),
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        print(f"generator exit code: {proc.returncode}")
        if proc.returncode != 0:
            print("ERROR: generator failed; run it by hand to see the traceback")
            return 1
        print()

        for name, rel in FILES:
            frozen = ROOT / rel
            fresh = tmp_root / "program" / name
            if not frozen.exists():
                print(f"[MISSING] {rel}")
                ok = False
                continue
            if not fresh.exists():
                print(f"[MISSING] generated {name}")
                ok = False
                continue
            same = frozen.read_bytes() == fresh.read_bytes()
            print(f"[{'OK  ' if same else 'DIFF'}] {rel}")
            print(f"         frozen : {sha256(frozen)}  {frozen.stat().st_size} B")
            print(f"         fresh  : {sha256(fresh)}  {fresh.stat().st_size} B")
            if not same:
                ok = False
                # Show the first differing line to make debugging easy.
                a = frozen.read_text(encoding="utf-8", errors="replace").splitlines()
                b = fresh.read_text(encoding="utf-8", errors="replace").splitlines()
                for i, (la, lb) in enumerate(zip(a, b), 1):
                    if la != lb:
                        print(f"         first diff at line {i}:")
                        print(f"           frozen: {la}")
                        print(f"           fresh : {lb}")
                        break
                if len(a) != len(b):
                    print(f"         line count: frozen {len(a)}, fresh {len(b)}")
    finally:
        for p in sorted(scratch.rglob("*"), reverse=True):
            try:
                p.chmod(0o666)
            except OSError:
                pass
        shutil.rmtree(scratch, ignore_errors=True)

    print()
    print("RESULT:", "PASS" if ok else "FAIL")
    print("note: the frozen SHA-256 assumes Windows CRLF newlines (Path.write_text).")
    print("      Regenerate on Windows; on WSL/Linux the .hex bytes (and SHA) will differ.")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
