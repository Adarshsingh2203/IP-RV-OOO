# M6 Review — Predictor ablation, configuration sweeps, benchmarks

## Delivered
- **Build-time configuration** (`-DCFG_*` via `CFG="NAME=VAL ..." scripts/build_sim_ooo.sh`): `ROB_N` (16/32/64), `NPHYS` (64/96/160), `IQI_N`, `IQM_N`, `IQA_N`, `NCK` (≤7). All hard-coded 64-entry ROB / free-list / 6-bit index assumptions in the core, rename, checks and LSU were replaced by parameter-derived widths. Default config unchanged.
- **Predictor ablation switches** in `rtl/predictor/iprv_bpu.sv`: `CFG_BPU_MODE` (0 TAGE-lite, 1 bimodal, 2 static backward-taken, 3 always not-taken), `CFG_RAS_EN`, `CFG_BTB_EN`.
- **Benchmarks** (`scripts/build_bench.sh`): riscv-tests dhrystone (fixed 500 iterations), median, qsort, towers, rsort, multiply, memcpy, vvadd. `mm`/`spmv` skipped: they need floating point and this toolchain has no soft-float libgcc. Console/HTIF printing and cycle-CSR reads are patched out on a *copy* of the sources.
- Scripts: `bench_run.sh`, `bench_spike.sh`, `m6_sweep.sh`, `m6_summarize.py`, `m6_verify.sh`, `run_cfg_regress.sh`. Raw data: `results/m6/*.txt`; table: `results/m6/summary.md`.

## Correctness evidence (executed)
- Default RTL after all edits: lint PASS; random 300/300, ui 54/54, um 13/13, ua 19/19, uc 1/1, mi 14/14, directed 8/8.
- Non-default sizes (ROB 16/32, NPHYS 64/160, small IQ/NCK combos, ROB32+PRF64+NCK2): all riscv-tests + directed pass at lat 0/3/7 in lock-step vs Spike. Constrained-random was **not** run on non-default sizes.
- Predictor variants (BPU 1/2/3, no RAS, no BTB): riscv-tests + directed pass at lat 0/3.
- All 8 benchmarks match Spike instruction-for-instruction (lock-step) on default and on every predictor variant at lat 0/3; all 15 sweep configs pass the benchmarks' own self-check.

## Results (8 benchmarks; geometric-mean IPC; lat = data-memory latency in cycles)
| config | geomean IPC lat0 | lat3 | vs base lat0 | vs base lat3 | mispredicts /1k insts |
|---|---|---|---|---|---|
| base (TAGE-lite+BTB+RAS) | 0.921 | 0.548 | – | – | 14.9 |
| bimodal only | 0.900 | 0.537 | -2.3% | -1.9% | 15.4 |
| static BTFN | 0.889 | 0.531 | -3.4% | -3.1% | 22.5 |
| always not-taken | 0.712 | 0.472 | -22.6% | -13.7% | 86.1 |
| no RAS | 0.918 | 0.546 | -0.3% | -0.2% | 19.9 |
| no BTB (JALR) | 0.920 | 0.548 | 0.0% | 0.0% | 15.0 |
| ROB 16 / 32 | 0.911 / 0.917 | 0.544 / 0.548 | -1.1% / -0.4% | -0.6% / +0.1% | 14.7 / 14.8 |
| PRF 64 / 160 (base 96) | 0.921 / 0.921 | 0.548 / 0.548 | +0.1% / 0.0% | 0.0% / 0.0% | 14.9 |
| IQ int 8 / AGU 4 / all small | 0.921 / 0.920 / 0.920 | 0.548 | ≈0 | ≈0 | 14.8 |
| checkpoints 2 / 7 (base 4) | 0.835 / 0.932 | 0.521 / 0.548 | -9.3% / +1.2% | -4.8% / +0.2% | 14.2 / 14.8 |

Per-benchmark table (IPC and mispredict rate): `results/m6/summary.md`.

## Interpretation (what the data does and does not say)
- **TAGE-lite vs bimodal gains only 2.3% geomean.** The per-benchmark gap is large where history helps (median mispredict 15.6% → 30.6%, towers 26.5% → 40%, dhrystone 2.2% → 4.2%) but qsort *improves* slightly with bimodal (data-dependent branches, history adds aliasing). These kernels are small and the core is not predictor-limited elsewhere, so the geomean understates the benefit on branch-correlated code. Honest conclusion: TAGE-lite earns its area on correlated code only; whether it earns it for this IP is an M8/M9 area question.
- **RAS matters for call-heavy code** (dhrystone mispredicts 2.2% → 20.1% without it, but only -1.6% IPC there); **the 16-entry BTB is irrelevant on this set** (returns dominate JALR use and the RAS covers them).
- **ROB, PRF and issue-queue sizes barely move IPC** (all within ±1.1% except tiny ROB 16). A 64-entry PRF (32 free registers) performs the same as 96 or 160. The core is not window-limited: it is limited by the single AGU, one outstanding data-memory access, stores written at the ROB head (ADR-0020), decode-stage prediction with a branch ending the dispatch group, and 2-wide dispatch. Larger windows would only pay off after those are widened. This is a measured result for these 8 kernels at 2-wide, not a general statement.
- **Checkpoints are the one resource that matters:** NCK=2 costs 9.3%; NCK=7 gains 1.2% over 4 (diminishing). NCK=4 is a reasonable default.
- Candidate area savings for M8/M9 (to be confirmed by synthesis, not claimed yet): NPHYS 96 → 64, ROB 64 → 32, IQ shrinks.

## Known limits / caveats
- IPC figures are RTL simulation with an ideal, fixed-latency, always-hit data memory (lat 0/3); no caches, no instruction-fetch latency model beyond the TB, so they are *pre-synthesis architectural* IPC, not system performance.
- Benchmarks are short (7k–365k instructions): cold-start effects dominate towers/vvadd/median. Single run per configuration (deterministic; no variance estimate). Dhrystone is a fixed 500-iteration run (the timer-driven rerun was removed for lock-step determinism) so it is not a DMIPS figure.
- No FP benchmarks (ISA profile has no FPU).
- Wait-table (M5) benefit still not ablated: it never fires in these benchmarks beyond a handful of replays (≤22).
- One Verilator build (`IQA_N=4`) aborted with an internal "locked Thread Pool" error on first attempt and passed on retry; unrelated to the RTL.
- Formal, coverage, SYN and PnR remain for M7–M9.
