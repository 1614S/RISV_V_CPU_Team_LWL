#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""变异测试（mutation testing）harness —— RISC-V 单周期 CPU。

原理（答辩口径）：
    变异测试 = 故意往 RTL 里注入一个 bug（叫「变异体」），看现有测试能不能抓到。
    - 抓到了 = killed（说明测试对这类 bug 敏感）；
    - 没抓到 = survived（可能是「等价变异体」，也可能暴露测试盲区）。
    kill rate = killed / (total - equivalent)。

实现约束：
    - 只在 rtl/ 的**副本**上注入变异，绝不改仓库里的 RTL（验证组「不改 RTL」）。
    - 工具一律用相对路径调用（避开中文绝对路径在命令行上的编码坑）。
    - xelab 必须带 --timescale 1ns/1ps（否则 XSIM 43-4099，2020.2 同样如此）。
    - 日志落盘（不靠管道捕获），避免沙箱 EPERM。

用法：
    python tools/mutation/mutate.py            # 全部变异
    python tools/mutation/mutate.py --only A2  # 只跑指定变异（冒烟）

产出：
    tools/mutation/out/<ID>.*.log  每个变异体各阶段的日志
    tools/mutation/report.md       结果汇总表
"""

import argparse
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
VIVADO_BIN = Path(r"D:\programfiles\Vivado\Vivado\2020.2\bin")
SCRATCH = ROOT / "tools" / "mutation" / "_scratch"
OUT = ROOT / "tools" / "mutation" / "out"

# 测试配置：tb_cpu.v 通过 -d 宏选择程序（见 sim/tb_cpu.v 的 `ifdef 段）
CONFIGS = [
    ("full", None),           # 默认全程序 test_program_v1.0（34 静态 / 31 动态）
    ("addi", "PROG_ADDI"),    # 冒烟：两条 addi
    ("swlw", "PROG_SWLW"),    # 冒烟：sw -> lw
    ("branch", "PROG_BRANCH"),# 冒烟：分支 / jal
    ("adv", "PROG_ADV"),      # 对抗性：x0 写 / 同址读写 / 未对齐 / 越界 / illegal
]

MUTATIONS = [
    # ---- alu.v（负责人 A）----
    dict(id="A1", module="alu.v", find="ALU_SUB:result = a - b;",
         replace="ALU_SUB:result = a + b;", note="sub 实现成 add"),
    dict(id="A2", module="alu.v", find="ALU_AND:result = a & b;",
         replace="ALU_AND:result = a | b;", note="and 实现成 or"),
    dict(id="A3", module="alu.v", find="ALU_OR:result = a | b;",
         replace="ALU_OR:result = a & b;", note="or 实现成 and"),
    dict(id="A4", module="alu.v", find="assign zero = (result == 32'b0);",
         replace="assign zero = (result != 32'b0);", note="zero 标志取反"),

    # ---- control.v（负责人 #2）----
    dict(id="C1", module="control.v", find="10'b0100000_000: alu_op = ALU_SUB;",
         replace="10'b0100000_000: alu_op = ALU_ADD;", note="sub 译码成 ADD"),
    dict(id="C2", module="control.v", find="10'b0000000_111: alu_op = ALU_AND;",
         replace="10'b0000000_111: alu_op = ALU_OR;", note="and 译码成 OR"),
    dict(id="C3", module="control.v", find="10'b0000000_110: alu_op = ALU_OR;",
         replace="10'b0000000_110: alu_op = ALU_AND;", note="or 译码成 AND"),
    dict(id="C4", module="control.v", find="mem_read  = 1'b1;",
         replace="mem_read  = 1'b0;", note="lw 不使能读"),
    dict(id="C5", module="control.v", find="mem_write = 1'b1;",
         replace="mem_write = 1'b0;", note="sw 不使能写"),
    dict(id="C6", module="control.v", find="imm_sel   = IMM_S;",
         replace="imm_sel   = IMM_I;", note="sw 用 I 型立即数"),
    dict(id="C7", module="control.v", find="3'b000: begin branch = 1'b1; branch_ne = 1'b0; end",
         replace="3'b000: begin branch = 1'b1; branch_ne = 1'b1; end", note="beq 当 bne 用"),
    dict(id="C8", module="control.v", find="jump      = 1'b1;",
         replace="jump      = 1'b0;", note="jal 不跳转"),
    dict(id="C9", module="control.v", find="wb_sel    = WB_PC4;",
         replace="wb_sel    = WB_ALU;", note="jal 链接值写 ALU 结果"),

    # ---- next_pc.v（负责人 #4）----
    dict(id="N1", module="next_pc.v", find="assign pc_plus4 = pc + 32'd4;",
         replace="assign pc_plus4 = pc + 32'd8;", note="PC+4 变 PC+8"),
    dict(id="N2", module="next_pc.v", find="assign branch_taken = branch && (branch_ne ? ~zero : zero);",
         replace="assign branch_taken = branch && (branch_ne ? zero : ~zero);", note="分支极性取反"),
    dict(id="N3", module="next_pc.v", find="assign pc_next = (jump || branch_taken) ? (pc + imm) : pc_plus4;",
         replace="assign pc_next = (branch_taken) ? (pc + imm) : pc_plus4;", note="丢掉 jump"),
    dict(id="N4", module="next_pc.v", find="(jump || branch_taken) ? (pc + imm) : pc_plus4",
         replace="(jump || branch_taken) ? (pc + imm + 32'd4) : pc_plus4", note="分支/跳转目标多 +4"),

    # ---- immgen.v（负责人 C）----
    dict(id="I1", module="immgen.v", find="2'b01: imm = imm_s;",
         replace="2'b01: imm = imm_i;", note="S 型选成 I 型立即数"),
    dict(id="I2", module="immgen.v", find="2'b10: imm = imm_b;",
         replace="2'b10: imm = imm_i;", note="B 型选成 I 型立即数"),
    dict(id="I3", module="immgen.v", find="2'b11: imm = imm_j;",
         replace="2'b11: imm = imm_b;", note="J 型选成 B 型立即数"),

    # ---- opmux.v（负责人 E）----
    dict(id="O1", module="opmux.v", find="assign alu_b = alu_b_sel ? imm : rs2_data;",
         replace="assign alu_b = alu_b_sel ? rs2_data : imm;", note="B 操作数选择取反"),
    dict(id="O2", module="opmux.v", find="assign alu_a = alu_a_sel ? pc  : rs1_data;",
         replace="assign alu_a = alu_a_sel ? rs1_data : pc;", note="A 操作数选择取反（恒走的 rs1_data 分支被换成 pc）"),

    # ---- wbmux.v（负责人 E）----
    dict(id="W1", module="wbmux.v", find="2'b01:   wb_data = mem_rdata;",
         replace="2'b01:   wb_data = alu_result;", note="lw 写回地址而非数据"),
    dict(id="W2", module="wbmux.v", find="2'b10:   wb_data = pc_plus4;",
         replace="2'b10:   wb_data = alu_result;", note="jal 写回 ALU 结果"),

    # ---- 第二轮：等价变异体（改了但行为不变 → 应存活，用于演示「等价变异体」）----
    dict(id="E1", module="opmux.v", find="assign alu_a = alu_a_sel ? pc  : rs1_data;",
         replace="assign alu_a = alu_a_sel ? imm : rs1_data;", note="A 选择器 alu_a_sel=1 分支（永不触发 → 等价）"),
    dict(id="E2", module="alu.v", find="default:result = 32'b0;",
         replace="default:result = 32'hFFFFFFFF;", note="ALU default 分支（alu_op 恒合法 → 等价）"),
    dict(id="E3", module="wbmux.v", find="default: wb_data = 32'b0;",
         replace="default: wb_data = 32'hFFFFFFFF;", note="WB mux default 分支（wb_sel 恒合法 → 等价）"),

    # ---- 第二轮：测试盲区（整机全程序杀不掉，只有对抗性测试能杀）----
    dict(id="B1", module="dmem.v", find="assign rdata = (re && in_range && aligned)",
         replace="assign rdata = (re && in_range)", note="未对齐读不再返回 0（全程序无未对齐 → 存活；对抗测试有 → 杀）"),
    dict(id="B2", module="dmem.v", find="if (we && in_range && aligned)",
         replace="if (we && in_range)", note="未对齐写不再忽略（全程序无未对齐 → 存活；对抗测试有 → 杀）"),

    # ---- 第三轮：可选 MMIO 扩展（2026-12-22）----
    dict(id="M1", module="mmio.v", find="localparam [31:0] MMIO_ADDR = 32'h0000_0400;",
         replace="localparam [31:0] MMIO_ADDR = 32'h0000_0404;", note="MMIO 地址比较错成 0x404"),
    dict(id="M2", module="mmio.v", find="localparam [31:0] MMIO_ADDR = 32'h0000_0400;",
         replace="localparam [31:0] MMIO_ADDR = 32'h0000_03FC;", note="MMIO 地址比较错成 0x3FC"),
    dict(id="M3", module="mmio.v", find="out <= 32'b0;",
         replace="out <= 32'hFFFF_FFFF;", note="同步复位不清零"),
    dict(id="M4", module="mmio.v", find="else if (we && addr == MMIO_ADDR)",
         replace="else if (!we && addr == MMIO_ADDR)", note="MMIO 写使能条件取反"),
    dict(id="M5", module="mmio.v", find="out <= wdata;",
         replace="out <= addr;", note="MMIO 写入值取成地址"),
    dict(id="M6", module="mmio.v", find="else if (we && addr == MMIO_ADDR)",
         replace="else if (addr == MMIO_ADDR)", note="MMIO 写忽略 we 条件"),
]


def log_text(path):
    p = Path(path)
    return p.read_bytes().decode("utf-8", errors="replace") if p.exists() else ""


def run(exe, args, cwd, log):
    """跑一个 Vivado 批处理，输出落盘（二进制，避免编码/管道问题）。"""
    with open(log, "wb") as f:
        p = subprocess.run(["cmd", "/c", str(exe)] + args, cwd=str(cwd),
                           stdout=f, stderr=subprocess.STDOUT)
    return p.returncode


def find_vivado_bin(explicit: str = "") -> Path:
    """Find the Vivado bin directory without relying on one machine's path."""
    candidates: list[Path] = []
    if explicit:
        candidates.append(Path(explicit))
    if os.environ.get("VIVADO_BIN"):
        candidates.append(Path(os.environ["VIVADO_BIN"]))
    if os.environ.get("XILINX_VIVADO"):
        candidates.append(Path(os.environ["XILINX_VIVADO"]) / "bin")
    found = shutil.which("xvlog.bat") or shutil.which("xvlog")
    if found:
        candidates.append(Path(found).parent)
    candidates += [
        Path(r"D:\programfiles\Vivado\Vivado\2020.2\bin"),
        Path(r"E:\vivado\Vivado\2018.3\bin"),
    ]
    for c in candidates:
        if (c / "xvlog.bat").exists() or (c / "xvlog").exists():
            return c
    return candidates[0] if candidates else Path(".")


