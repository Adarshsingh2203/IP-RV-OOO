# M3 Review – Register renaming and out-of-order execution

Date: M3 completion. All results below were produced by commands in `scripts/` and read from their output.

## Objectives and deliverables
| Deliverable | Where |
|---|---|
| Frontend: 64-bit fetch, halfword queue, 2-wide RVC extract/expand | `rtl/frontend/iprv_frontend.sv` |
| Rename: Spec RAT, ARAT, 64-slot free list, intra-group forwarding, flush recovery | `rtl/rename/iprv_rename.sv` |
| Invariant monitor (I1–I5, ROB occupancy, leak check) | `rtl/rename/iprv_ooo_checks.sv` |
| ROB (64), IQ_INT (16, 2 ports), IQ_MD (4), PRF 96x64, bypass, BRU, serial head-exec FSM, commit/flush/IRQ | `rtl/top/iprv_ooo_core.sv`, `rtl/execution/iprv_exec_int.sv` |
| Types/sizes | `rtl/interfaces/iprv_types_pkg.sv` |
| Testbench (64-bit imem, 2 retire channels, monitor abort) | `tb/tb_ooo_core.cpp` |
| Scripts | `build_sim_ooo.sh`, `m3_regress.sh`, `m3_mutation.sh`, `m3_ipc.sh`, `run_ooo_*.sh` |
| ADRs | `docs/adr/ADR-0013-0015-m3-decisions.md` |

`iprv_csr` `instret_inc_i` widened to 2 bits (two commits per cycle); M2 core re-verified after the change.

## Acceptance (docs/10): results actually run
| Criterion | Result |
|---|---|
| Lock-step vs Spike, riscv-tests (ui/um/ua/uc/mi), lat 0/3/7 | 101/101 PASS (same 4 documented exclusions as M2) |
| Constrained-random, 300 programs x lat 0/3/7 | 300/300 PASS, 1,730,516 lock-step instrs (lat-0 count; every latency compared) |
| Directed (trap/irq/priv lock-step + irq self-check), lat 0/3/7 | 2/2 PASS |
| x-initial-unique (`+verilator+rand+reset+2`), 60 random + riscv-tests + directed | all PASS |
| Invariant monitors silent (any non-zero `chk_err` fails the run) | silent in every run above |
| PRF leak test: free count returns to 64 whenever ROB is empty (bit 4), plus per-cycle preg conservation (bit 0) | silent in all runs |
| Lint: Verilator -Wall + yosys-slang, both tops (`iprv_ooo_core`, `iprv_ref_core`) | clean (waivers in `verilator.vlt`, each justified) |
| Monitor effectiveness (mutation test, `scripts/m3_mutation.sh`) | 3/3 injected bugs detected: stale-not-freed (err 0x01), incomplete RAT restore (0x10), free-list head not rolled back (0x14) |
| M2 reference core regression after CSR change | riscv-tests 101/101 (lat 0,3) |

## Review-question status (docs/11)
* Q4 (preg leaks after recovery): structurally prevented (ADR-0015) and monitored every cycle; mutation-tested.
* Q5 (exceptions through speculation): exceptions are recorded per ROB entry and only acted on at commit; younger
  work is flushed. Nothing is speculative yet, so this is only partially exercised until M4.
* Q6 (IPC bottleneck): measured below – the control-uop frontend stall dominates.
* Q1–Q3, Q7: not yet addressed (M4/M5/M8).

## IPC snapshot (random streams, `scripts/m3_ipc.sh`; same program, same memory model)
| program | lat | ref core IPC | OoO IPC |
|---|---|---|---|
| rnd_100 | 0 / 3 | 0.160 / 0.122 | 0.323 / 0.278 |
| rnd_101 | 0 / 3 | 0.167 / 0.126 | 0.343 / 0.289 |
| rnd_102 | 0 / 3 | 0.169 / 0.126 | 0.341 / 0.290 |

~2x over the multi-cycle reference. This is a functional-milestone baseline, not a performance claim.
Limiting factors (by design, to be removed): (1) ~6-cycle bubble per control uop (no prediction), (2) all memory/CSR
ops serialised at the ROB head, (3) fetch redirect empties the queue even for not-taken branches.

## Known limitations / deviations
* No speculation, no branch predictor, no real LSU, no store buffer (M4/M5/M6).
* IQ and wakeup are single-threaded structures sized per docs/03; no timing data yet (M8).
* The "assertions" are RTL monitor bits observed by the testbench (Verilator-friendly, formal-ready), not SVA concurrent
  assertions; formal properties are an M7 deliverable.
* Interrupt vs. Spike lock-step is deterministic only for the directed programs; random streams contain no
  traps or interrupts (unchanged from M2).
* MUL/DIV serialises (one op in flight); DIV is 66 cycles.
* Not covered: fetch-fault on the second half of a 32-bit instruction at a RAM boundary and X-propagation (2-state sim only).

## Verdict
M3 acceptance criteria met. Ready for M4 (branch prediction hooks, rename checkpoints, speculative execution and
recovery) pending approval.
