# IP-RV-OOO – Milestones and Acceptance Criteria

Each milestone: **Objective / Deliverables / Depends on / Acceptance**. A milestone closes only when a report in `reports/` links executed evidence (logs under `logs/` or `results/`).

| # | Objective | Deliverables | Depends | Acceptance |
|---|---|---|---|---|
| M0 | Environment audit | audit report, smoke script, pinned tools | – | all tools run; limits documented (**done**) |
| M1 | Specification | docs 01–12, ADRs, ISA check vs Spike, lint config | M0 | ISA check passes; review approved by user |
| M2 | In-order single-issue RV64IMAC core | `iprv_pkg`, fetch/decode/ALU/LSU/CSR, ref memory model, Verilator TB with Spike lock-step, lint script | M1 | riscv-tests rv64ui/um/ua/uc/mi pass in lock-step; lint clean (`-Wall`); no divergence on 1M random instrs |
| M3 | Rename + OoO execute | RAT, free list, PRF, IQs, CDB, bypass | M2 | invariants I1–I5 assertions silent; same lock-step pass; PRF leak test (free count returns to 64) |
| M4 | ROB, speculation, recovery | ROB, checkpoints, flush, exceptions | M3 | mispredict storm test; precise exceptions test; trap tests vs Spike; measured mispredict penalty |
| M5 | LSU | LQ/SQ, forwarding, violation replay, L1D + AXI | M4 | memory-ordering directed tests; forwarding tests; violation livelock test; AMO/LR/SC tests |
| M6 | Predictors + perf | BTB, TAGE-lite, RAS, perf counters, benchmarks | M5 | accuracy and IPC measured on a benchmark set; ablation vs bimodal; sweeps ROB/PRF/IQ |
| M7 | Verification closure + formal | assertions, SymbiYosys properties (free list, ROB pointers, RAT), coverage, regressions | M5 | formal proofs pass with stated depth/bounds (bounded vs unbounded stated); regression green; coverage report |
| M8 | Synthesis + timing | Yosys flow, SDC, area/timing report (SYN tier) | M6 | reproducible script; critical-path list; gates/area table for each config |
| M9 | Physical + PPA | ORFS runs to `6_report` (KLayout absent → GDS blocked unless approved), ≥5 optimisations compared | M8 | baseline and each optimisation measured in SYN / PRE-LAYOUT / POST-LAYOUT; honest WNS/area/power |
| M10 | Final review | summary report, README, reproduction script | M9 | clean-checkout reproduction from scripts; every claim traceable to a log |

## Status
| Milestone | Status | Report |
|---|---|---|
| M0–M3 | closed | `reports/m0*`, `m2_*`, `m3_review.md` |
| M4 | closed (see report for stated limits) | `reports/m4_review.md` |
| M5 | closed | reports/m5_review.md |
| M6 | closed | reports/m6_review.md |
| M7 | closed (formal on small config only: 10/12 rename properties proven unbounded, rest bounded) | reports/m7_review.md, reports/m7_formal.md |
| M8 | closed (SYN tier only; raw timing unrepaired, 20 ns not met) | reports/m8_review.md |
| M9 | PARTIAL (2 runs to global route; detailed route failed; no GDS; 1 combined optimisation pair) | reports/m9_review.md |

## Stage gating rules
* No RTL beyond M2 scope before M2 acceptance. Each stage keeps previous tests running (regression only grows).
* Any failed acceptance item is recorded in the milestone report with a root cause, not removed.
* Claims about frequency, IPC and area are made only for a configuration and tier that was measured.
