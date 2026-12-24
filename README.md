# IP-RV-OOO

**A synthesizable, parameterised, 2-wide out-of-order RV64IMAC processor core** with speculative execution,
in-order retirement, precise exceptions and interrupts, plus the full verification and open-source ASIC
(Yosys / OpenROAD / OpenSTA, Sky130 HD) flow around it.

| | |
|---|---|
| **ISA** | RV64IMAC + Zicsr + Zifencei, M and U modes, bare physical addressing |
| **Microarchitecture** | 2-wide fetch/decode/rename/dispatch/commit, out-of-order issue, in-order retire |
| **Speculation** | TAGE-lite direction predictor, BTB (JALR), return-address stack, rename checkpoints, mispredict/trap recovery |
| **Memory** | Separate I/D interfaces, load/store queues, store-to-load forwarding, ordering-violation replay, AMOs |
| **Verification** | Lock-step co-simulation against Spike, riscv-tests, constrained-random, directed tests, line+toggle coverage, formal proofs (SymbiYosys) |
| **Implementation** | Yosys synthesis, ORFS place/CTS/route on Sky130 HD, OpenSTA timing |
| **Language / tools** | SystemVerilog, Verilator 5, C++ testbench, Python, Yosys, OpenROAD, OpenSTA, SymbiYosys, Spike |

## Key results

| Area | Result |
|---|---|
| Correctness vs Spike (lock-step) | riscv-tests rv64ui 54/54, um 13/13, ua 19/19, uc 1/1, mi 14/14; 10/10 directed tests; 300 constrained-random programs; also passes with randomised initial state |
| Coverage | 96.00 % Verilator line+toggle coverage over 163 programs |
| Formal (small config) | 10 rename/free-list/RAT properties proved by k-induction; 2 more checked by bounded model checking; mutation-checked |
| Performance (RTL sim, ideal memory) | geometric-mean IPC 0.92 over 8 benchmarks (0.55 with 3-cycle data memory) |
| Synthesis (Sky130 HD) | 2.83 mm², 38K flops for the default configuration |
| Timing optimisation | Post-global-route critical path cut from about 80 ns to 40.6 ns (about 2x) by registering the predictor-update bundle and making the issue select parallel |
| Design-space study | IPC vs area for ROB, physical register file, issue queue, checkpoint and predictor sizes (`reports/m6_review.md`, `reports/m8_review.md`) |

Numbers are from RTL simulation and open-source Sky130 HD flow runs at the typical corner; see the reports for
exact scope and caveats of each figure.

## Architecture

![IP-RV-OOO block diagram](docs/images/block_diagram.png)

Longer descriptions, pipeline diagrams, interfaces and the trade-off analysis (2-wide vs 4-wide, issue-queue
organisation, ROB/PRF sizing, LSQ design) are in [`docs/`](docs/).

## Repository map

### `rtl/` - synthesizable SystemVerilog
| File | Purpose |
|---|---|
| `rtl/top/iprv_ooo_core.sv` | Top-level out-of-order core: dispatch, issue queues, execute, ROB, commit, recovery |
| `rtl/top/iprv_ref_core.sv` | Simple in-order multi-cycle reference core used as a baseline and for bring-up |
| `rtl/frontend/iprv_frontend.sv` | Fetch, halfword queue, compressed-instruction expansion, 2-wide extraction, prediction redirect |
| `rtl/predictor/iprv_bpu.sv` | Branch predictor: TAGE-lite direction tables, JALR BTB, return-address stack |
| `rtl/decode/iprv_decode.sv` | RV64IMAC instruction decoder producing micro-ops |
| `rtl/decode/iprv_rvc_expand.sv` | Expands 16-bit compressed instructions to 32-bit encodings |
| `rtl/rename/iprv_rename.sv` | Speculative and architectural RAT, physical-register free list, branch checkpoints |
| `rtl/rename/iprv_ooo_checks.sv` | Simulation-only invariant monitors (RAT, free list, ROB) |
| `rtl/execution/iprv_alu.sv` | 64-bit integer ALU with word variants |
| `rtl/execution/iprv_exec_int.sv` | Combinational integer execution slice: ALU, result mux and branch/jump resolution |
| `rtl/execution/iprv_muldiv.sv` | Multiplier and divider unit |
| `rtl/lsu/iprv_lsu.sv` | Load/store queues, store-to-load forwarding, memory-order violation detection and replay, AMOs |
| `rtl/csr/iprv_csr.sv` | M-mode CSR file, trap entry/return, interrupts, WFI |
| `rtl/interfaces/iprv_pkg.sv` | Shared enums (functional units, ALU ops, privilege, exception causes), CSR addresses and the `misa` value |
| `rtl/interfaces/iprv_types_pkg.sv` | Configuration macros, sizes and shared types |

