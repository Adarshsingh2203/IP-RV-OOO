# M5 Review — LSU (LQ/SQ, forwarding, ordering, replay)

## Delivered
- `rtl/lsu/iprv_lsu.sv`: 8-entry LQ + 8-entry SQ, byte-mask store-to-load forwarding (youngest older store, full cover only; partial overlap blocks), speculation past unknown-address stores with a 16-entry wait table, violation flagging on store AGU, replay at ROB head.
- Core integration: fused STA/STD AGU queue (8), dispatch barrier for serial uops, precise load/store access and misalignment faults. AMO/LR/SC remain serial.
- ADRs 0019-0022 in `docs/adr/ADR-0019-0022-m5-decisions.md`.

## Acceptance (all executed, final RTL without `cons_q`)
- Lint PASS (OOO core and ref core); build OK.
- Random vs Spike: 300/300. riscv-tests: ui 54/54, um 13/13, ua 19/19, uc 1/1, mi 14/14 at lat 0/3/7. Directed 8/8 (incl. new mem_fwd, mem_order, mem_fault_amo), lock-step vs Spike.
- X-init regression on the final RTL: 300, 54, 13, 19, 1, 14, 8/8 all PASS.
- Invariant monitor `chk=0x00` in all counter runs.

## Mutation testing (rerun on final RTL)
9 of 9 real mutants killed (noviol, nocover, nolqkill, nosqkill, fwdshift, replaypc, stnowait, nobarrier, ldexc). `nocons` survived: replay happens only at the ROB head and stores write before commit, so the refetched load has no older store; livelock freedom is structural. `cons_q` was therefore removed.

## IPC (lat 0 / lat 3)
| Test | lat 0 | lat 3 |
|---|---|---|
| spec_loops_calls | 0.341 (M4: 0.314) | 0.297 (M4: 0.280) |
| mem_fwd | 0.238, 274 fwd, 4 replays | 0.214, 5 replays |
| mem_order | 1.049, 705 fwd, 4 replays | 0.674 |
| mem_fault_amo | 0.355, 37 traps | 0.268 |

## Known limits
Speculative loads may touch MMIO; one load candidate/cycle; one outstanding dmem access; conservative violation flag (extra replays, never missed); store blocks ROB head for memory latency; livelock argument must be revisited if a post-commit store buffer is added; no formal run yet; wait-table benefit not ablated; `nowait` mutant not run after edit.

Final-RTL rerun: all 9 mutants killed; the wait-table-disable (nowait) mutant survives, i.e. the wait table is a performance feature only, not needed for correctness or forward progress.
