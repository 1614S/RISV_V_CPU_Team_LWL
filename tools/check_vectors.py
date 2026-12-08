import re
import pathlib

root = pathlib.Path(__file__).resolve().parents[1]
tb = (root / "sim/tb_cpu.v").read_text(encoding="utf-8")
vec = (root / "sim/exp_full.vh").read_text(encoding="utf-8")

declared = set(re.findall(r"^reg\s+\[[^\]]+\]\s+(\w+)\s+\[", vec, re.M))
declared |= set(re.findall(r"^localparam\s+(?:\s*\[[^\]]+\]\s*)?(\w+)", vec, re.M))
used = set(re.findall(r"\b(EXP_[A-Z0-9_]+|N_STEPS|N_DMEM|EXP_HALT_PC)\b", tb))

print("declared:", sorted(declared))
print("used    :", sorted(used))
print("missing :", sorted(used - declared))
print("unused  :", sorted(declared - used))

n = int(re.search(r"localparam N_STEPS = (\d+);", vec).group(1))
for name in sorted(declared):
    if not name.startswith("EXP_") or name in (
        "EXP_REGS", "EXP_DMEM_ADDR", "EXP_DMEM_VAL", "EXP_HALT_PC"
    ):
        continue
    c = len(re.findall(rf"^\s+{name}\[", vec, re.M))
    if c != n:
        print("BAD COUNT", name, c, "expected", n)

# every include referenced by the TB must exist
for inc in re.findall(r'`include\s+"([^"]+)"', tb):
    p = root / inc
    print("include", inc, "exists" if p.exists() else "MISSING")
print("N_STEPS", n, "vector lines", len(vec.splitlines()))
