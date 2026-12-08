"""Very small structural sanity check for the Verilog sources (no simulator).

It strips comments and string literals, then checks that module/task/function/
begin/end and parentheses/braces/brackets are balanced.  This cannot replace a
real compiler, but it catches the usual copy/paste mistakes.
"""

import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parents[1]
files = sorted((root / "sim").glob("*.v")) + sorted((root / "sim").glob("exp_*.vh"))

PAIRS = {"(": ")", "[": "]", "{": "}"}
CLOSE = {v: k for k, v in PAIRS.items()}


def strip(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", " ", text, flags=re.S)
    text = re.sub(r"//[^\n]*", " ", text)
    text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
    return text


failed = False
for path in files:
    src = strip(path.read_text(encoding="utf-8"))
    stack = []
    for lineno, line in enumerate(src.splitlines(), 1):
        # tokenise words and brackets
        for tok in re.findall(r"\b(?:module|endmodule|task|endtask|function|endfunction|"
                              r"begin|end|case|endcase|fork|join)\b|[()\[\]{}]", line):
            if tok in ("module", "task", "function", "begin", "case", "fork"):
                stack.append((tok, lineno))
            elif tok in ("endmodule", "endtask", "endfunction", "end", "endcase", "join"):
                want = {"endmodule": "module", "endtask": "task",
                        "endfunction": "function", "end": "begin",
                        "endcase": "case", "join": "fork"}[tok]
                if not stack:
                    print(f"{path.name}:{lineno}: unexpected {tok}")
                    failed = True
                    break
                top, tline = stack.pop()
                if top != want:
                    print(f"{path.name}:{lineno}: {tok} closes {top} opened at {tline}")
                    failed = True
                    break
            elif tok in PAIRS:
                stack.append((tok, lineno))
            elif tok in CLOSE:
                if not stack or stack[-1][0] != CLOSE[tok]:
                    print(f"{path.name}:{lineno}: unbalanced {tok}")
                    failed = True
                    break
                stack.pop()
        if any(t in ("module", "task") for t, _ in stack):
            pass
    if stack:
        print(f"{path.name}: unclosed: {stack[-5:]}")
        failed = True
    else:
        print(f"{path.name}: balanced")

sys.exit(1 if failed else 0)
