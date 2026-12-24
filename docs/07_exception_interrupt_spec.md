# IP-RV-OOO – Exception and Interrupt Specification

## 1. Exception causes (M and U modes)
| Cause | Name | Detected at | `mtval` | Notes |
|---|---|---|---|---|
| 0 | Instruction address misaligned | – | – | cannot occur (IALIGN=16) |
| 1 | Instruction access fault | F2 (imem_rsp_err / PMA) | faulting fetch address | tagged on the halfword in the fetch buffer |
| 2 | Illegal instruction | D1 / CSR at head | original instruction encoding (16-bit RVC zero-extended); to be confirmed against Spike in M2 | includes F/D, S-mode, reserved, U-mode CSR privilege violations, WFI with TW |
| 3 | Breakpoint | D1 (EBREAK/C.EBREAK) | pc | `mtval`=pc |
| 4 | Load address misaligned | AGU | effective address | traps (no HW misaligned) |
| 5 | Load access fault | AGU (PMA) / dmem_rsp_err | effective address | |
| 6 | Store/AMO address misaligned | AGU | effective address | |
| 7 | Store/AMO access fault | AGU (PMA) / dmem_rsp_err | effective address | PMA-based faults are detected at the AGU and are precise. A bus error on an already-committed store is imprecise by nature; v1.0 reports it as cause 7 at the next commit boundary (`mepc` = next instruction to commit, `mtval` = store address). This is a documented deviation and is tested in M5 |
| 8 | Environment call from U | D1 → commit | 0 | |
| 11 | Environment call from M | D1 → commit | 0 | |
Interrupts (`mcause[63]=1`): 3 machine software, 7 machine timer, 11 machine external. Priority (highest first): external (11), software (3), timer (7) – the standard order MEI > MSI > MTI.

## 2. Precise-exception mechanism (answers Q5)
1. **Detect → tag:** an exception is a *property of the uop*, written into the ROB entry (`exc_valid`, `exc_cause`, `exc_tval_info`) when detected; the uop completes (becomes `done`) without writing the register file. For a faulting load/store the LQ/SQ entries are marked faulted and never issue to the cache.
2. **Speculation:** younger uops continue; wrong-path faults die with the kill mask because their ROB entries are invalidated before reaching the head.
3. **Commit:** when an exception entry reaches the head, the commit stage (a) retires all older uops in the same cycle (commit width permitting) but not the faulting one, (b) writes `mepc` = pc of the faulting uop, `mcause`, `mtval` (from ROB info / AGU address stored in `tval` field), `mstatus` {MPIE←MIE, MIE←0, MPP←priv}, (c) flushes the machine (§3), (d) redirects to `mtvec` (direct or vectored for interrupts).
4. **Stores** younger than the faulting uop have not reached memory (stores only drain after commit) – the SQ is cleared down to the committed boundary. Loads have no architectural side effect except I/O loads (executed only at head, so never younger than a fault).
5. **Precise state check:** at every trap the RVFI trace shows `rvfi_trap=1` for the faulting insn and no register/memory update; the Spike compare verifies `mepc/mcause/mtval/mstatus`.

## 3. Pipeline flush at trap / xRET / FENCE.I / replay
`flush_all` clears: fetch buffer, in-flight imem requests (epoch++), decode/rename regs, IQs, ROB (tail←head), LQ/SQ (uncommitted entries), checkpoints, MSHR *load* targets (stores already committed continue), predictor speculative history (GHR←committed GHR), RAS (←committed top). `Spec RAT←ARAT`, free-list `head←tail`. Redirect target is registered (1 cycle) → restart penalty ≈ 10 cycles (measured in M4).

## 4. Interrupts
* **Pending/enable:** `mip` = {MSIP,MTIP,MEIP} from pins (read-only bits); an interrupt is *taken* if `mstatus.MIE=1` (always in U-mode) and `(mip & mie)` non-zero; selects the highest priority.
* **Where taken:** at the commit stage, when the ROB head is a normal valid uop (not mid-exception): the interrupt pre-empts that uop (`mepc`=its pc), in the same cycle it would otherwise commit. If a store is being drained, it completes (already committed).
* Interrupts are *not* taken on speculative instructions, avoiding wrong-path `mepc`. A pending interrupt does not require draining the pipeline beyond flush.
* **Latency bound:** ≤ (ROB-drain-time of the oldest instruction) + flush penalty. The oldest instruction may be a long-latency DIV (≤ 34 cycles) or a cache miss; interrupts are not taken until it commits, except WFI which exits immediately. Worst-case latency documented, not hidden.
* Vectored mode: `pc = BASE + 4·cause` for interrupts when `mtvec.MODE=1`.

## 5. WFI
* WFI is a serialising uop executed at the head: fetch/dispatch stall, pipeline drained of older stores (SQ empty), `wfi_sleeping_o=1`.
* Wake condition: `(mip & mie) != 0` **regardless of `MIE`**. If `MIE=1` the interrupt is then taken with `mepc` = pc of WFI+4 (the instruction after WFI, matching Spike/standard); otherwise execution resumes at WFI+4.
* U-mode WFI with `mstatus.TW=1` → illegal instruction (cause 2).

## 6. MRET
Serialising, executes at the head: `pc ← mepc`, `MIE←MPIE`, `MPIE←1`, `priv←MPP`, `MPP←U` (the least-privileged supported mode). Flushes the machine.

## 7. Nested exceptions and double faults
An exception inside a handler is handled normally (`mepc`/`mcause` overwritten; software is responsible for saving). There is no special double-fault state.

## 8. Test plan (M4/M5/M7)
Directed: each cause from M and U mode, vectored/direct mtvec, interrupt during DIV/miss/branch shadow/store-drain, interrupt between LR/SC, WFI wake with MIE=0 and =1, MRET privilege drop, exception during wrong path (must not appear), exception on the same cycle as a mispredict, back-to-back traps. Random: interrupts injected by the testbench at random cycles compared with Spike by **cycle-less equivalence** (Spike is stepped to the same retired-instruction boundary; interrupt cause and `mepc` must match).
