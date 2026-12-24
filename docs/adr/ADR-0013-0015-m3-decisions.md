# ADR-0013 – 0015: M3 decisions

## ADR-0013: M3 is deliberately non-speculative

**Context.** M3 introduces register renaming and out-of-order execution. Speculation (branch prediction,
rename checkpoints, mispredict recovery) is a milestone of its own (M4).

**Decision.** In M3 the frontend stops dispatching after any control uop (branch, JAL, JALR, MRET, FENCE.I)
until it resolves (`ctl_wait`). Resolution redirects the fetch unit. Because nothing younger than an unresolved
control uop is ever in the ROB, no checkpoints and no wrong-path squash are needed.
Traps, interrupts, MRET and FENCE.I are handled by a full flush at commit.

**Consequences.** Out-of-order issue/wakeup/select, 2-wide rename/dispatch/commit, bypass and the
rename-recovery machinery are all exercised and verified, but a control uop costs ~6 cycles of frontend
bubble. M3 IPC (~0.3 on the random stream) is **not** representative of the final design.

## ADR-0014: Loads/stores/AMO/CSR/system ops execute in order at the ROB head (M3 only)

**Decision.** Serial ops are renamed and dispatched like any uop (so their results wake consumers through the
same rdy/wake network) but execute only when they reach the ROB head, using the M2 execution FSM. Stores and
CSR writes take architectural effect at head-execute/commit, so they can never be speculative or wrong-path
and no store queue is required yet. Interrupts are taken only when this FSM is idle and the head is not a
completed serial op, so a memory op is never half-done at an interrupt boundary.

**Consequences.** Precise exceptions for memory/CSR ops come for free. Memory-level parallelism is
zero; the real LSU (LQ/SQ, forwarding, ordering-violation replay) arrives in M5.

## ADR-0015: Free list as a 64-slot ring with commit pointer; flush = pointer reset

**Context.** Physical registers: 96 (32 architectural + 64 rename). Recovery must never leak registers
(review question 4).

**Decision.** The free list is a ring of exactly 64 slots with allocation pointer `head` and commit pointer
`cpt`. Slots `[head, cpt+64)` are free, slots `[cpt, head)` hold the in-flight destinations in program
order. At commit of a destination-writer the *stale* mapping is written to slot `cpt` and `cpt` advances. Flush sets
`head <- cpt` (all uncommitted allocations are returned in one cycle, no walk) and Spec RAT <- ARAT.

**Consequences.** Conservation (every preg is in exactly one of {ARAT, ring}) is a structural property and is checked
every cycle by `iprv_ooo_checks`. In M4, branch recovery will roll `head` back to a checkpointed value
(same mechanism, partial). The ring cannot overflow because its size equals the number of rename registers.

## Other M3 micro-decisions
* Issue queues are non-collapsing; oldest-first select uses the wrap-aware ROB-index age. Port 1 handles
  control uops, port 0 only ALU uops. Wake tags are broadcast at *select* for single-cycle ops (back-to-back
  dependent issue via a one-cycle bypass of the writeback register) and at *result write* for MUL/DIV and
  serial ops (late wake, no cancellation needed).
* The MUL/DIV unit has no abort; a flush marks the in-flight operation killed and its result is discarded.
* 64-bit instruction fetch into a halfword queue; two instructions (16/32-bit mix) are extracted per cycle.