### `tb/`, `verification/`, `formal/`
| File | Purpose |
|---|---|
| `tb/tb_ooo_core.cpp` | Verilator C++ testbench for the OoO core: memory model, retire-trace output, invariant-monitor hookup, plusarg control (`+bin= +lat= +maxcyc=` ...) |
| `tb/tb_ref_core.cpp` | Verilator C++ testbench for the in-order reference core |
| `verification/compare_trace.py` | Compares the RTL retire trace to a Spike commit log instruction by instruction |
| `verification/run_tests.py` | Runs a set of ELFs on Spike and the RTL simulator and compares them |
| `verification/gen_random.py` | Constrained-random RV64IMAC program generator |
| `verification/directed/*.S` | Directed assembly tests (memory ordering, forwarding, AMO faults, interrupts, speculation, traps) |
| `formal/rename/rename_formal.sv` | SymbiYosys harness for rename / free-list / RAT properties |
| `formal/core/core_formal.sv` | SymbiYosys harness for the core's retirement properties |
| `formal/run_sby.sh` | Generic SymbiYosys runner |
| `formal/gen_mutants.py` | Generates mutated rename modules for property sanity checks |
| `formal/run_mutants.sh` | Runs the formal checks on every mutant and expects each to fail |

### `synthesis/`, `constraints/`
| File | Purpose |
|---|---|
| `synthesis/iprv_ooo_core.mk` | ORFS design configuration (Sky130 HD, utilisation, synthesis options) |
| `constraints/iprv_ooo_core.sdc.in` | SDC template; clock period is substituted by the flow scripts |
| `verilator.vlt` | Verilator lint waivers |