def run_one(rtl_rel, macro, log_base, tb_file="sim/tb_cpu.v", top="tb_cpu"):
    """在指定 RTL（相对路径列表）上跑一个 TB，返回 (verdict, logtext)。"""
    xvlog_args = rtl_rel + [tb_file]
    if macro:
        xvlog_args = ["-d", macro] + xvlog_args
    rc = run(VIVADO_BIN / "xvlog.bat", xvlog_args, ROOT, log_base + ".xvlog.log")
    if rc != 0:
        return "COMPILE-KILLED", log_text(log_base + ".xvlog.log")

    rc = run(VIVADO_BIN / "xelab.bat",
             ["--timescale", "1ns/1ps", "-debug", "typical", top, "-s", "tb_mut"],
             ROOT, log_base + ".xelab.log")
    if rc != 0:
        return "ELAB-KILLED", log_text(log_base + ".xelab.log")

    rc = run(VIVADO_BIN / "xsim.bat", ["tb_mut", "-runall"], ROOT, log_base + ".xsim.log")
    text = log_text(log_base + ".xsim.log")
    if rc != 0 or ("ERROR" in text) or ("FATAL" in text) or ("FAIL" in text):
        return "KILLED", text
    if "PASS" in text:
        return "SURVIVED", text
    return "UNKNOWN", text


