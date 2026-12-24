# ADR-0001: Tool chain and version pinning
Status: Accepted (M0)

Context: Pre-installed Yosys/OpenROAD/OpenSTA/Verilator work. ORFS master is incompatible with the installed OpenROAD (binary-liberty cache). No root.

Decision:
- System Yosys, OpenROAD, OpenSTA, Verilator are the primary tools.
- ORFS pinned to commit 59c62c3 (2026-05-12), matching the OpenROAD source date. Upgrade ORFS and OpenROAD together or not at all.
- OSS CAD Suite binaries (2026-12-21) provide sby/z3/yices/boolector/iverilog/eqy/cocotb and the yosys-slang plugin; they are appended to PATH so they never shadow primary tools.
- Spike (built from riscv-isa-sim master + berkeley-softfloat-3 master) is the reference model, with the riscv64-unknown-elf GCC 16.1.0 toolchain.

Consequences: reproducibility depends on `scripts/env.sh`; recorded versions live in `reports/m0_environment_audit.md`. Spike/softfloat are not pinned to commits (no git history in the zip downloads) - record the build date 2026-12-21.

# ADR-0002: Technology platform
Primary: sky130hd (the only open platform here with real SRAM macros and a single known-good flow). Secondary: nangate45 for fast architectural PPA sweeps. Single TT corner only, so no signoff claims. Target frequency is set from measured critical paths, not assumed.

# ADR-0003: Verification stack without UVM
No UVM-capable simulator is installed. Verification uses Verilator + C++/Python testbenches, Spike co-simulation via commit-log comparison, cocotb where useful, and SVA properties proved with sby + yosys-slang. The environment is organised in UVM-like roles (driver/monitor/scoreboard/sequence) but no UVM test will be claimed as executed.
