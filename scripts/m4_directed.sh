#!/usr/bin/env bash
# Directed tests (verification/directed/*.S) on the OoO core. usage: scripts/m4_directed.sh [lat-list]  (XINIT=1 for x-init build)
cd "$(dirname "$0")/.."
if [ "${XINIT:-0}" = "1" ]; then
  export IPRV_SIM="$(pwd)/results/obj_ooo_core_xinit/sim_ooo_core"
  export VERILATOR_RAND_ARGS="+verilator+rand+reset+2"
else
  export IPRV_SIM="$(pwd)/results/obj_ooo_core/sim_ooo_core"
fi
bash scripts/run_directed.sh "${1:-0,3,7}"
