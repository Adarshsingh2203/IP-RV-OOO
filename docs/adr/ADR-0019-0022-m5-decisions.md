## ADR-0019: LSU structure — 8-entry LQ/SQ, commit-time replay, structural livelock freedom
Status: accepted (M5)
- Decision: LQ=8, SQ=8 (ring buffers with 4-bit pointers, 3-bit ids). Loads allocate at dispatch and carry a snapshot of the SQ tail (the set of older stores); stores carry a snapshot of the LQ tail (the set of younger loads). One load candidate per cycle, oldest first; one outstanding D-interface access.
- Loads speculate past older stores with unknown addresses unless their PC hashes into the 16-entry wait table. A store AGU event flags every younger load that already started and overlaps it (`lq_viol`); the flag is acted on only when the load is the ROB head: full flush and refetch at the load PC (ADR-0009). The core never needs early recovery.
- Livelock freedom (review question Q2) is structural, not a runtime guard: a replay is taken only when the violated load is the ROB head, and stores write memory before they commit (ADR-0020), so every older store has already left the SQ. The refetched load has no older store and cannot be violated again. An earlier draft added a "conservative mode" (wait for all older store addresses until the next load commits); the mutation run showed it redundant (disabling it and the wait table together still completed all loops), so it was removed. The 16-entry wait table (cleared every 65536 cycles) is a performance hint only. If a post-commit store buffer is added later, this argument must be re-examined.
- Forwarding: byte-mask compare inside the 8-byte block against the youngest older matching store. Full cover forwards (shift + sign/zero extend); partial overlap blocks until the store has drained. No multi-store merge.
- Size trade-off: 8+8 entries instead of the 16+16 of the original spec (doc 03 §8.1) because every extra entry adds CAM ports; sweeping LQ/SQ depth is an M6 item.
- Known conservative behaviour: a started younger overlapping load is flagged even if it forwarded from a store younger than the resolving one (extra replays, never a missed one).

## ADR-0020: Stores write memory at the ROB head, before commit
Status: accepted (M5)
- Decision: a store sends its D-interface write only when it is the oldest instruction in the ROB, and it commits when the write response arrives (`st_ok`). Access faults from the response are therefore precise (cause 7 at the store's own PC); misaligned stores trap at the AGU (cause 6).
- Why: keeps access-fault exceptions precise without a post-commit store buffer or imprecise-fault machinery; stores are never speculative.
- Cost: the store blocks retirement for the memory latency (lat 3 costs about 4 cycles per store). Follow-up (M6/L1D milestone): a post-commit store buffer with stores forwarded from it, once the L1D defines which faults can occur after commit.
- Interrupts are not taken while a store write is in flight (`lsu_st_active`), so a store is never half-visible.

## ADR-0021: Serial-uop dispatch barrier
Status: accepted (M5)
- Decision: while a K_SERIAL uop (CSR, AMO/LR/SC, FENCE, WFI, MRET, ECALL…) is in the ROB, no load/store is dispatched, and a memory uop is not dispatched in the same group behind a serial slot 0. Serial uops run at the ROB head with the LSU idle.
- Why: AMO/LR/SC/CSR/FENCE then see all older stores in memory and no younger load has bypassed them, with no extra interlock logic. Serial `ser_start` additionally waits for `!lsu_busy` so a squashed in-flight load response cannot collide with the serial FSM on the D-interface.
- Cost: loads/stores after a CSR/AMO/FENCE wait until it commits. Acceptable for the targeted workloads; a lighter FENCE/AMO path is possible later.

## ADR-0022: Fused AGU queue (STA/STD not split)
Status: accepted (M5)
- Decision: loads and stores enter one 8-entry AGU queue, one port, oldest-first select. An entry issues when rs1 (and, for stores, rs2) is ready; address and data arrive together at the SQ.
- Why: one issue port and one wakeup consumer, simple SQ valid logic (`av` means address and data).
- Cost: a store with late data delays its address to younger loads (they speculate and may be replayed); split STA/STD would let the address resolve early. Revisit with the M6 sweeps.
