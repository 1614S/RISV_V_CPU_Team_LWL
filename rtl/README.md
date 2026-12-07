# RTL interface skeleton

This directory contains the compile-only RTL skeleton for **interface v1.0**.
Every module has the exact port list from
[`docs/RISC_V_CPU_架构与接口定义_v1.0.md`](../docs/RISC_V_CPU_架构与接口定义_v1.0.md).

## What is intentionally missing

Each file contains a `TODO(owner)` block. Outputs are tied to safe constants so
that the whole project elaborates before the functional modules are written.
The constants are **not** the design implementation; owners replace them with
the behavior described in the interface document.

## Ownership reminder

| File | Sole writer |
|---|---|
| `alu.v` | A |
| `regfile.v` | B |
| `immgen.v` | C |
| `dmem.v` | D |
| `opmux.v`, `wbmux.v` | E |
| `pc.v`, `imem.v` | 1 |
| `control.v` | 2 (3 supplies the memory/control-flow patch) |
| `next_pc.v` | 4 |
| `cpu.v` | 5 (6 supplies the memory/branch/jal wiring patch) |

`cpu.v` is structural only. Keep the instance names `u_pc`, `u_next_pc`,
`u_imem`, `u_control`, `u_regfile`, `u_immgen`, `u_opmux`, `u_alu`, `u_dmem`,
`u_wbmux`; `tb_cpu` uses them for hierarchical observation.

## Compile check

The skeleton was parsed and elaborated with **pyslang 12.2** with zero
diagnostics (11 files, top = `cpu`). In Vivado, add all `rtl/*.v` files to the
project, set `cpu` as the top, and run `xvlog` (or **Flow > Run Synthesis**
after the functional modules are filled in).
