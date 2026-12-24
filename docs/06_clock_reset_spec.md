# IP-RV-OOO – Clock and Reset Specification

## 1. Clocking
* **One clock domain** `clk_i` for the whole core (frontend, backend, LSU, CSR). No CDC inside the IP; asynchronous inputs (`irq_*`, `time_i`) must be synchronised by the SoC (2-flop) before entering the core – the core treats them as synchronous.
* Clock gating: the core does not instantiate clock gates in v1.0. `wfi_sleeping_o` informs the SoC; a standard-cell ICG wrapper (`iprv_clk_gate`, uses `sky130_fd_sc_hd__dlclkp`) is provided for PPA experiments and for the SoC, enabled by `~wfi_sleeping_o | irq_pending`. The enable must be derived from ungated signals.
* CTS target: single clock net, skew budget decided in M9 (initial constraint: 50 MHz target, 0.2 ns uncertainty, 0.1 ns transition budget; adjusted by measurement). Latch-based or multi-clock structures are not used.
* Hold timing is repaired by CTS/resizer in the ORFS flow.

## 2. Reset
* `rst_n_i`: active-low; **assertion may be asynchronous at SoC level, deassertion must be synchronous** to `clk_i` (SoC reset synchroniser). Inside the core, `rst_n_i` is used as a **synchronous reset** (sampled at posedge `clk_i`) – ADR-0012: avoids async-reset flop area (`dfrtp` vs `dfxtp` + AND) and removes recovery/removal checks, at the cost of requiring a running clock during reset (≥ 4 cycles).
* Reset duration: minimum 4 clock cycles asserted. No internal reset stretching except a 2-cycle internal pipeline of `rst_n` to ease fan-out (reset tree is buffered by the flow).
* **What is reset** (control state): PC, fetch buffer valid, predictor *valid* bits only (tables not cleared – predictions are only hints; BTB valid bits cleared), RAT = identity (x*i* → p*i*), ARAT = identity, free list = {p32..p95} with `head=0,tail=0`, PRF ready table = all ready for p0..p31 and cleared for others, ROB/IQ/LQ/SQ valid bits and pointers, checkpoints invalid, CSRs to reset values, MSHR/AXI state machines, L1 valid bits.
* **What is not reset** (data): PRF contents (p0 forced to 0 by logic), ROB payload, IQ payload, predictor counters, cache data/tag, queue data fields. Reading an unreset value is prevented by valid/ready bits and verified by X-propagation checks in simulation (random initial values with Verilator `--x-initial unique`).
* After reset: M-mode, `pc = reset_vector_i`, interrupts disabled (`mstatus.MIE=0`, `mie=0`), counters 0, `mcause` = 0.

## 3. Reset/power sequencing timeline
```
rst_n_i  ‾‾|_____________|‾‾‾‾‾‾‾‾‾‾‾  (>= 4 cycles low)
internal   rst_sync pipe (2 flops) -> all control flops cleared
fetch      first imem_req_valid_o the cycle after reset release +2
```
## 4. Verification of reset
Assertions: all valid bits 0 and RAT==ARAT==identity one cycle after reset; free-list count = 64; ROB empty; `imem_req_valid_o` low during reset; formal property “reset-state satisfies all invariants” (M7). Mid-run reset re-assertion test (random, from any state) in the regression.
