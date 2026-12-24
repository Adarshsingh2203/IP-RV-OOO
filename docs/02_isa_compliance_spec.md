# IP-RV-OOO – ISA Compliance Specification

## 1. Profile
**`RV64IMAC_Zicsr_Zifencei`, privilege levels M and U.** Spike reference invocation (verified in `scripts/m1_isa_check.sh`, report `reports/m1_isa_check.log`):

```
spike --isa=rv64imac_zicsr_zifencei --priv=mu --pmpregions=0 <elf>
```

Architectural parameters: XLEN=64, IALIGN=16, ILEN=32, little-endian, single hart (`mhartid` is an input), bare physical addressing (no translation), physical address width `PADDR_W` (default 40); accesses/fetches with address bits ≥ PADDR_W set raise access faults.
Reset `misa` = `0x8000_0000_0010_1105` (MXL=2; A, C, I, M, U) – matched against Spike.

## 2. Instruction support matrix
| Group | Instructions | Status | Execution site |
|---|---|---|---|
| RV64I integer | ADD/SUB/AND/OR/XOR/SLT/SLTU/SLL/SRL/SRA (+I forms), W forms, LUI, AUIPC | Full | INT ALU |
| Control | JAL, JALR, BEQ/BNE/BLT/BGE/BLTU/BGEU | Full | BRU (INT port 1) |
| Load/store | LB/LH/LW/LD/LBU/LHU/LWU, SB/SH/SW/SD | Full; **misaligned traps** (cause 4/6) – matches Spike default | MEM pipe + LSQ |
| M | MUL/MULH/MULHSU/MULHU/MULW, DIV/DIVU/REM/REMU, DIVW/DIVUW/REMW/REMUW | Full | MUL (3-cycle pipelined), DIV (iterative radix-2/4, early-out) |
| A | LR.W/D, SC.W/D, AMOSWAP/ADD/XOR/AND/OR/MIN/MAX/MINU/MAXU .W/.D | Full; aq/rl honoured conservatively (treated as full fence ordering) | MEM pipe, **non-speculative at ROB head** |
| C | All RV64C (C.LWSP … C.ADDI4SPN, C.J, C.JR, C.JALR, C.EBREAK, C.ADDIW, C.LD/C.SD …); RV64 encodings only (no C.JAL, no C.FLW/FSW etc.) | Full | Expanded to 32-bit in decode |
| Zicsr | CSRRW/S/C(+I) | Full; executed **at ROB head** (serialising) | CSR unit |
| Zifencei | FENCE.I | Full: drains SQ, invalidates L1I, flushes pipeline, refetch | Commit-time |
| System | ECALL, EBREAK, MRET, WFI, FENCE | Full (M/U semantics); FENCE = drain older stores + block younger loads | Commit-time |
| F/D/Q | all | **Not implemented → illegal instruction (cause 2)**; `mstatus.FS`=0 | – |
| S-mode, SRET, SFENCE.VMA, satp | all | **Not implemented → illegal instruction** (verified on Spike with `--priv=mu`: `csrr satp` traps) | – |
| Zba/Zbb/…, V, H | all | Not implemented (illegal) | – |
| Hints / reserved | HINT encodings execute as NOP; reserved/illegal encodings → illegal instruction with `mtval` = faulting instruction bits | Full | Decode |

## 3. Behavioural decisions (each is a compliance statement)
1. **Misaligned data access:** trap (load cause 4, store/AMO cause 6, `mtval`=effective address). No hardware split.
2. **Instruction fetch alignment:** IALIGN=16; a branch/jump target is always 2-byte aligned (JALR clears bit 0), so fetch-misaligned (cause 0) cannot occur.
3. **Memory model:** RVWMO subset – implementation is *stronger*: stores become globally visible in program order (single in-order store drain); loads may execute speculatively and out-of-order with other loads/older-unresolved stores and are checked for ordering violations. Single hart, so no inter-hart ordering exposure; LR/SC reservation is cleared by any commit-time store to the reservation granule, by MRET/exceptions/interrupts, and by SC.
4. **LR/SC forward progress:** constrained loop guarantee: after LR, the SC succeeds if no intervening exception/interrupt/store-to-granule occurs within 16 instructions (matches Spike always-succeed behaviour for single hart).
5. **I/O and AMO:** accesses to non-cacheable (PMA-I/O) regions and AMOs/LR/SC are executed only when they become the oldest instruction (no speculative side effects).
6. **Counters:** `mcycle`, `minstret` 64-bit; `cycle`, `instret`, `time` U-mode shadows gated by `mcounteren`; `time` is an input from the SoC timer.
7. **WFI:** commits as a stall until `(mip & mie) != 0` (independent of `mstatus.MIE`); U-mode WFI is legal only if `mstatus.TW=0` (TW implemented).
8. **Reset PC:** input `reset_vector_i`; M-mode at reset; `mstatus.MPP` reset to M, `mie`=0.
9. **Self-modifying code:** requires FENCE.I; there is no snooping of stores by the I-side.

## 4. Verification mapping (compliance evidence plan)
| Evidence | Tool | Milestone |
|---|---|---|
| riscv-tests rv64ui/um/ua/uc/mi (selected, built with riscv64-unknown-elf-gcc) | Spike + RTL lock-step | M2→M7 |
| Custom CSR/trap tests (exceptions per cause, interrupts, WFI, misaligned) | directed | M4/M5 |
| RVFI-style retire trace compared with Spike `--log-commits` | co-sim scoreboard | M2→ |
| Random instruction streams (generator in `verification/gen/`, restricted to the profile) | co-sim | M3→ |
| ISA-profile guard (`scripts/m1_isa_check.sh`) | Spike | **done in M1** |

## 5. Spike configuration deltas to be tracked
Spike's boot ROM jumps to 0x80000000 and has CLINT/HTIF devices at fixed addresses; the testbench memory map (`05_memory_hierarchy_spec.md` §5) mirrors them (`tohost/fromhost` via HTIF symbols, CLINT at 0x0200_0000, RAM at 0x8000_0000) so the same ELF runs on both.
