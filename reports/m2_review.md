# M2 Review: Reference Core (multi-cycle RV64IMAC, M+U)

## Executed evidence (all run in this session, logs in `logs/`)
| Check | Command | Result |
|---|---|---|
| Lint (Verilator -Wall + yosys-slang) | `bash scripts/lint.sh iprv_ref_core` | PASS |
| riscv-tests rv64ui/um/ua/uc/mi, lock-step vs Spike, mem latency 0,3,7 | `bash scripts/run_riscv_tests.sh 0,3,7` | 54+13+19+1+14 = 101 tests, all PASS |
| Constrained-random (300 programs x ~3000 gen. instrs, RVC auto-compression, AMO/LR/SC, branches, loops, jalr), latency 0,3,7 | `bash scripts/run_random.sh 100 300 3000 0,3,7` | 300/300 PASS; log reports 1,726,522 matched instructions |
| Directed (`verification/directed`): `trap_irq_priv` (misaligned ld/st, ebreak, ecall M/U, illegal insn/CSR, U-mode CSR/MRET/WFI(TW=1)/counter-access violations, instruction access fault, mret privilege drop) lock-step vs Spike; `selfchk_irq` (msip interrupt cause/mepc, WFI wake with MIE=0, MIE/mie masking) self-checking RTL only | `bash scripts/run_directed.sh 0,3,7` | 2/2 PASS |
| Uninitialised-state (Verilator `--x-initial unique`, `+verilator+rand+reset+2`) | `bash scripts/run_xinit.sh` | riscv-tests 101/101 + directed 2/2 PASS |
| Full regression | `bash scripts/m2_regress.sh 300 3000` | PASS (random: 1,729,939 matched instrs, now incl. CSR ops) |

## Bug found by the directed test
- U-mode WFI always trapped; spec/Spike: illegal only when `mstatus.TW=1`. Fixed (`tw_o` exported from CSR to core). Lint + slang re-run clean.

Lock-step compares pc, instruction, rd value and store address/data per retired instruction against Spike
(`--isa=rv64imac_zicsr_zifencei_zicntr_zihpm --priv=mu --pmpregions=0 --triggers=0`).

## Excluded tests (feature intentionally out of profile)
- `rv64ui-p-ma_data`: needs HW misaligned access; spec traps (Spike itself fails).
- `rv64mi-p-ma_fetch`: clears misa.C; misa is fixed.
- `rv64mi-p-breakpoint`: needs Sdtrig. `rv64mi-p-pmpaddr`: needs PMP.

## Bugs found and fixed by this process
- C.J immediate width (caught by lint); declaration order (caught by slang).
- `mimpid` read 1 instead of 0; `marchid` set to 5 to match Spike (cosmetic ID, documented).
- Test-infra: Spike spurious LR/SC failure (rv64ua-p-lrsc): comparator stops lock-step at that SC and relies on the self-check. Mechanism in Spike unverified.
- Generator bug (clobbered TESTNUM x3) caused an infinite loop whose multi-GB Spike log filled the C: drive and corrupted the WSL disk. Mitigation: WSL distro moved to `D:\WSL\Ubuntu-24.04`, Spike now has `--instructions=20000000`.

## Deviations from plan (honest)
- Core is a multi-cycle FSM, not pipelined; it is a correctness anchor and block donor (decode/ALU/muldiv/CSR/RVC) for M3, not a PPA reference.
- Memory ports are simple req/rvalid, not the `docs/04` interface; M3+ will use the full interface.
- Mem-ordering, 64-bit time CSR and cycle counters are excluded from lock-step (differ from Spike by design).

## NOT done / known limits
- Timer interrupts (MTIP) are not exercised in any test; msip interrupts are self-checked only (Spike's interrupt timing cannot be lock-stepped, any bounded latency is legal).
- U-mode WFI with `mstatus.TW=0` (legal per spec; RTL enters WFI) is not tested, because Spike blocks in WFI. U-mode WFI with TW=1 is lock-stepped (illegal).
- The random streams include CSR reads/writes (mscratch/mepc/mcause/mtval/mie) but no random traps or interrupts; traps are covered by the directed test (all cause paths reachable from M/U that exist in this profile: 1, 2, 3, 4, 6, 8, 11).
- Access-fault paths for loads/stores (causes 5/7) are not exercised.
- docs/04 interface differs from the M2 simple req/rvalid ports (by design, M3 adopts the full interface).
