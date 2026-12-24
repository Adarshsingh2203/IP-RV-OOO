# M4 Review – Branch prediction, checkpoints and speculative execution

All results below were produced by commands in `scripts/` and read from their output.

## Deliverables
| Deliverable | Where |
|---|---|
| TAGE-lite predictor, JALR BTB, RAS | `rtl/predictor/iprv_bpu.sv` |
| Frontend prediction, predecode targets, internal redirect | `rtl/frontend/iprv_frontend.sv` |
| Rename checkpoints (save/restore, no walk) | `rtl/rename/iprv_rename.sv` |
| Mispredict detect, age-based squash, commit training, perf counters | `rtl/top/iprv_ooo_core.sv` |
| New invariant: spec RAT never maps to a free preg (bit 7) | `rtl/rename/iprv_ooo_checks.sv` |
| Directed tests | `verification/directed/{spec_wrongpath,spec_loops_calls,selfchk_irq_spec}.S` |
| Scripts | `m4_directed.sh`, `m4_sweeps.sh`, `m4_mutation.sh`, `m4_ipc.sh`, `seed_sweep.sh`, `dbg_ooo.sh` |
| ADRs | `docs/adr/ADR-0016-0018-m4-decisions.md` |

## Acceptance results (executed)
| Criterion | Result |
|---|---|
| riscv-tests lock-step vs Spike, lat 0/3/7 | 101/101 PASS (54+13+19+1+14) |
| Constrained-random, 300 programs x lat 0/3/7 | 300/300 PASS, 1,730,563 lock-step instructions |
| Directed (trap/irq/priv, selfchk_irq, spec_wrongpath, spec_loops_calls, selfchk_irq_spec) | 5/5 PASS at lat 0/3/7 |
| Interrupts under deep speculation: `selfchk_irq_spec`, 30 seeds x lat 0/3/7 | all PASS |
| Invariant monitors | silent in all runs above |
| Lint (Verilator -Wall + slang) `iprv_ooo_core` | clean |
| x-initial-unique build (`XINIT=1`), full regression | all PASS: random 300/300, riscv-tests 101/101, directed 5/5 |

## Bug found by verification
`selfchk_irq_spec` hung on about a quarter of seeds. Root cause: a flush cleared the pending MUL/DIV start while `md_busy` stayed set, so the unit never completed. Fixed (start no longer cancelled; result killed). Before the fix 11 of 40 seeds failed at lat 3; after the fix 0 of 90.

## Mutation evidence (`scripts/m4_mutation.sh`)
| Mutant | Outcome |
|---|---|
| Free-list head not rolled back on mispredict | KILLED, invariant 0x04 |
| Spec RAT not restored | KILLED, invariant 0x80 |
| ROB tail keeps one wrong-path entry | KILLED (timeout, 69 retired) |
| Younger IQ entries not squashed | KILLED (timeout, 633 retired) |
| Squashed MUL/DIV result still broadcast | **SURVIVED** |

The surviving mutant is honest to report: a stale write to a freed preg is harmless by design (realloc and the first new writer are at least two cycles later), and `md_kill_q` plus the ROB `done` gating still protect commit. The `!md_young` term on the wakeup is therefore redundant in this test; it was not shown to be necessary.

## Performance (random programs, lat 0 / lat 3)
IPC about 0.31 / 0.28 with 382–466 mispredicts on 595–713 branches, i.e. no better than M3 (0.32–0.34). Random streams have unpredictable branches and serial memory ops, so they do not show predictor value. A predictable-branch benchmark comparison M3 vs M4 was NOT produced in this milestone.

## Review questions
- Q4 (preg leaks after recovery): free-list head rollback to the checkpoint plus monitor bits 0, 4, 7; mutation `ckhead` proves detection.
- Q5 (exceptions through speculation): wrong-path exceptions and serial ops only act at the ROB head, so they are squashed before they can trap; trap/interrupt flush has priority over mispredict.
- Q6 (IPC bottleneck): serial memory/CSR execution at the ROB head (fixed in M5), the branch-ends-group rule, and about 2-cycle taken-branch bubbles.

## Known limits
Decode-stage prediction (about 2-cycle taken bubble); branch ends a dispatch group; one predictor-training port; pointer-only RAS repair; NCK=4; loads/stores/AMO/CSR still serial at the head; no formal run yet.

## Predictor benefit (`scripts/m4_bench.sh`, `spec_loops_calls`, 43.5k instructions)
| Core | lat 0 cycles | lat 3 cycles |
|---|---|---|
| M2 in-order reference | 277,390 | 348,141 |
| M4 OoO + BPU | 138,629 (IPC 0.314) | 155,601 (IPC 0.280) |

Mispredicts 1524 / 9437 branches (16%) versus about 60% on random programs. The M4 core is 2.0x / 2.2x faster than the M2 reference. An M3-vs-M4 comparison was not run (M3 RTL was not preserved as a buildable variant), and no predictor-off ablation exists yet; that is an M6 item.

## Open items
- No predictor-off ablation (M6).
- `docs/03` and `docs/10` are updated with M4 notes.
