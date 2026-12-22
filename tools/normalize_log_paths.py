#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Rewrite machine-specific absolute paths in regression logs to repo-relative paths.

The repository lives under a path containing Chinese characters on the
developer machine.  xsim prints absolute source paths in its ``$finish``
messages; PowerShell's capture of xsim output can turn the Chinese directory
names into mojibake.  This helper:

* decodes UTF-8 (with or without BOM) and GBK logs;
* replaces the absolute path up to and including the repository directory
  with nothing, leaving paths like ``sim/tb_cpu.v``;
* rewrites ``# Current directory: ...`` to ``.``;
* writes the result as UTF-8 (with BOM), preserving the original line endings.

It is called at the end of ``sim/run_all.ps1`` and can also be run manually
from the repository root:

    python tools/normalize_log_paths.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LOG_DIR = ROOT / "report" / "仿真结果" / "regression"


def read_log(path: Path) -> str:
    data = path.read_bytes()
    for enc in ("utf-8-sig", "gbk"):
        try:
            return data.decode(enc)
        except UnicodeDecodeError:
            continue
    return data.decode("latin-1")


def normalize(text: str) -> str:
    # xsim's "# Current directory: <absolute>" header -> relative "."
    text = re.sub(
        r"(?im)^(# Current directory:[ \t]*)[^\r\n]*", r"\1.", text
    )

    # Drop the machine-specific prefix (drive letter ... /<repo>/).
    # The mojibake version still ends in the repo directory name.
    pattern = re.compile(
        r'(?i)[A-Za-z]:[\\/][^"\r\n]*?[\\/]'
        + re.escape(ROOT.name)
        + r'[\\/]'
    )
    text = pattern.sub("", text)

    # Leftover relative paths from Python/Windows tools use backslashes.
    text = text.replace("\\", "/")
    return text


def main() -> int:
    if not LOG_DIR.is_dir():
        print(f"no regression log directory: {LOG_DIR}")
        return 0

    changed = 0
    for path in sorted(LOG_DIR.glob("*.log")):
        raw = path.read_bytes()
        original = read_log(path)
        updated = normalize(original)
        if updated == original and raw.startswith(b"\xef\xbb\xbf"):
            continue
        path.write_bytes(updated.encode("utf-8-sig"))
        changed += 1
        print(f"normalized {path.name}")
    print(f"normalized {changed} log file(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
