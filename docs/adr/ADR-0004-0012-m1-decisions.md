# ADR-0004 to ADR-0012 – M1 architecture decisions

Format: Context / Decision / Alternatives / Consequences. Status: Accepted (pending user review of M1).

## ADR-0004 Distributed issue queues
Context: 2-wide core; wakeup/select is a likely critical loop. Decision: INT 16, MEM 12, MULDIV 4 entries, 1-cycle loop only for INT ALU. Alternatives: unified 32 (worse timing). Consequences: queue-full stalls possible; sizes tuned in M6.

## ADR-0005 Unified PRF with ring free list and branch checkpoints
Decision: 96 physical registers; free list is a 64-deep always-full ring FIFO; 8 checkpoints, per-uop `br_mask`; recovery by pointer restore. Alternatives: bit-vector free list with walk-back (slower recovery), ROB walk RAT recovery. Consequences: leak-free by construction; at most 8 unresolved branches in flight.

## ADR-0006 Scope: M+U only, no S-mode/MMU/FPU/PMP/debug
Context: a deliberate change from the earlier M/S/U proposal. Decision: RV64IMAC_Zicsr_Zifencei, M+U, bare addressing, PADDR_W=40. Rationale: Sv39 and FPU multiply verification and PnR cost without strengthening the OoO story; 7 GB RAM limits PnR. Consequences: cannot boot Linux; the ISA profile is extendable later.

## ADR-0007 Flop-based PRF, 8R/4W
Alternatives: SRAM (port count unsupported), latch array (hard in the OpenSTA flow). Consequence: ~6 K flops; area-heavy but predictable.

## ADR-0008 Non-speculative load wakeup in baseline
Dependents of a load wake after hit confirmation. Speculative wakeup with replay is an M6 optimisation, compared against baseline.

## ADR-0009 Memory-order violation recovery by flush at commit
Simple and verifiable; early recovery is an M6 option. Livelock is prevented by the wait table plus serialisation after 3 violations.

## ADR-0010 4-wide is parameterised, validated at unit level and by synthesis only
No IPC or PnR claims for `OOO4_EXT`.

## ADR-0011 L1D write-back, write-allocate, non-blocking with 2 MSHRs
Alternative: write-through (simpler, more bus traffic, bigger store queue pressure). Consequence: needs dirty bits and an eviction buffer.

## ADR-0012 Synchronous active-low reset
Datapath registers are not reset. The SoC deasserts reset synchronously. Avoids async-reset recovery/removal timing issues in the open flow.