def main():
    global VIVADO_BIN
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="", help="逗号分隔的变异 ID，如 A1,A2")
    ap.add_argument("--limit", type=int, default=0, help="最多跑前 N 个")
    ap.add_argument("--vivado-bin", default="", help="Vivado bin 目录；默认用 VIVADO_BIN 环境变量或自动探测")
    args = ap.parse_args()

    VIVADO_BIN = find_vivado_bin(args.vivado_bin)
    if not ((VIVADO_BIN / "xvlog.bat").exists() or (VIVADO_BIN / "xvlog").exists()):
        print(f"ERROR: 找不到 xvlog/xvlog.bat，Vivado bin = {VIVADO_BIN}")
        return 2

    only = {s.strip() for s in args.only.split(",") if s.strip()}
    muts = [m for m in MUTATIONS if (not only or m["id"] in only)]
    if args.limit:
        muts = muts[: args.limit]

    shutil.rmtree(SCRATCH, ignore_errors=True)
    (SCRATCH / "rtl").mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)

    results = []
    t0 = time.time()
    for i, m in enumerate(muts, 1):
        mid = m["id"]
        print(f"[{i}/{len(muts)}] {mid:4s} {m['module']:10s} : {m['note']}", flush=True)

        # 1) 复制 rtl 到副本
        for f in sorted((ROOT / "rtl").glob("*.v")):
            shutil.copyfile(f, SCRATCH / "rtl" / f.name)

        # 2) 注入变异（find 必须恰好出现 1 次）
        target = SCRATCH / "rtl" / m["module"]
        src = target.read_text(encoding="utf-8")
        n = src.count(m["find"])
        if n != 1:
            print(f"    !! find 出现 {n} 次（应为 1），跳过", flush=True)
            results.append(dict(m, result="BAD-SPEC", killer="", n=n))
            continue
        target.write_text(src.replace(m["find"], m["replace"]), encoding="utf-8")

        rtl_rel = [f"tools/mutation/_scratch/rtl/{f.name}"
                   for f in sorted((SCRATCH / "rtl").glob("*.v"))]

        # 3) 找杀手：普通模块先跑全程序，再试冒烟/对抗；MMIO 模块跑专用 MMIO TB
        base = str(OUT / mid)
        if m["module"] == "mmio.v":
            candidates = [
                ("tb_mmio", None, "sim/tb_mmio.v", "tb_mmio"),
                ("tb_cpu_mmio", None, "sim/tb_cpu_mmio.v", "tb_cpu_mmio"),
            ]
        else:
            candidates = [("full", None, "sim/tb_cpu.v", "tb_cpu")]
            candidates += [(name, macro, "sim/tb_cpu.v", "tb_cpu")
                           for name, macro in CONFIGS[1:]]
        killer = "-"
        for ci, (name, macro, tb_file, top) in enumerate(candidates):
            log_base = base if ci == 0 else f"{base}.{name}"
            verdict, text = run_one(rtl_rel, macro, log_base, tb_file, top)
            if verdict != "SURVIVED":
                killer = name
                break
        else:
            killer = "-"
        results.append(dict(m, result=verdict, killer=killer))
        print(f"    -> {verdict}  (killer={killer})", flush=True)

    # 4) 汇总 + 写报告
    killed = [r for r in results if r["result"] in ("KILLED", "COMPILE-KILLED", "ELAB-KILLED")]
    survived = [r for r in results if r["result"] == "SURVIVED"]
    bad = [r for r in results if r["result"] == "BAD-SPEC"]

    print("\n==== 汇总 ====", flush=True)
    for r in results:
        print(f"  {r['id']:4s} {r['module']:10s} {r['result']:14s} killer={r['killer'] or '-'}  {r['note']}", flush=True)
    print(f"killed={len(killed)} survived={len(survived)} bad={len(bad)} total={len(results)}", flush=True)
    print(f"elapsed={int(time.time() - t0)}s", flush=True)

    with open(ROOT / "tools" / "mutation" / "report.md", "w", encoding="utf-8") as f:
        f.write("# 变异测试结果（自动生成）\n\n")
        f.write("| ID | 模块 | 变异 | 结果 | 杀手测试 |\n|---|---|---|---|---|\n")
        for r in results:
            f.write(f"| {r['id']} | {r['module']} | {r['note']} | {r['result']} | {r['killer'] or '-'} |\n")
        f.write(f"\n- killed = {len(killed)} / survived = {len(survived)} / bad-spec = {len(bad)} / total = {len(results)}\n")
        f.write(f"- 原始 kill rate = {len(killed)}/{len(results)}\n")
        f.write("- 注：等价变异体需人工标注后再算修正后的 kill rate。\n")
    print(f"report -> {ROOT / 'tools' / 'mutation' / 'report.md'}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
