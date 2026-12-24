# IP-RV-OOO – CSR and Register Map

## 1. Implemented CSRs (M/U)
Access rules: M-mode only unless noted; U-mode access to M CSRs (or writes to read-only) → illegal instruction. WARL = writes of illegal values keep legal values; `RO0` reads as zero.

| Addr | Name | Access | Reset | Description |
|---|---|---|---|---|
| 0x300 | mstatus | MRW | 0x0000_0000_0000_1800 (MPP=M) | fields below |
| 0x301 | misa | MRW (WARL, writes ignored) | 0x8000_0000_0010_1105 | MXL=2, A,C,I,M,U (**C cannot be disabled in v1.0**) |
| 0x304 | mie | MRW | 0 | MSIE[3], MTIE[7], MEIE[11] |
| 0x305 | mtvec | MRW (WARL) | 0 | BASE[63:2], MODE[0] ∈ {0 direct, 1 vectored}; bit 1 hardwired 0 (as Spike; M2-verified) |
| 0x306 | mcounteren | MRW | 0 | CY[0], TM[1], IR[2] gate U-mode `cycle/time/instret` |
| 0x320 | mcountinhibit | MRW | 0 | CY[0], IR[2] stop counters |
| 0x340 | mscratch | MRW | 0 | |
| 0x341 | mepc | MRW (bit 0 RO0) | – | WARL: bit0=0 (IALIGN=16) |
| 0x342 | mcause | MRW | 0 | Interrupt[63], code[5:0] WLRL |
| 0x343 | mtval | MRW | 0 | |
| 0x344 | mip | MRO (all bits from pins) | 0 | MSIP[3], MTIP[7], MEIP[11] (read-only; M-mode cannot clear) |
| 0xB00 | mcycle | MRW | 0 | |
| 0xB02 | minstret | MRW | 0 | counts committed instructions; the instruction that writes it does not increment on the write cycle |
| 0xB03–0xB0A | mhpmcounter3–10 | MRW | 0 | event counters per doc 03 §11 (8 implemented) |
| 0x323–0x32A | mhpmevent3–10 | MRW | 0 | event selector (implementation-defined encodings) |
| 0xC00 / 0xC01 / 0xC02 | cycle / time / instret | URO (gated by mcounteren) | – | |
| 0xF11 / 0xF12 / 0xF13 / 0xF14 | mvendorid / marchid / mimpid / mhartid | MRO | 0 / 5 (matches Spike's marchid, chosen for lock-step) / 0 / `hartid_i` | M2 reference core; mhpmcounter3–31 are read-only 0 in the M2 core (Spike `zihpm` behaviour) |
Everything else (incl. all S-mode, `satp`, `fcsr/fflags/frm`, PMP `pmpcfg/pmpaddr`, debug `dcsr`, vector) → illegal instruction. This list is cross-checked against Spike (`--priv=mu --pmpregions=0`).

## 2. mstatus fields implemented
| Bits | Field | Behaviour |
|---|---|---|
| 3 | MIE | R/W |
| 7 | MPIE | R/W, trap/MRET semantics |
| 12:11 | MPP | WARL: only 0b00 (U) or 0b11 (M) |
| 17 | MPRV | RO0 (no translation – no effect) |
| 21 | TW | R/W (WFI timeout wait) |
| 33:32 | UXL | RO = 2 (64-bit) |
| 35:34 | SXL | RO0 |
| 14:13 | FS | RO0 (no FPU) |
| 63 | SD | RO0 |
All other bits RO0.

## 3. Access ordering / side effects
CSR instructions execute at ROB head (serialising); a CSR write that can change future instruction fetch or interrupt state (`mstatus`, `mie`, `mtvec`) flushes the pipeline after commit (simple, rare). `mcycle`/`minstret`/`mhpm*` read at the head give an exact value. `csrrs/csrrc` with `rs1=x0` and CSR immediate-0 forms do **not** write (no illegal-write faults on read-only CSRs).

## 4. Memory-mapped registers
The core itself has **none**. CLINT (msip, mtimecmp, mtime) and PLIC are SoC-level; the testbench models a CLINT identical to Spike's (base 0x0200_0000) driving `irq_msip_i/irq_mtip_i/time_i`.

## 5. Debug/test registers exposed to the testbench (not architectural)
`perf_evt_o` bus and the RVFI port. No JTAG/debug module in v1.0 (ADR-0006).
