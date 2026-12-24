## ADR-0016: Decode-stage prediction with TAGE-lite, JALR-only BTB and RAS
Status: accepted (M4)
- Decision: predict in the frontend at the decode-queue push. Direction: 1024x2b bimodal plus tagged tables T1 (128 entries, 8-bit history) and T2 (128 entries, 16-bit history), entries `{v, tag8, ctr3, u}`. BTB: 16 entries, used only for JALR targets. RAS: 8 entries, pointer-only repair. JAL and conditional-branch targets are computed at predecode (pc+imm).
- Why: no BTB lookup in the fetch loop keeps the fetch path short and the timing risk low; the cost is about 2 bubble cycles on a predicted-taken branch.
- Training happens at commit from a history snapshot carried with the branch, so wrong-path branches never pollute the tables. Direction tables are not reset (performance-only state).
- Safety: the backend verifies every control uop, so a wrong prediction can only cost cycles, never correctness.
- Alternative rejected: fetch-stage BTB/PHT (lower taken penalty, longer critical path); revisit in M6.

## ADR-0017: Rename checkpoints (NCK=4), no-walk recovery
Status: accepted (M4)
- One checkpoint per conditional branch or JALR; JAL needs none. A checkpoint holds the post-group spec RAT and free-list head, so restore is a single-cycle copy with no ROB walk.
- A branch is always the last uop of a dispatch group. The checkpoint ring stalls dispatch when full.
- Rolling the free-list head back returns squashed allocations in the original order, so no physical register leaks (invariant bit 7 checks the spec RAT never maps to a free preg; bits 0/4 check conservation).
- Trade-off: branch ends a dispatch group (IPC cost); only 4 unresolved branches in flight.

## ADR-0018: ROB-age squash and removal of the control stall
Status: accepted (M4)
- On mispredict, entries younger than the branch (by ROB age) are killed in the IQs, execute stage and MUL/DIV unit; the ROB tail is set to branch+1. Fetch redirects to the actual target.
- The M3 `ctl_wait` stall is removed. MRET and FENCE.I rely on a commit-time full flush; wrong-path younger uops are harmless.
- Flush (trap/interrupt) has priority over mispredict.
- Bug found and fixed in M4: a flush that cancelled a pending MUL/DIV start left `md_busy` set forever (hang, seed-dependent). The start is no longer cancelled by flush; the result is killed instead.
