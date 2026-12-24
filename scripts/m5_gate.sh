#!/usr/bin/env bash
# Rebuild and run the complete M5 gate: lint (both cores), build, full regression, directed counters.
# usage: scripts/m5_gate.sh [xinit]   (xinit -> x-initial unique build/regression)
cd "$(dirname "$0")/.."
sed -i 's/\r$//' scripts/*.sh rtl/*/*.sv tb/*.cpp verilator.vlt verification/directed/*.S
[ "${1:-}" = "xinit" ] && export XINIT=1
bash scripts/lint.sh iprv_ooo_core 2>&1 | tail -2
bash scripts/lint.sh iprv_ref_core 2>&1 | tail -2
bash scripts/build_sim_ooo.sh 2>&1 | tail -1
bash scripts/m3_regress.sh 2>&1 | grep -E 'SUMMARY|FAIL|===' 
