# M9 review: ORFS place-and-route and RTL timing optimisation (sky130hd, TT, 80 ns target)

Status: **PARTIAL.** Placement, CTS and global routing completed for two runs. Detailed routing (`5_2_route`) crashed
in both runs (make Error 247, peak 10.5 GB / 11.7 GB against the 12 GB WSL limit, consistent with out-of-memory;
no `dmesg` evidence was available to confirm). **There is no detailed-route, no DRC-clean, no GDS and no signoff
parasitics result.** The "post-layout" figures below are post-global-route estimates only.

Scope actually executed: 2 runs, one baseline and one with two RTL changes applied together. The M9 goal of at least
5 separately compared optimisations is **not met** (the two changes were not measured individually).

## Runs
| Run | RTL | Netlist |
|---|---|---|
| `m9_base` | M8 RTL | M8 `syn_speed` netlist reused (checks/trace off) |
| `m9_o23` | + O2 registered predictor-update bundle, + O3 parallel oldest-first select (INT/MD/AGU queues) | re-synthesised (ABC speed) |

Reproduce: `bash scripts/m9_all.sh`, then `bash scripts/m9_metrics.sh <tag>`; raw numbers in `reports/m9_raw_metrics.txt`.
Both flows ran with `NUM_CORES=4`, `CORE_UTILIZATION=40`, clock 80 ns, 0.25 ns uncertainty.

## Results (setup WNS at 80 ns target; effective period = 80 - WNS)
| Tier | Metric | m9_base | m9_o23 |
|---|---|---|---|
| SYN (floorplan, ideal wires) | WNS ns | +0.06 | +26.65 |
| SYN | cell area mm2 | 2.832 | 2.842 |
| SYN | instances | 247,964 | 242,712 |
| PRE-LAYOUT (detailed placement, placement parasitics) | WNS ns / TNS ns | -7.13 / -1789 | +37.79 / 0 |
| PRE-LAYOUT | area mm2 | 3.031 | 3.029 |
| Post-CTS | WNS ns | +0.03 | +40.21 |
| Post-CTS | clock skew ns | 0.605 | 0.594 |
| Post-CTS | area mm2 | 3.187 | 3.184 |
| POST-GLOBAL-ROUTE (estimated, not detailed route) | WNS ns / TNS ns | -0.099 / -2.30 | +39.36 / 0 |
| Post-GR | hold WNS ns | +0.101 | +0.172 |
| Post-GR | area mm2 / instances | 3.213 / 350,884 | 3.205 / 343,373 |
| Post-GR | max-slew / max-cap violations | 220 / 10 | 46 / 2 |
| Post-GR | wirelength (um, estimated) | 1.632e7 | 1.494e7 |
| Post-GR | power (OpenROAD estimate, W) | 0.0885 | 0.0811 |

Effective period after global route: baseline about 80.1 ns (about 12.5 MHz), optimised about 40.6 ns (about 24.6 MHz).
The 20 ns target is still not met. The `m9_base` post-placement WNS (-7.1 ns) was recovered by the timing repair in
CTS and global route, which inserted buffers (+6% area).

## Interpretation
- The M8 worst path was the serial "best-so-far" oldest-first select in the issue queues, not (as first suspected)
  the commit/flush logic. Replacing it with a parallel "no older eligible entry" test (O3) removed roughly 40 ns of depth.
  O2 (registered predictor update) removed the commit-to-BPU fanout. **The two changes were applied together, so the
  gain cannot be attributed to either one individually.**
- Area is unchanged within 0.3% (O3 trades a larger comparator array for fewer buffers).
- The new critical path has not been analysed; at about 40 ns the next candidates are the wakeup/bypass loop and the
  ROB-head commit/flush decision.

## Correctness
`bash scripts/m5_gate.sh` passes with O2 and O3: random 300/300, ui 54, um 13, ua 19, uc 1, mi 14, directed 10/10
(lint passes). The XINIT gate was run before O2/O3 and not repeated.

## Limits and issues
- Detailed route failed in both runs (likely OOM, unconfirmed). `m9_base` showed 91,757 and `m9_o23` 54,672 routing
  violations at the 30-50% stage before the crash, so a successful route is not assured at 40% utilisation.
- No GDS, no DRC/LVS, no signoff RC extraction, single TT corner, no SRAM macros, no equivalence check of RTL vs netlist.
- Baseline reused the M8 netlist rather than re-synthesising; the netlist is byte-identical to `syn_speed` (checked with `cmp`).
- Operational: two parallel jobs plus WSL memory limits caused one VM hang and lost runs; WSL memory was raised to 12 GB
  and sleep disabled. These are environment issues, not design results.

## Next steps (not done)
1. Detailed route: rerun one flow at a time with `NUM_CORES=2`, WSL memory 14 GB, and lower utilisation (e.g. 30%).
2. Isolate O2 and O3, then add at least 3 more optimisations (register the ROB head, ROB 32, ABC area script,
   utilisation/density), each measured at SYN / PRE-LAYOUT / POST-GR.
3. Analyse the new ~40 ns critical path.
