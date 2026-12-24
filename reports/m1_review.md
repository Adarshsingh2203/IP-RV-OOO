# M1 Review – ISA definition and architectural specification

## Deliverables
| Item | Status | Evidence |
|---|---|---|
| Product spec | done | docs/01 |
| ISA compliance spec | done | docs/02; `scripts/m1_isa_check.sh` → `reports/m1_isa_check.log` (PASS, re-run) |
| Microarchitecture spec + block diagram | done | docs/03 (mermaid) |
| Interface spec | done | docs/04 |
| Memory hierarchy spec | done | docs/05 |
| Clock/reset spec | done | docs/06 |
| Exception/interrupt spec | done | docs/07 |
| Register (CSR) map | done | docs/08 |
| Trade-off analysis | done | docs/09 |
| Milestones and acceptance | done | docs/10 |
| Review questions Q1–Q7 | done (Q6/Q7 hypotheses) | docs/11 |
| Coding standard + lint script | done (lint untested on RTL: none exists) | docs/12, `scripts/lint.sh`, `verilator.vlt` |
| ADRs 0001–0012 | done | docs/adr |

## What was actually executed
Only the Spike ISA-profile check (PASS) and the M0 smoke tests. Everything else is documentation. No performance, timing or area number in the specs has been measured; they are targets or hypotheses and are labelled as such.

## Open points for your decision
1. **Scope deviation:** M+U only, no S-mode/MMU, no FPU (ADR-0006). It cannot boot Linux; the reason is verification effort and the 7 GB RAM PnR limit. The profile can be extended later.
2. **KLayout** is absent, so no GDS. M9 can stop at `6_report`, or I can ask for approval to install KLayout.
3. A few spec points are provisional until measured: ROB/PRF/IQ sizes, the 50 MHz goal, the mispredict penalty.
4. `lint.sh` is untested against real RTL, and will be exercised first in M2.

## Recommendation
Approve M1 and proceed to M2 (in-order RV64IMAC reference core with Spike lock-step).
