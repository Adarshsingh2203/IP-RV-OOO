#!/usr/bin/env bash
# M6 correctness gate: predictor-ablation variants must still match Spike. Also lock-steps the benchmarks on default + variants.
cd "$(dirname "$0")/.."
source scripts/env.sh
for c in "" "BPU_MODE=1" "BPU_MODE=2" "BPU_MODE=3" "RAS_EN=0" "BTB_EN=0"; do
  if [ -n "$c" ]; then bash scripts/run_cfg_regress.sh "$c" 0,3; TAG=$(echo "$c" | sed 's/=/-/g; s/ /_/g'); SIM=$(pwd)/results/obj_cfg_$TAG/sim_ooo_core
  else TAG=base; SIM=$(pwd)/results/obj_ooo_core/sim_ooo_core; fi
  IPRV_SIM=$SIM python3 verification/run_tests.py results/bench/elf results/bench/out_$TAG --lat 0,3 > results/bench/lock_$TAG.log 2>&1
  echo "[$TAG] benchmarks lock-step: $(grep SUMMARY results/bench/lock_$TAG.log)"
done
