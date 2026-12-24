#!/usr/bin/env bash
# Uninitialised-state check: randomised register/flop initial values (Verilator x-initial unique),
# then the riscv-tests + directed + random regression. Catches reliance on unreset state.
cd "$(dirname "$0")/.."
source scripts/env.sh
XINIT=1 bash scripts/build_sim.sh | tail -n 1
export IPRV_SIM="$(pwd)/results/obj_ref_core_xinit/sim_ref_core"
export VERILATOR_RAND_ARGS="+verilator+rand+reset+2"
for s in rv64ui rv64um rv64ua rv64uc rv64mi; do
  python3 verification/run_tests.py results/tests/riscv-tests/$s results/tests/out_xinit_$s --lat 0,3 2>&1 | grep -E 'SUMMARY|^\[(MISM|RTL|SPIKE)'
done
bash scripts/run_directed.sh 0,3 | grep -E 'SUMMARY|^\[(MISM|RTL)'
