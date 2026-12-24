# IP-RV-OOO – Principal Engineer Review Questions

Status of each answer: **Design** = mechanism defined, to be proven by tests/formal; **Hypothesis** = to be measured.

## Q1. How is wakeup/select delay bounded as issue queue entries grow?
**Design.** Queues are distributed and small (16/12/4), so select is a 16:1 priority tree per port (4 gate levels) and a wakeup CAM compares against only 4 tag buses. Single-cycle wakeup/select is limited to INT ALU ops; MUL/LOAD wake with a registered tag. Select uses an age matrix with oldest-first priority. Scaling beyond 16 entries is by adding queues, not by enlarging them (ADR-0004). Measured in M8 as the critical-path ranking.

## Q2. How is livelock avoided under repeated memory-order violations?
**Design.** A 256-entry PC-hashed wait table makes a load wait for older stores after one violation. After 3 violations from the same PC, the load is marked `serialise` and executes at the ROB head, where it cannot be violated. A violation flushes at commit, so the oldest instruction always makes forward progress. Tested by a dedicated stress test in M5 (assertion: a bounded number of replays per instruction).

## Q3. How are store-queue CAM lookups partitioned?
**Design.** A load looks up the SQ in three steps: (1) an age mask selects only older stores; (2) a 12-bit partial address compare; (3) a full address and byte-mask check only on the partial hits, which select the youngest match. "Unknown older store address" is an OR-reduce over the valid-and-unresolved bits, not a compare. The LQ is searched only when a store address resolves, with the same age mask.

## Q4. How are physical register leaks prevented after branch recovery?
**Design.** The free list is a ring FIFO that is always full. Branch recovery sets `head←ckpt.head`, which returns every register allocated after the branch. Commit pushes the old mapping at `tail`. Pointer movement is the only operation, so there is no per-register bookkeeping to lose. Invariant I1–I5: free count + in-flight dests + 32 architectural = 96. This is checked by an assertion in simulation and by a formal property in M7, plus a test that checks the count returns to 64 when the machine is idle.

## Q5. How are exceptions preserved through speculative execution?
**Design.** Doc 07 §2: exceptions are tagged in the ROB entry and taken only at commit, so wrong-path exceptions are killed with the ROB entry. Stores never reach memory before commit.

## Q6. What is the actual IPC bottleneck?
**Hypothesis.** I expect branch misprediction recovery (about 7+ cycle penalty), the 16-entry INT queue when a long dependency chain sits behind a load miss, and a 2-MSHR L1D. This is unmeasured. M6 adds stall-reason counters (ROB full, IQ full, LQ/SQ full, fetch starved, flush bubbles) so the answer is a measurement.

## Q7. Which paths prevent timing closure?
**Hypothesis.** Ranked guess for sky130hd: (1) wakeup → select → PRF read → bypass → ALU loop, (2) 64-bit adder + branch compare + redirect, (3) 64-bit multiplier, (4) SQ CAM, (5) PRF read mux. The M8 SYN critical-path report replaces this ranking with data.
