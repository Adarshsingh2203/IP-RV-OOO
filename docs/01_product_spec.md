# IP-RV-OOO – Product Specification (v1.0-draft, M1)

## 1. Product summary
IP-RV-OOO is a synthesizable, parameterised, out-of-order, speculative, in-order-retire RV64 core targeting open-source ASIC flows (Yosys/OpenROAD/ORFS, sky130hd primary). The baseline configuration is **2-wide** with structures parameterised for a **4-wide** extension.

## 2. Goals and non-goals
| | Goal | Non-goal (v1.0) |
|---|---|---|
| ISA | RV64IMAC + Zicsr + Zifencei, M and U modes (profile fixed in `02_isa_compliance_spec.md`) | F/D/Q (FPU), V, B, H, S-mode, Sv39 MMU, PMP, debug module, SMP/coherence |
| Microarch | OoO, speculative, precise exceptions/interrupts, in-order commit | SMT, vector, wide-issue >4 |
| Memory | Separate I/D interfaces, tagged non-blocking D-side, L2-facing AXI4 master | Hardware coherence, multi-level TLBs |
| Verification | Spike lock-step co-sim, formal properties, random + directed + stress | UVM execution (no UVM simulator; see ADR-0003) |
| Physical | Reproducible Yosys/ORFS flow, measured SYN / PRE-LAYOUT / POST-LAYOUT PPA | Tape-out claims, multi-corner signoff |

**Deviation record (honest scope decision):** the M0 plan mentioned M/S/U modes. S-mode without an MMU is not useful to software, and Sv39 (TLBs, page-table walker, SFENCE.VMA, A/D handling) would roughly double verification scope without informing the OoO microarchitecture. v1.0 is therefore **M+U only, bare physical addressing**; S-mode + Sv39 is a recorded v1.1 extension (ADR-0006). FPU is likewise excluded (ADR-0006); `mstatus.FS` is hardwired 0 and all F/D opcodes raise illegal-instruction.

## 3. Configurations
All values are RTL parameters in `iprv_pkg` (created in M2).

| Parameter | `OOO2_BASE` (default) | `OOO2_SMALL` (PnR-friendly, 7 GB host) | `OOO4_EXT` (extension study) |
|---|---|---|---|
| XLEN / PADDR_W | 64 / 40 | 64 / 32 | 64 / 40 |
| FETCH_BYTES (I-side width) | 16 | 16 | 32 |
| DECODE_W = RENAME_W = DISPATCH_W = COMMIT_W | 2 | 2 | 4 |
| Issue ports | 2 INT (1 with BRU), 1 MEM, 1 MUL/DIV | same | 4 INT, 2 MEM, 1 MUL/DIV |
| ROB entries (banked by DISPATCH_W) | 64 | 32 | 128 |
| Physical regs (unified INT PRF) | 96 | 64 | 160 |
| Branch checkpoints | 8 | 4 | 12 |
| IQ: INT / MEM / MULDIV | 16 / 12 / 4 | 8 / 8 / 2 | 32 / 16 / 4 |
| LQ / SQ | 16 / 16 | 8 / 8 | 32 / 24 |
| BTB | 256 entry, 2-way | 64 entry | 512 entry |
| Direction predictor | bimodal 1K + TAGE-lite 3 tables | bimodal 512 | bimodal 2K + 4 tables |
| RAS | 16 | 8 | 32 |
| L1I / L1D | 8 KB 2-way, 32 B line / 8 KB 2-way, 2 MSHR | 2 KB / 2 KB | 16 KB / 16 KB, 4 MSHR |

Sizing rule: free-list depth = PRF − 32 must be a power of two (64 for BASE); ADR-0005 explains why.

## 4. Quantified targets (to be *validated*, not assumed)
| Metric | Target | Validated at |
|---|---|---|
| Correctness | 100 % Spike lock-step match on directed + riscv-tests + ≥10⁷ random instr | M7 |
| IPC (CoreMark-class kernel, ideal memory) | ≥ 1.4 (in-order M2 baseline expected ≈ 0.7) | M6 |
| Branch mispredict rate (loop/branch-heavy kernels) | < 6 % with TAGE-lite | M6 |
| Frequency, sky130hd TT, post-route | goal 50 MHz; decided from measured critical path (Q7) | M8/M9 |
| Area, sky130hd, `OOO2_SMALL` | measured; no a-priori claim | M9 |
| Mispredict penalty (fetch redirect → first correct uop at dispatch) | ≤ 7 cycles | M4 |

## 5. Deliverable map
| Document | File |
|---|---|
| ISA compliance | `02_isa_compliance_spec.md` |
| Microarchitecture, pipelines, block diagrams | `03_microarchitecture_spec.md` |
| Interfaces | `04_interface_spec.md` |
| Memory hierarchy | `05_memory_hierarchy_spec.md` |
| Clock/reset | `06_clock_reset_spec.md` |
| Exceptions & interrupts | `07_exception_interrupt_spec.md` |
| CSR / register map | `08_register_map.md` |
| Trade-off analysis | `09_tradeoff_analysis.md` |
| Milestones & acceptance | `10_milestones_acceptance.md` |
| Principal-engineer review answers | `11_design_review_qa.md` |
| Coding & lint standard | `12_coding_standard.md` |
| ADRs | `adr/` |
