# IP-RV-OOO – Trade-off Analysis

All numbers here are first-order estimates used to choose a starting point. They are **hypotheses to be measured** in M6/M8/M9, not results.

## 1. 2-wide vs 4-wide
| | 2-wide | 4-wide |
|---|---|---|
| PRF ports | 8R/4W (flop) | ≥16R/8W: area ∝ ports², read mux depth grows |
| Wakeup tag buses | 4 | 8 (comparators ×2 and per-entry load ×2) |
| Rename | 2 intra-group dependency checks | 6 (quadratic) |
| Fetch | 16 B block | 32 B / dual fetch, more fetch buffer and alignment |
| Bypass | 4 sources per operand | 8 |
| IPC gain on integer code | baseline | typically +20–30 % (limited by branches/memory) |
| Fit to sky130hd, 7 GB RAM PnR | feasible | unlikely to close timing or route |
**Decision (ADR-0010):** 2-wide is the implemented and measured configuration. `OOO4_EXT` is parameterised and validated by lint, unit tests and synthesis only. No IPC or PnR claims for 4-wide.

## 2. Unified vs distributed issue queues
* **Unified (one 32-entry queue):** best utilisation, simplest allocation; select must pick among 32 for every port, wakeup CAM is 32×2×tags. Worst for timing.
* **Distributed (INT 16 / MEM 12 / MULDIV 4):** each select tree is small (16:1 per ALU port), CAM load per queue is lower, but a queue can fill while others idle, so dispatch stalls on the full queue.
**Decision (ADR-0004):** distributed. Sizes are tuned in M6 using dispatch-stall counters.

## 3. Centralised vs distributed wakeup
* **Centralised:** one global broadcast to all queues' CAMs; long wires, all queues see all tags.
* **Distributed:** each queue snoops only the tag buses for the ports that can feed it, and the 1-cycle ALU→ALU loop is a local bypass.
Comparator count for INT queue: 16 entries × 2 sources × 4 tag buses = 128 7-bit comparators (~900 XOR bits) per queue, which is acceptable for 2-wide; the 4-wide count is 16×2×8 = 256 per queue.
**Decision:** broadcast tags to all queues (only 4 buses, so the wire cost is small), but the single-cycle loop is restricted to INT ALU ops; MUL/LOAD results wake with a registered tag one cycle later. Revisit if wakeup/select is the critical path (M8).

## 4. Branch prediction
| Option | Cost | Accuracy (typ.) | Verdict |
|---|---|---|---|
| Bimodal only | tiny | ~88–91 % | fallback |
| gshare | small | ~92–94 % | fine but aliasing |
| **Bimodal + TAGE-lite (3 tagged tables {5,15,44})** | medium | ~94–96 % | chosen |
| Full TAGE-SC-L / perceptron | large, multi-cycle | ≥96–97 % | out of scope for sky130 timing |
Predictor accesses are pipelined across F1/F2; the predictor is updated at commit, with speculative history repaired on mispredict (checkpointed GHR). Accuracy is measured in M6 on a benchmark set, and the bimodal-only variant is kept as a parameter for the ablation.

## 5. ROB and PRF sizes
* ROB 64 (2 banks): covers about 4× the L1D hit latency chain plus a DIV shadow. Larger ROBs improve IPC little without bigger queues; area and head/tail logic grow linearly.
* PRF 96 = 32 arch + 64 in-flight; with ROB 64 a free list of 64 can never run dry before the ROB fills, so the free-list-empty stall is impossible (invariant, assertion-checked).
* Flop PRF 96×64 b = 6144 flops. The 8R read mux dominates. An SRAM-based PRF is rejected (port count).
M6 sweeps ROB {32,48,64} and PRF {80,96} on the OOO2_SMALL/BASE models to confirm the knee.

## 5b. LSQ implementations
| Option | Pros | Cons |
|---|---|---|
| Unified LSQ | single age order | big CAM, mixed ports |
| **Split LQ/SQ (16/16), age-mask CAM** (chosen) | independent sizing; SQ CAM only on load issue; LQ CAM only on store address resolve | two structures |
| Hash-based / no-CAM (SVW/NoSQ-style) | scalable | complex re-execution machinery, hard to verify |
Partitioning of CAM work is described in doc 11 Q3. Memory dependence uses a PC-hashed wait table; violation recovery is a flush at commit (ADR-0009) first, and early recovery is a later optimisation.

## 6. Planned PPA optimisations (≥5, M8/M9)
1. Registered-tag wakeup for MUL/LOAD (removes them from the critical loop).
2. Partial-tag SQ compare (12-bit) with full verify.
3. ROB split into 2 banks with a registered head pointer.
4. Select-tree restructuring (priority-encode via one-hot age matrix vs position encoder).
5. Bypass-mux fanout reduction (duplicated PRF read ports for the critical operand).
6. Early branch-misprediction redirect (skip ROB) with registered target.
Each is compared against a recorded baseline in the SYN / PRE-LAYOUT / POST-LAYOUT tiers (never mixed).
