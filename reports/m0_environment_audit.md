# M0 – Environment Audit and Tool Validation

Status: **COMPLETE** (with the documented limitations in section 5).
Evidence: `reports/m0_smoke.log`, `logs/m0_orfs_gcd.log`, `results/orfs/m0_gcd_sky130hd/`.
Reproduce: `source scripts/env.sh && bash scripts/m0_smoke.sh`

## 1. Host
WSL2 Ubuntu 24.04, 12 threads, 7 GB RAM, ~950 GB disk, no root (sudo needs password), GitHub reachable.
**7 GB RAM is the main physical-design constraint** (see risk R1).

## 2. Tools (all verified by executing them in `scripts/m0_smoke.sh`)

| Tool | Version | Location | Role | Verified by |
|---|---|---|---|---|
| Yosys | 0.72+post | /usr/local/bin/yosys | Synthesis (primary) | ORFS flow, slang test |
| Yosys-slang plugin | with oss-cad yosys 0.72+34 | ~/eda/oss-cad-suite-bin/share/yosys/plugins/slang.so | SystemVerilog frontend (`read_slang`) | loaded by both Yosys builds |
| OpenROAD | 26Q2-1164-g08f67ee5ec (src commit 2026-05-12) | /usr/bin/openroad | P&R | ORFS flow |
| OpenSTA | 3.2.0 | /usr/local/bin/sta | STA | present (OpenROAD embeds STA too) |
| Verilator | 5.020 | /usr/bin/verilator | lint, simulation | `--binary --timing` sim PASS |
| SymbiYosys + z3/yices/boolector/bitwuzla | OSS CAD 2026-12-21 | ~/eda/oss-cad-suite-bin | Formal | sby k-induction PASS |
| iverilog, eqy, gtkwave, cocotb-config | OSS CAD 2026-12-21 | same | aux sim/equivalence | present |
| riscv64-unknown-elf-gcc | 16.1.0 | ~/eda/riscv-toolchain | Test programs | rv64gc build PASS |
| Spike | 1.1.1-dev (built from source) | ~/eda/spike | **Reference ISA model** | ran rv64gc ELF, commit log PASS |
| qemu-riscv64 | bundled with toolchain | ~/eda/riscv-toolchain/bin | secondary reference | present, not yet exercised |

Not available: any UVM-capable simulator (VCS/Xcelium/Questa), KLayout, Magic/Netgen, Verible, sv2v.

## 3. Findings about the pre-existing install (corrected during M0)
1. `~/eda/ORFS` was an empty, interrupted clone (no working tree). `~/eda/oss-cad-suite` is the **Yosys source tree**, not the binary suite. Both were replaced/supplemented; the pre-existing, working Yosys/OpenROAD/OpenSTA/Verilator were left untouched.
2. **ORFS master is newer than the installed OpenROAD** (master calls `write_liberty_binary`, absent in the 26Q2-1164 build). ORFS is therefore **pinned to commit `59c62c3`** (2026-05-12, same day as the OpenROAD source commit). Rule: *never upgrade ORFS without upgrading OpenROAD*. (An unused ORFS master copy remains at `~/eda/ORFS_master_unused` and can be deleted.)
3. `oss-cad-suite-bin` is appended to PATH *after* system tools in `scripts/env.sh`, so it can never shadow the primary Yosys/Verilator.

## 4. ORFS platforms and technology options

| Platform | Contents | Use in this project |
|---|---|---|
| **sky130hd** | std cells (tt_025C_1v80 only), tlef/lef, tapcell, pdn, rcx rules | **Primary PPA platform** |
| sky130ram | OpenRAM macros: 1rw1r 128x256_8, 64x256_8, 44x64_8, 80x64_8 (lef/lib/gds/verilog) | Real SRAM macros for L1 data/tag arrays (very small: ≤ 4 KB class) |
| nangate45 | FreePDK45 cells, fakeram generator | **Secondary platform**: fast PPA sweeps (cheaper, faster) |
| gf180 | 5V/3.3V 7t/9t libs | Optional third platform for portability |
| asap7 | predictive 7nm | Not planned |
| sky130hs, ihp-sg13g2 | alternates | Not planned |

Single PVT corner only (sky130hd TT 25C 1.8V): **no multi-corner signoff is possible**; all timing is TT-typical and will be labelled so.
SRAM policy: sky130 OpenRAM macros exist but are tiny and slow. ROB/PRF/IQ/LSQ are **flop/latch-based (inferred)** and will be labelled as such. Caches are modelled behind a memory-wrapper interface; an inferred-RAM version is used for synthesis experiments and is **never** presented as a fabricated macro.

## 5. Limitations and risks
| ID | Item | Impact | Mitigation |
|---|---|---|---|
| R1 | 7 GB RAM | Full OoO core P&R in sky130hd may exceed memory/time | Hierarchical/block-level PnR (frontend, backend, LSU), reduced-size configs for PnR; large configs reported SYN-only |
| R2 | No KLayout | `make` stops at GDS (`6_final.gds`); all stages up to `6_report` succeed (proven on gcd) | Final-ODB metrics (timing, area, power, DRC-by-router) are used; ask before installing KLayout (pip wheel / OSS-CAD alternative) |
| R3 | No UVM simulator | Cannot execute UVM | UVM-style (agent/scoreboard/sequence) architecture in SV/C++/Python on Verilator + cocotb; documented as "UVM-ready, not UVM-executed" |
| R4 | Verilator 5.020 | limited SV (no full class/randomisation/SVA) | C++ drivers + Python generators; SVA properties proved with sby via yosys-slang |
| R5 | Single corner | no signoff claim | label results "TT, no OCV, pre-signoff" |

## 6. ORFS smoke result (gcd, sky130hd, 1.1 ns, system Yosys + OpenROAD)
Completed synth → floorplan → place → CTS → global/detail route → fill → report. Final report: WNS −1.68 ns, TNS −75 ns (clock deliberately aggressive for a smoke test), total power 8.95 mW. Fails only at GDS (R2). This proves the toolchain end-to-end; it is **not** a CPU result.

## 7. Acceptance criteria review
| Criterion | Result |
|---|---|
| Versions of all tools recorded | PASS |
| ORFS inspected, platforms/PDKs/SRAM identified | PASS |
| Simulation, formal, reference model, PnR each executed once | PASS |
| Missing dependencies identified | PASS (section 5) |
| Reproducible env script | PASS (`scripts/env.sh`) |

## 8. Decisions (see docs/adr)
ADR-0001 tool-chain and version pinning; ADR-0002 primary platform sky130hd + nangate45 for sweeps; ADR-0003 verification stack without UVM.
