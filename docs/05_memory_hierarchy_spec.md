# IP-RV-OOO – Memory Hierarchy Specification

## 1. Overview
```
 core ──imem──► L1I (8 KB, 2-way, 32 B, blocking, 1-cycle hit) ──AXI4 (i)──┐
 core ──dmem──► L1D (8 KB, 2-way, 32 B, write-back? see §3, 2 MSHR)  ──AXI4 (d)─┴─► L2 / interconnect / memory
```
The core's boundary is the `imem`/`dmem` interfaces (doc 04). **The caches are separable IP**: the core can be integrated with the supplied reference caches, with an SoC cache, or (in simulation) with a flat magic memory with programmable latency. The reference caches are developed in M5/M6 (after the core is proven with magic memory), so that the OoO core's verification is not blocked on cache bugs.

## 2. L1 instruction cache (reference)
* 8 KB, 2-way, 32 B lines, tag/data in separate arrays, virtually = physically indexed (no MMU).
* Hit latency: request in F1, data in F2 (1 cycle). Miss: blocking fill via AXI read burst (critical-word first not implemented), refill buffer, 1 outstanding miss; next-line prefetch is a post-v1.0 option.
* `fencei` invalidates all lines in 1 cycle (valid bits in flops).
* Arrays: data 2×(256×128b) – inferred flop/latch RAM or OpenRAM macro through the SRAM wrapper (§6).

## 3. L1 data cache (reference, non-blocking)
* 8 KB, 2-way, 32 B lines, **write-back, write-allocate** (ADR-0011: fewer AXI writes than write-through; costs dirty bits and an eviction buffer; the store-drain path is L1D-hit-only, a store miss allocates an MSHR).
* **Non-blocking:** hit-under-miss and miss-under-miss with 2 MSHRs (4 in `OOO4_EXT`); secondary misses to the same line merge into the MSHR (up to 4 targets, each tagged with the LQ index); a miss does not block younger hits.
* Pipeline: M1 tag/data array read (hit/miss + way select), M2 data align → core (matches doc 03 §2.2). Load replay on bank/MSHR-full conflict via NACK (`dmem_rsp` with `retry` extension, core reissues; counted in perf).
* Store handling: committed stores enter the cache in order; a store hit writes the data array (byte-masked); a store miss allocates an MSHR (write-allocate) and later merges. A younger load to a line with a pending store-miss MSHR is held (core-side SQ forwarding covers data until the store drains).
* Atomics: AMO/LR/SC executed in L1D (line must be owned/hit; miss → fetch then retry); LR reservation held in the cache per granule (32 B line) and cleared on eviction of that line.
* Non-cacheable/I-O (`dmem_req_cacheable_o=0`): bypass directly to AXI as single-beat transactions, one at a time, in order.

## 4. L2-facing interface
AXI4 master as in doc 04 §4. Reference L2 is **not** part of v1.0; the testbench provides a behavioural AXI memory with configurable latency (and random back-pressure for stress). Outstanding: I-side 1 read; D-side up to MSHRs + 1 eviction write + 1 non-cacheable.

## 5. Address map and PMA
Parameter `PMA_TABLE`: up to 4 regions {base, mask, cacheable, executable, readable, writable, atomic-capable}. Reset default = reference map in doc 04 §7. Any access outside all regions → access fault (cause 1/5/7). No PMP (v1.0).

## 6. SRAM policy (honest labelling)
All RAM-like arrays (cache tag/data, BTB, TAGE tables, ROB payload, PRF) go through `iprv_sram_wrap` / `iprv_regfile` modules with three back-ends selected by parameter `MEM_STYLE`:
| Style | What it is | Where used | Reporting label |
|---|---|---|---|
| `FLOP` | flop array + read mux (what Yosys infers) | all small/ported structures (PRF, ROB, IQ, LSQ, predictor tables) | "inferred flop memory" |
| `OPENRAM` | sky130 OpenRAM macro instance (`sky130_sram_1rw1r_*`, from ORFS `sky130ram`) | optional: L1 data/tag in an area study | "OpenRAM macro (sky130ram)" |
| `BEHAV` | behavioural memory for simulation only | testbench main memory | "simulation only" |
OpenRAM macros available here: 1rw1r 128×256, 64×256, 44×64, 80×64 (bit-width × depth) – small, slow and 1R1W/1RW1R only; they cannot serve multi-port structures. Inferred memories are **never** called macros, and area/timing impact (flop-array area ≈ 5–8× macro per bit in sky130) is reported separately.