### `scripts/` - build, run, regression
| Script | Purpose |
|---|---|
| `env.sh` | Sets tool paths (Yosys, OpenROAD, Spike, RISC-V toolchain); sourced by the other scripts |
| `lint.sh` | Verilator `-Wall` lint plus yosys-slang elaboration |
| `build_spike.sh` | Builds Spike from source into `~/eda/spike` |
| `build_riscv_tests.sh` | Builds the riscv-tests ISA suites for rv64imac |
| `build_bench.sh` | Builds the bare-metal benchmark set |
| `build_sim.sh` | Builds the Verilator simulator for the reference core |
| `build_sim_ooo.sh` | Builds the Verilator simulator for the OoO core (`CFG="ROB_N=32 ..."` for variants) |
| `run_riscv_tests.sh` | Runs riscv-tests lock-step vs Spike on the reference core |
| `run_ooo_riscv.sh` | Runs riscv-tests lock-step vs Spike on the OoO core |
| `run_ooo_one.sh` | Runs the comparison flow for one ELF directory on the OoO core |
| `run_directed.sh` | Runs the directed tests lock-step vs Spike |
| `run_random.sh` | Constrained-random lock-step regression |
| `run_xinit.sh` | Regression with randomised initial state to catch unreset flops |
| `run_cfg_regress.sh` | Builds one configuration variant and runs riscv-tests and directed tests on it |
| `seed_sweep.sh` | Seed sweep for one ELF, prints failing seeds |
| `dbg_ooo.sh` | Runs one ELF and shows the tail of its retire trace |
| `m0_smoke.sh` | Tool-chain smoke tests |
| `m1_isa_check.sh` | Checks Spike against the ISA profile |
| `m2_regress.sh`, `m3_regress.sh` | Full regressions for the reference and OoO cores |
| `m3_ipc.sh`, `m4_ipc.sh`, `m4_bench.sh` | IPC and branch-prediction snapshots |
| `m3_mutation.sh`, `m4_mutation.sh`, `m5_mutation.sh` | Inject bugs and confirm the tests/monitors catch them |
| `m4_directed.sh` | Runs the directed tests on the OoO core |
| `m4_sweeps.sh` | Seed sweeps of the speculative-interrupt test at several memory latencies |
| `m5_counters.sh` | Prints IPC, mispredict, forwarding and replay counters |
| `m5_gate.sh` | Full gate: lint, build, complete regression, directed counters |
| `bench_run.sh`, `bench_spike.sh` | Run the benchmarks on the RTL simulator / Spike |
| `m6_sweep.sh`, `m6_verify.sh`, `m6_summarize.py` | Configuration sweep, its correctness check and the summary tables |
| `m7_coverage.sh` | Builds with coverage, runs the corpus, merges and reports |
| `m7_formal.sh` | Runs all formal jobs and prints a PASS/FAIL table |
| `orfs_run.sh` | Wrapper that runs OpenROAD Flow Scripts with the system tools |
| `m8_synth.sh` | Yosys synthesis of the core through ORFS |
| `m8_report.sh`, `m8_paths.sh`, `m8_paths.py`, `m8_modarea.sh`, `m8_summarize.py`, `m8_sweep.sh` | Area/timing reports, critical paths, per-module area and configuration sweeps |
| `m9_flow.sh` | Full ORFS flow (floorplan, place, CTS, route, report) |
| `m9_pd.sh` | Physical-design driver: right-sized core through detailed route and GDS |
| `m9_ablate.sh` | Measures the timing optimisations one at a time |
| `m9_all.sh` | Resumes and compares the baseline and optimised full-size flows |
| `m9_metrics.sh`, `m9_prog.sh`, `m9_restamp.sh` | Per-stage metrics, progress view, resume helper |
| `m9_verify.sh` | Lints every optimisation-switch combination and regresses the right-sized config |
| `m9_env.sh`, `m9_klayout_install.sh`, `klayout_shim.sh`, `m9_gds_smoke.sh` | GDS tooling probe, KLayout install, CLI shim and a smoke test |

### `docs/` and `reports/`
| File | Purpose |
|---|---|
| `docs/01_product_spec.md` | Product specification, goals, configurations, targets |
| `docs/02_isa_compliance_spec.md` | Exact supported ISA profile and compliance notes |
| `docs/03_microarchitecture_spec.md` | Microarchitecture, pipelines and block diagrams |
| `docs/04_interface_spec.md` | Instruction/data/interrupt interfaces |
| `docs/05_memory_hierarchy_spec.md` | Memory hierarchy specification |
| `docs/06_clock_reset_spec.md` | Clock and reset specification |
| `docs/07_exception_interrupt_spec.md` | Exceptions, interrupts and trap handling |
| `docs/08_register_map.md` | CSR register map |
| `docs/09_tradeoff_analysis.md` | 2-wide vs 4-wide, issue queues, wakeup, predictors, ROB/PRF, LSQ trade-offs |
| `docs/10_milestones_acceptance.md` | Staged plan with acceptance criteria and status |
| `docs/11_design_review_qa.md` | Design-review questions and answers |
| `docs/12_coding_standard.md` | RTL coding and lint standard |
| `docs/adr/*.md` | Architecture Decision Records |
| `reports/m0_environment_audit.md` | Tool and platform audit |
| `reports/m1_review.md` ... `m5_review.md` | Per-stage design and verification reviews |
| `reports/m6_review.md` | Predictor and structure-size sweeps with IPC results |
| `reports/m7_review.md`, `m7_formal.md` | Coverage and formal verification results |
| `reports/m8_review.md`, `m8_summary.md`, `m8_critical_paths.md` | Synthesis area/timing and critical-path analysis |
| `reports/m9_review.md`, `m9_raw_metrics.txt` | Place-and-route timing results and raw per-stage metrics |
| `reports/m0_smoke.log`, `m1_isa_check.log` | Logs of the smoke and ISA checks |

## How to run

