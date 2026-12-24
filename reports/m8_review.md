# M8 review: synthesis + timing (SYN tier)

Platform: ORFS `sky130hd`, `sky130_fd_sc_hd__tt_025C_1v80` (TT only; no signoff claim). Yosys + yosys-slang front end, ABC.
Everything here is **SYN tier**: mapped netlist only, ideal clock, no placement, no wire RC, no buffering/sizing repair.
PRE-LAYOUT and POST-LAYOUT numbers are M9.

## Reproduce
```
bash scripts/m8_synth.sh <tag> <clk_ns> "CHECKS=0 TRACE=0 [ROB_N=32 ...]" [ABC_AREA=1] [SYNTH_HIERARCHICAL=1 MAX_UNGROUP_SIZE=0]
bash scripts/m8_report.sh <tag>          # area + raw OpenSTA  -> results/orfs/<tag>/m8_sta.txt
bash scripts/m8_paths.sh <tag>           # critical-path list  -> results/orfs/<tag>/m8_critical_paths.md
bash scripts/m8_sweep.sh                 # config sweep (M8_JOBS=1 if memory-limited)
python3 scripts/m8_summarize.py          # table below
bash scripts/m8_modarea.sh <tag>         # per-module area from a hierarchical run
```
Inputs: `synthesis/iprv_ooo_core.mk` (ORFS design config), `constraints/iprv_ooo_core.sdc.in` (20 ns clock, 0.25 ns
uncertainty, 30% I/O delays, `rst_ni` false path). 20 ns is a placeholder target; the frequency is set from the measured
path in M9.

## RTL change for synthesis (the only RTL edit in M8)
`CFG_CHECKS` (default 1) and `CFG_TRACE` (default 1) in `iprv_types_pkg.sv`. 0 removes the invariant monitor and ties off
the retire-trace ports. Default simulation is unchanged: gate re-run, lint PASS, random 300/300, ui 54, um 13, ua 19,
uc 1, mi 14, directed 10/10. Synthesis uses `CHECKS=0 TRACE=0`. `lint.sh` with those macros gives unused-signal warnings
(verification-only signals); that profile is not lint-gated.

The first baseline (`base`, checks and trace on) had a raw WNS of -309 ns: the worst path ended in the invariant monitor
(`u_chk.err_o[0]`), which is simulation-only. That run is kept only to show why the monitor must be excluded.

## Area (sky130hd, SYN tier)
| run | area (mm2) | seq (mm2) | flops | raw WNS @20 ns |
|---|---|---|---|---|
| base: checks+trace on, ABC speed (not a product number) | 3.770 | 1.135 | 38208 | -309.25 |
| **syn_speed**: default config, ABC speed script | **2.828** | 1.134 | 38199 | -54.57 |
| syn_area: default config, ABC area script | 2.904 | 1.134 | 38199 | -45.60 |
| trace ports on (CHECKS=0 TRACE=1), area script | 3.044 | 1.134 | 38200 | -45.19 |
| ROB_N=32 | 2.519 | 0.913 | 30817 | -41.53 |
| ROB_N=16 | 2.321 | 0.802 | 27099 | -42.14 |
| NPHYS=64 | 2.546 | 1.048 | 35310 | -43.23 |
| NCK=2 | 2.869 | 1.111 | 37422 | -43.93 |
| IQI/IQM/IQA = 8/2/4 | 2.817 | 1.091 | 36727 | -45.11 |
| BPU_MODE=1 (bimodal only) | 2.727 | 1.039 | 35015 | -41.90 |

Default config: ROB 64, NPHYS 96, NCK 4, IQ 16/4/8. All sweep rows use the ABC area script, so compare them with `syn_area`.

Reading the sweep:
- Verification-only logic is about 0.94 mm2 of the first baseline (monitor plus trace ports plus extra PRF read ports); the trace ports alone cost 0.14 mm2.
- ROB size is the largest area knob: 64 to 32 entries saves 0.39 mm2 (13%) and costs 0.4% IPC (M6).
- NPHYS 96 to 64 saves 0.36 mm2 at about 0% IPC cost (M6).
- NCK and the issue-queue sizes are small area knobs. NCK=2 costs 9.3% IPC (M6), so it is a bad trade.
- The TAGE-lite predictor adds 0.18 mm2 over bimodal for +2.3% IPC (M6).

Per-module area (hierarchical run `syn_hier`, area script, 3.05 mm2 total): top-level core logic (ROB, PRF, issue queues,
dispatch, CDB) 2.04, BPU 0.37, muldiv 0.17, LSU 0.16, rename 0.11, ALUs 0.054 (2), CSR 0.029, decode 0.004, RVC expand 0.003.
Hierarchical runs are not comparable bit-for-bit with the flat ones (cross-boundary optimisation is lost).

## Memories are flops (honest SRAM statement)
All arrays (PRF, ROB, queues, predictor tables) map to flip-flops: 38.2K flops, 40% of area. No SRAM macro is used.
`SYNTH_MEMORY_MAX_BITS` was raised to 200000 in the design config so ORFS does not reject them. A real implementation
would use macros or latch arrays for the PRF and predictor tables. No SRAM area or timing is inferred here.

## Timing (raw SYN tier)
All variants fail 20 ns by 41 to 55 ns raw, so the raw worst path is about 60 to 75 ns. This is unrepaired: no sizing,
no buffer tree, no wire RC. It is a lower bound on the work for M9, not an Fmax claim. OpenSTA power (about 0.09 W) used
default activity and did not converge; it is not reported as a result.

Critical-path groups on `syn_speed` (`results/orfs/syn_speed/m8_critical_paths.md`):
| rank | endpoint group | worst slack (ns) |
|---|---|---|
| 1-4 | issue-queue entry registers (`rdy_q`, `im`, `ia`, `ii`) | -54.6 |
| 5-6 | `iss_q`, `ii_v` | -53.9, -53.1 |
| 7 | BPU `bim_q` (commit-time predictor update) | -49.4 |
| 9 | fetch decode queue `dq_q` | -21.6 |
| 10-11 | BPU tagged tables `t1_q`, `t2_q` | -20.0 |
| 12 | `rob_q` | -16.6 |

The worst path starts at `rob_head_q` and is 373 cells deep with 74 ns arrival. Only 6% of it is fanout-driven, so this
is real logic depth. By RTL inspection it is: ROB-head read (64:1 mux on a wide entry) → commit/trap/redirect decision →
flush kill broadcast into the issue queues and rename. The `bim_q` path is the same commit decision feeding the predictor
update write enables (the area-script netlist adds a 1024-fanout net there, an unbuffered-net artefact).
Candidates for M9: register the ROB head (prefetch), register the flush/redirect one cycle, and decouple predictor
update from the commit path.

## Failure and rerun
`cfg_rob32` first died with "ABC failed with status 9" (killed, peak 4.9 GB) with two synth jobs in parallel on a 7.8 GB
machine. It was rerun serially and succeeded. Runs take 9 to 90 min; ABC is single-threaded.

## Limits
- One corner (TT, 1.8 V, 25 C), SYN tier only; no repair, no wires, no clock tree.
- A `repair_design` experiment without placement produced long serial buffer chains and was discarded, so no
  buffered-SYN numbers are reported.
- ABC speed and area scripts give different netlists; the sweep uses only the area script.
- IPC effects quoted from M6 were measured in simulation, not in synthesis.
- No equivalence check between RTL and netlist was run (Yosys `eqy` available but not used).
