#!/usr/bin/env bash
# Source this file:  source scripts/env.sh
# Tool selection policy (see reports/m0_environment_audit.md):
#   Yosys / OpenROAD / OpenSTA / Verilator : pre-installed system binaries (primary)
#   sby, z3, yices, boolector, iverilog, eqy, cocotb : ~/eda/oss-cad-suite-bin (appended, never shadows primary)
export EDA_ROOT="${EDA_ROOT:-$HOME/eda}"
export IPRV_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ORFS_ROOT="$EDA_ROOT/ORFS"
export FLOW_HOME="$ORFS_ROOT/flow"
export YOSYS_EXE=/usr/local/bin/yosys
export OPENROAD_EXE=/usr/bin/openroad
export OPENSTA_EXE=/usr/local/bin/sta
export RISCV_TC="$EDA_ROOT/riscv-toolchain"
export SPIKE_HOME="$EDA_ROOT/spike"
export PATH="$RISCV_TC/bin:$SPIKE_HOME/bin:$PATH:$EDA_ROOT/oss-cad-suite-bin/bin"
export YOSYS_SLANG_SO="$EDA_ROOT/oss-cad-suite-bin/share/yosys/plugins/slang.so"
