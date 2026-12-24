# IP-RV-OOO – Microarchitecture Specification (`OOO2_BASE`)

Notation: `W` = DECODE_W = 2 unless noted. All structures are parameterised; 4-wide changes are called out in §13.

## 1. Block diagram

```mermaid
flowchart LR
  subgraph FE[Frontend]
    PCG[PC Gen] --> BTB[BTB]
    PCG --> BP[Bimodal + TAGE-lite]
    PCG --> RAS[RAS]
    PCG --> IF[I-fetch req]
    IF --> FB[Fetch Buffer 16 halfword-slots]
    FB --> AL[Align + RVC expand + Decode x2]
  end
  AL --> REN[Rename: RAT, FreeList, Checkpoints]
  REN --> DISP[Dispatch]
  DISP --> ROB[(ROB 64)]
  DISP --> IQI[INT IQ 16]
  DISP --> IQM[MEM IQ 12]
  DISP --> IQD[MULDIV IQ 4]
  DISP --> LSQ[(LQ 16 / SQ 16)]
  IQI --> ALU0[ALU0]
  IQI --> ALU1[ALU1 + BRU]
  IQM --> AGU[AGU]
  IQD --> MUL[MUL 3c]
  IQD --> DIV[DIV iter]
  PRF[(PRF 96x64, 8R/4W)] --> ALU0 & ALU1 & AGU & MUL
  ALU0 & ALU1 & MUL & DIV -->|result bus| WB((Writeback / CDB x4))
  AGU --> LSU[LSU pipe: LQ/SQ CAM, forward]
  LSU <--> DC[L1D if / MSHR]
  LSU --> WB
  WB --> PRF
  WB --> IQI & IQM & IQD
  ALU1 -->|mispredict| REC[Recovery ctrl]
  REC --> REN & FE & ROB
  ROB --> COM[Commit 2/cycle: ARAT, free, CSR, traps]
  COM --> CSR[CSR + Trap unit]
  COM -->|store commit| LSQ
  CSR -->|redirect/flush| FE
```

## 2. Pipelines

