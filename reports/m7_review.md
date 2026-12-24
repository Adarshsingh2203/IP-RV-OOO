# M7 review: verification closure + formal

## What was executed
| Item | Result |
|---|---|
| Lint (`iprv_ooo_core`) | PASS |
| Random vs Spike (lat 0/3/7) | 300/300 |
| riscv-tests ui / um / ua / uc / mi | 54 / 13 / 19 / 1 / 14, all PASS |
| Directed (now 10, +`mem_amo_fault`, +`selfchk_wfi_timer`) | 10/10 PASS |
| X-init regression (random 300, ui 54, um 13, ua 19, uc 1, mi 14, directed 10) | all PASS |
| Verilator line+toggle coverage (`scripts/m7_coverage.sh 40`, 163 ELFs at lat 0 and 3) | 95.00% -> **96.00%** (1655/1716) |
| Formal (SymbiYosys + bitwuzla), `reports/m7_formal.md` | see below |

No RTL was modified in M7 (the formal agent changed nothing under `rtl/`).

## Formal results (small config only: NPHYS=36, NCK=2, ROB_N=16)
- **PROVEN (unbounded, k-induction k=2):** free-list/ring bounds and free count (P3), ring slot holds in-flight pdst (P8),
  conservation of physical registers (P1), freshly allocated pdsts (P5), spec RAT == ARAT when head==cpt and after flush
  (P6, P7), plus checkpoint lemmas L0-L3.
- **BOUNDED only:** spec RAT injectivity (P2) and no use-after-free (P4): BMC depth 5, induction timed out at 2400 s. They
  follow from the proven lemmas on paper but are NOT claimed as proven.
- **Mutation sanity:** 12/12 injected rename bugs produce counterexamples (steps 3-5, 15-246 s).
- **Core-level BMC** (`iprv_ooo_core`, NPHYS=64, ROB_N=8, NCK=2): monitor error flags stay 0 and ROB/free-count invariants hold
  for 12 steps. BOUNDED.
- A harness bug (NCK truncation made checkpoints unreachable, so early proofs were vacuous) was found with cover statements,
  fixed, and everything re-run.
- `scripts/m7_formal.sh` was not re-run end to end by me; per-job results in `formal/results/*.res` match the report.

## Coverage
Closed with new directed tests: serial AMO misaligned/access faults, LR access fault, blocking WFI wake by timer, timer
interrupt taken and masked. Remaining ~4% is mostly Verilator artefacts (declarations, function bodies), the dead serial-path
`ld_ext` halfword code, CSR counter writes (`mcycle`, `mcountinhibit`, `mcounteren`; Spike lock-step cannot compare counter
reads), `irq_meip_i`/`irq_mtip_i` port toggles, the `FU_ILL` default, and the flush-concurrent-with-commit rename path (covered
formally, never hit in simulation).

## Findings
- `iprv_ooo_checks` reads `ring_i` out of bounds when NPHYS<64, firing monitor bit 0 spuriously in formal at NPHYS=48.
  Default config is unaffected. Not fixed (simulation-only monitor).
- SC to an invalid address with no reservation faults in the RTL but only fails in Spike. Both are legal per the spec; the
  lock-step test avoids this case.

## Limits (honest)
- Formal is small-config only; default 96/64/4 and NCK>2 are not proven. Deep BMC did not scale (depth 5 for rename, 12 for core).
- LSU, frontend and CSR have no formal proofs; they rely on simulation and the invariant monitor.
- No UVM executed; the environment is C++/Python lock-step vs Spike.
- Interrupt timing is checked by RTL-only self-checking tests, not lock-step.