### Prerequisites
WSL2 / Linux (developed on Ubuntu 24.04) with these installed under `~/eda`:
Verilator 5.x, Yosys with the yosys-slang plugin, OpenROAD, OpenSTA, OpenROAD-flow-scripts (`~/eda/ORFS`),
SymbiYosys with a solver (e.g. bitwuzla; OSS CAD Suite in `~/eda/oss-cad-suite-bin`), a bare-metal RISC-V GCC in
`~/eda/riscv-toolchain`, and Python 3. Spike is built by `scripts/build_spike.sh`. Tool locations are set in
`scripts/env.sh`.

Clone the repository to `~/eda/projects/IP-RV-OOO`: several reporting scripts use that path.

### 1. One-time setup
```bash
cd ~/eda/projects/IP-RV-OOO
bash scripts/build_spike.sh          # reference model
bash scripts/build_riscv_tests.sh    # riscv-tests ELFs (sources are in third_party/*.zip)
bash scripts/build_bench.sh          # benchmark ELFs (optional, for IPC)
```

### 2. Lint, build and run the tests
```bash
bash scripts/lint.sh iprv_ooo_core     # Verilator lint + yosys-slang elaboration
bash scripts/build_sim_ooo.sh          # builds results/obj_ooo_core/sim_ooo_core
bash scripts/m4_directed.sh            # 10 directed tests vs Spike  (expect: 10/10 PASS)
bash scripts/run_ooo_riscv.sh          # riscv-tests vs Spike
bash scripts/run_random.sh 1 50 2000   # 50 random programs of 2000 instructions
bash scripts/m5_gate.sh                # everything above in one gate (about 10 minutes)
```
A test passes only if the RTL retire trace matches Spike instruction for instruction.

### 3. Explore the design space
```bash
bash scripts/run_cfg_regress.sh "ROB_N=32 NPHYS=64 BPU_MODE=1"   # regress a smaller configuration
bash scripts/m6_sweep.sh && python3 scripts/m6_summarize.py      # IPC sweeps over predictor/ROB/PRF/IQ sizes
```
Configuration knobs are `CFG_*` macros in `rtl/interfaces/iprv_types_pkg.sv`: `ROB_N`, `NPHYS`, `IQI_N`,
`IQM_N`, `IQA_N`, `NCK`, `BPU_MODE` (0 TAGE-lite, 1 bimodal, 2 static, 3 not-taken), `RAS_EN`, `BTB_EN`.

### 4. Coverage and formal
```bash
bash scripts/m7_coverage.sh 40         # Verilator coverage over the whole ELF corpus
bash scripts/m7_formal.sh              # SymbiYosys proofs (long: several hours)
```

### 5. Synthesis and physical design
```bash
bash scripts/m8_synth.sh run1 20 "CHECKS=0 TRACE=0"          # Yosys synthesis, 20 ns clock
bash scripts/m8_report.sh run1                                # area and timing summary
bash scripts/m9_pd.sh 45 30                                   # full PnR (45 ns, 30 % util) and GDS
```
Physical-design runs take hours and need roughly 12 GB of RAM; run them one at a time. Results and caveats are in
`reports/m8_review.md` and `reports/m9_review.md`.

## Scope, Limitations & Verification Notes

- **ISA & Privilege Support:** Implements integer RV64IMAC in Machine (M) and User (U) modes with physical addressing. FPU, MMU, Supervisor mode (S-mode), PMP, and debug module are outside the current scope.
- **Storage Architecture:** No SRAM macros are used. Register files, queues, and other storage structures are implemented entirely using flip-flops, which contribute significantly to the overall area.
- **Formal Verification:** SymbiYosys proofs cover register-renaming and free-list invariants in a reduced configuration. The default configuration is validated through simulation and architectural testing.
- **Verification Methodology:** Uses a self-checking verification environment built with Verilator, C++, and Python, including instruction-by-instruction lock-step co-simulation against Spike. UVM is not used.
- **PPA Characterization:** Area and timing results are obtained from open-source ASIC implementation runs targeting Sky130 HD at the typical process corner. These are implementation results, not silicon measurements or tape-out signoff results.