### 2.1 Integer pipeline (single-cycle ops)
```
 F0   F1   F2   D0   D1   R    DS   |  IS   RR   EX   WB   | CM
 PC   Imem Pre- Align Dec  Ren- Disp-|  Sel  PRF  ALU  Bcast| ROB-head
 gen  req  dec  RVC   ode  ame  atch |  +wk  read      +PRF  commit
```
* F0: PC select (redirect > BTB/bimodal next-PC > sequential), BTB+bimodal lookup (same cycle).
* F1: I-side request issued; response returns F2 (fixed 1-cycle I-side latency in the core's view; L1I misses stall via valid/ready).
* F2: predecode (find instruction boundaries, CTI detection), TAGE-lite late-predict check (override costs 1 bubble), write fetch buffer.
* D0: align up to 2 instrs from the fetch buffer, expand RVC → 32-bit; D1: full decode to uop.
* R: rename 2 uops (intra-group RAW/WAW bypass), allocate checkpoint for branches, take 2 free list entries.
* DS: allocate ROB entries (consecutive), LQ/SQ entries, insert into IQs (sources' ready bits from PRF ready table + same-cycle CDB wakeups).
* IS (issue): select oldest-ready; **1-cycle wakeup loop**: tag broadcast at select drives wakeup of dependents so single-cycle ALU ops issue back-to-back.
* RR: PRF read (8 read ports); bypass mux from result buses (EX→RR bypass for back-to-back).
* EX → WB: result written to PRF and broadcast on CDB.

### 2.2 Load pipeline
```
 IS  RR  AG   M1       M2       WB
 sel PRF AGU  Dtag/    Data +   write/
          +LSQ  SQ-CAM  align/   bcast
          insert (partial)  fwd-select
```
Load-to-use = 4 cycles best case without speculative wakeup (ADR-0008 enables speculative load wakeup as an M6 optimisation, with replay on miss).
Store: single MEM uop (address + data read together at RR); at AG, address/data written into SQ; the store checks LQ for ordering violations (§8.4). Data leaves SQ only after commit.

### 2.3 Multi-cycle
MUL: 3-cycle pipelined, no stall of port. DIV: iterative (≤ 34 cycles, early-out on small operands), occupies the MULDIV port's divider; result arbitration on CDB with fixed priority (MUL/DIV lowest, gets slot when free; DIV result may stall 1 cycle).

### 2.4 Mispredict timeline (target ≤ 7 cycles)
`EX(branch resolves) → REC: kill mask + restore checkpoint (cycle +1) → F0 new PC (+1) → F1 → F2 → D0 → D1 → R → DS`. Count to dispatch of first correct-path uop = 8 stages after resolve; with F2/D0 merged by the fetch-buffer bypass option the penalty is 7. Real value is measured in M4/M6.

## 3. Frontend

> **M4 as-built (differs from the targets below; see ADR-0016–0018 and `reports/m4_review.md`):** prediction is done at the decode-queue push, not in F0/F1. Direction = bimodal 1K×2b + TAGE-lite T1 (128 entries, 8-bit history) and T2 (128 entries, 16-bit history); BTB 16 entries direct-mapped, JALR targets only (JAL/branch targets come from predecode pc+imm); RAS 8 entries with pointer-only repair; GH = 16. Checkpoints: NCK = 4, one per conditional branch/JALR, a branch ends its dispatch group; recovery is a one-cycle RAT/free-list-head restore with ROB-age squash (no `br_mask`). Training: one port, at commit. Measured on `spec_loops_calls`: 1524 mispredicts / 9437 branches (16%) at lat 0.

### 3.1 PC generation and prediction
* Fetch block = FETCH_BYTES-aligned (16 B). One prediction per block per cycle: first predicted-taken CTI in the block wins.
* **BTB** (256 entries, 2-way, indexed by block address): `{tag[10], slot[3] (halfword offset of CTI), type[3]: cond/jal/call/ret/jalr/none, target_low[24]}`; upper target bits taken from the fetch PC (entries whose target differs in upper bits are not allocated and fall back to decode-time redirect). Allocated at branch resolve (EX).
* **Direction:** level-1 = bimodal (1K×2b, in F0). Level-2 = **TAGE-lite**: 3 tagged tables (128 entries each, tag 8b, 3b counter, 1b useful), geometric history lengths {5,15,44}, folded-history, provider/alt-provider selection, allocate-on-mispredict. Evaluated in F1/F2; disagreement with level-1 redirects F0 with 1-bubble. Updates are performed **at commit in program order** (never speculatively), history register is speculative with per-checkpoint restore.
* **RAS:** 16 entries; speculative push/pop at predecode; per-checkpoint saved {top-of-stack index, top value} (repair scheme that fixes the common wrong-path pop/push corruption).
* **Predecode redirect:** F2 detects JAL targets/BTB-miss unconditional jumps and redirects (1–2 bubbles) so BTB misses on direct jumps are cheap.

### 3.2 Fetch buffer
16-halfword circular buffer decoupling fetch and decode; stores `{halfword, pc[low], predecode flags, pred info}`; supports up to 2 uops/cycle extraction across 16-B boundaries and instructions straddling blocks. Flush on redirect.

### 3.3 Fetch faults
Instruction access fault (cause 1) is tagged to the faulting halfword in the fetch buffer and becomes an exception uop that is only *taken* at commit (preserved through speculation, Q5).

## 4. Decode
Produces a uop: `{pc, op class, rd/rs1/rs2 arch, imm, alu op, fu type, is_load/store/amo/csr/fence/branch/..., rvc flag, exception code+valid, serialise flag}`. Illegal/unsupported encodings (F/D, S-mode, reserved) produce an *exception uop* (no rename side effects, dest not allocated). `serialise` marks CSR/FENCE/FENCE.I/ECALL/EBREAK/MRET/WFI/AMO/LR/SC/I-O loads: they dispatch normally but only *execute* when they are the oldest instruction.

## 5. Rename and dispatch

### 5.1 Structures
| Structure | Size | Notes |
|---|---|---|
| Spec RAT | 32 × 7 b, 4 read / 2 write | x0 hard-wired to PRF[0] (always 0, always ready) |
| Arch RAT (ARAT) | 32 × 7 b | Updated at commit (2/cycle); used for exception/interrupt recovery |
| PRF ready table | 96 × 1 b | set by CDB, cleared at allocation |
| Free list | ring FIFO, depth **64** (=96−32) | see §5.2 |
| Checkpoints | 8 | each: RAT copy (224 b), free-list head ptr (6 b), RAS {ptr,val}, GHR, load/store queue tails, branch mask bit |
| Branch mask | 8-bit per uop | bit *i* set ⇢ uop is control-dependent on checkpoint *i* |

### 5.2 Free list and leak-proof recovery (answers Q4)
Ring buffer of 64 slots, always completely populated; `head` = next slot to allocate, `tail` = next slot to receive a freed register.
* Allocation pops `head++` (up to 2/cycle).
* At commit of a dest-writing uop, the **old** destination mapping (`stale_pdst`, stored in the ROB) is pushed at `tail++` – the same cycle the uop's new `pdst` becomes architectural. Thus **`tail` advances once per committed dest-writer, and the ring size equals (PRF−32)**, so `free_count = tail − head (mod 64, with extra wrap bit)`.
* **Branch recovery:** `head ← checkpoint.head`. Registers popped after the branch return to the free region automatically; no walk.
* **Exception/interrupt/full flush:** every speculative allocation is undone by `head ← tail`. Reason: `tail` has been advanced exactly once for each committed dest-writer, and `head` was advanced once for every allocation (committed or not), so the ring slots in `[tail, head)` are precisely the registers allocated by uncommitted uops – moving `head` back to `tail` returns them all. `Spec RAT ← ARAT`, all checkpoints invalidated.
* Invariants (asserted, formally checked in M7): (I1) every physical register is in exactly one of {ARAT, in-flight pdst, free ring}; (I2) `head−tail` distance ≤ 64; (I3) x0 never freed/allocated; (I4) a physical register is freed exactly once (at commit of its overwriter); (I5) after recovery the free count equals `64 − #in-flight-dest-writers older than the recovery point`.

### 5.3 Dispatch
Allocates in a single cycle (all-or-nothing per group, with the older uop allowed to proceed alone if the younger lacks resources): ROB slot(s), IQ slot(s), LQ/SQ slot(s) (allocated in program order = age), checkpoint (branches/JALR). Stall reasons are counted by perf counters (ROB, IQ, LQ, SQ, checkpoint, free-list).

## 6. Reorder buffer
64 entries, 2 banks (even/odd) so 2-wide allocate/commit use single-port RAM-like banks. Entry: `{pc[PADDR_W], pdst, stale_pdst, rd, uop-class flags, exception valid/cause/tval-info, done, br info (taken, target, mispredict), is_store/load idx, serialise}` (pc may be reduced to offset-from-block-base in an area optimisation).
* Pointers: `head`, `tail`, `count` with wrap bit; `ROB idx` doubles as age tag (age compare = wrap-aware subtraction).
* Commit: up to 2 consecutive `done` entries from `head`, stopping at the first exception, mispredict-to-be-resolved, or serialising uop that needs commit-time action. Exception entries are never retired as normal; they trigger the trap unit (§9).
* Invariants: (R1) `head ≤ tail` cyclically and `count = tail−head`; (R2) entries ≥ tail and < head hold no live state; (R3) younger than the oldest exception never commits; (R4) at most one trap per cycle, from the oldest faulting uop.

## 7. Issue, wakeup and select

### 7.1 Organisation: distributed issue queues (ADR-0004)
| Queue | Size | Select width | Ports served |
|---|---|---|---|
| IQ_INT | 16 | 2 (oldest-first, with a per-port eligibility: BRU only on port 1) | ALU0, ALU1/BRU |
| IQ_MEM | 12 | 1 (oldest-first) | AGU |
| IQ_MD | 4 | 1 | MUL/DIV |

Entry: `{valid, uop, pdst, psrc1/2, rdy1/2, rob_idx, br_mask, age matrix row}`. Age: ROB-index-based comparators or per-queue age matrix (matrix chosen for IQ_INT: 16×16 bits; compare ROB idx for others).

### 7.2 Wakeup
Tag broadcast on **4 result tags/cycle** (ALU0, ALU1, MEM/load, MUL/DIV). Per entry 2 sources × 4 tags × 7-bit comparators. Single-cycle ops broadcast their tag at *select* (not at writeback) so the dependent can be selected next cycle (speculative-free for ALU ops). Load tags are broadcast at data-return (non-speculative baseline). Wakeup fan-out/critical-path scaling is in `09_tradeoff_analysis.md` §3 (answers Q1: delay is bounded by keeping IQ_INT at 16 entries and splitting queues; scaling beyond 24 entries requires banked/partitioned wakeup – out of scope).

### 7.3 Select
Oldest-first using age matrix: request vector ∧ ready → per-port priority by age (2 ports: first select picks the oldest, second the oldest among the remaining). Kill/br_mask clears entries the same cycle a mispredict is signalled.

### 7.4 Register file and bypass
PRF 96×64, 8R/4W built from flops (ADR-0007: no latch/macro for first release). Reads in RR; bypass network = 4 result buses → 8 operand muxes (priority: EX result buses, then PRF). Writeback port arbitration is static (one port per FU class), no conflicts except MUL/DIV sharing (resolved by DIV stall).

## 8. Load/store unit

### 8.1 Queues
* LQ (16) and SQ (16): circular, allocated at dispatch in program order, deallocated: LQ at commit of the load, SQ after the committed store has been written to the D-interface (ack).
* Each LQ entry: `{valid, rob_idx, sq_tail_snapshot (the SQ age boundary), addr, size, executed, forwarded-from, state, mdp-wait}`. Each SQ entry: `{valid, rob_idx, addr_valid, addr, size, data_valid, data, committed, sent}`.
* Age: LQ/SQ indices with wrap bits; a load records `sq_tail` at dispatch = the set of *older* stores; age-mask = those SQ entries between `sq_head` and the snapshot.

### 8.2 Load execution
1. AGU computes address; checks PMA (cacheable vs I/O), alignment, access fault; faults are recorded in the ROB (not raised) and the load completes with an exception flag.
2. M1: **SQ CAM** against older stores (age-masked) using a 12-bit partial address compare + doubleword match; in parallel the L1D tag/data array is accessed.
3. M2: full-address verify (only on partial hits); select result: *full forward* (store covers all load bytes, byte-wise merge across multiple older stores is **not** supported: a load that partially overlaps one store, or needs bytes from two stores, is *replayed* until the store drains) / L1D hit / miss (→ MSHR, load waits, response tagged by LQ idx, wakes later).
4. Older store with **unknown address**: baseline = *predict independent* (speculate) unless the load's PC is marked by the memory dependence predictor (§8.5), in which case the load waits until all older store addresses are known.

### 8.3 Stores
Store address/data written to SQ at AG. At commit the store is marked `committed`; the SQ drains committed stores **in order** to the D-interface (1/cycle, 8 B max; write responses tracked); a committed store that has not yet drained still forwards to younger loads (it is in the SQ). Stores never write memory speculatively.

### 8.4 Memory-ordering violation detection and replay
When a store's address becomes known (at AG), it CAMs the LQ for **younger loads that have already executed** and overlap the store's bytes without having been forwarded *from this store or a younger store*. A hit marks the **oldest violating load** in the ROB (`replay` flag). **v1.0 recovery = replay at commit:** when that load reaches the ROB head it is treated like a precise, exception-less trap – full machine flush (§9 mechanism: `Spec RAT←ARAT`, `head←tail`, queues cleared) and refetch at the load's own PC (ADR-0009). Younger instructions that executed in the meantime are simply discarded. Early recovery (restore the nearest older checkpoint at detection time) is an M6 optimisation. No external invalidation snooping exists (single hart, no coherence).

### 8.5 Memory dependence prediction and livelock freedom (answers Q2)
* 256-entry PC-hashed 2-bit **wait table**: a violation sets the saturating counter for the load PC; loads with counter ≥ 1 wait for all older store addresses. Counters decay (reset all every 2¹⁶ cycles).
* **Serialisation escalation:** a per-ROB-head "replay count" – if the same load PC causes a violation 3 times in a row, the load is flagged `serialise` (executes only at ROB head, when no older store can be unresolved) and thus **cannot violate again**; this guarantees forward progress.
* The oldest instruction always has priority in IQ select and its LQ/SQ/ROB entries are already allocated, so it cannot be starved by younger instructions.

### 8.6 Fences, AMO, I/O
FENCE: dispatches as serialising; at head it waits for SQ to drain (`sq_count==0`), younger loads can't execute until it commits (dispatch stall of younger loads until FENCE completes: simple). AMO/LR/SC and I/O loads execute at head via a dedicated non-speculative path that uses the SQ-drained condition, then a single D-interface request.

## 9. Retirement, exceptions and interrupts (summary; details in doc 07)
* Exceptions are **tagged in the ROB entry** at detection time (decode, fetch, AGU, CSR) and not acted upon until the entry reaches the head. Wrong-path exceptions are discarded by mispredict kill before commit (Q5).
* On trap: commit stops at the faulting uop (older uops already retired), writes `mepc/mcause/mtval/mstatus`, flushes the entire machine (`Spec RAT←ARAT`, free-list `head←tail`, queues cleared, fetch redirect to `mtvec`).
* Interrupts are sampled at the commit boundary and injected on the *next uop to commit* (precise: `mepc` = its PC).
* CSR instructions execute at head, read old value, write at commit; side effects (e.g., `mstatus`, `mie`) that change interrupt masks take effect after the instruction commits and trigger a pipeline flush when they can change fetch behaviour (e.g., `mtvec`, `FENCE.I`).

## 10. Misprediction / recovery controller
Inputs: branch resolve (from BRU), ordering violation, trap/mret/fence.i. Priority: trap (commit) > ordering violation (commit-time flush) > branch mispredict (oldest first). For mispredict: broadcast `kill_mask` (one bit per checkpoint) – IQs, pipeline registers, ROB entries, LQ/SQ entries with matching `br_mask` bit are invalidated; ROB tail ← the branch's ROB idx+1; SQ/LQ tails ← checkpoint snapshots; Spec RAT, free-list head, RAS, GHR ← checkpoint; frontend flushed and redirected. Younger checkpoints are freed. Writebacks from killed uops in flight in FU pipelines are dropped using the broadcast mask carried in the pipeline (prevents a stale write corrupting a re-allocated physical register – see §5 invariant I4).

## 11. Performance counters (observability required for PPA/IPC study)
`mcycle, minstret` plus `hpmcounter3..` implemented as: branches, mispredicts, ROB-full, IQ-full(int/mem/md), LQ/SQ-full, free-list-empty, checkpoint-full, ordering-violations, store-forward hits, L1D miss, fetch-bubbles. Also exposed on a debug port for the testbench.

## 12. Retire trace (verification interface)
RVFI-style 2-channel port (doc 04 §6): `{valid, order, insn, pc_rdata, pc_wdata, rd_addr, rd_wdata, mem_addr, mem_rmask, mem_wmask, mem_rdata, mem_wdata, trap, intr, mode}`; compared with Spike commit log by the C++ scoreboard.

## 13. 4-wide extension notes (what actually changes)
DECODE/RENAME/DISPATCH/COMMIT_W=4: RAT 8R/4W, intra-group dependency check O(W²) (6 compares/dest), free list 4 pop/4 push, ROB 4 banks, IQ insert ports ×2, issue ports 4 INT + 2 MEM + 1 MD (PRF 14R/7W – the real scaling cliff), CDB 7 tags (wakeup comparators ×1.75 per entry), fetch width 32 B, 2 predictions/cycle or a 2-taken-branch limit. The 4-wide configuration is supported by parameters and *tested at unit level + synthesis only*; the full-core IPC/PnR result is for `OOO2_*` (ADR-0010).

## M5 as-built note
8+8 LQ/SQ; fused STA/STD AGU queue (8); stores written at ROB head (ADR-0020); replay at head with structural livelock freedom (ADR-0019, no 3-strike serialise); 16-entry wait table (not 256). See reports/m5_review.md.
