#!/usr/bin/env bash
# M9 driver: finishes the baseline (m9_base) and optimised (m9_o23) ORFS runs, then dumps per-stage metrics.
# Safe to re-run: each flow resumes from its last finished stage. Total wall time: several hours.
# Run from a terminal that stays open:  bash scripts/m9_all.sh 2>&1 | tee logs/m9_all.log
cd "$(dirname "$0")/.."
mkdir -p logs reports
bash scripts/m9_restamp.sh m9_base > /dev/null
bash scripts/m9_restamp.sh m9_o23  > /dev/null
export NUM_CORES=4   # detailed routing exceeds 10 GB with 12 threads
bash scripts/m9_flow.sh m9_base 80 'CHECKS=0 TRACE=0' NUM_CORES=4 > logs/m9_flow_m9_base.out 2>&1 &
P1=$!
bash scripts/m9_flow.sh m9_o23  80 'CHECKS=0 TRACE=0' NUM_CORES=4 > logs/m9_flow_m9_o23.out 2>&1 &
P2=$!
wait $P1; echo "m9_base finished rc=$? $(date)"
wait $P2; echo "m9_o23 finished rc=$? $(date)"
for t in m9_base m9_o23; do
  echo "##### $t"; bash scripts/m9_metrics.sh $t
done > reports/m9_raw_metrics.txt
echo "metrics written to reports/m9_raw_metrics.txt"
ls results/orfs/m9_base/results/sky130hd/iprv_ooo_core/base/ | grep -E '6_|5_route' || echo "WARNING: m9_base has no 5_route/6_ outputs"
ls results/orfs/m9_o23/results/sky130hd/iprv_ooo_core/base/  | grep -E '6_|5_route' || echo "WARNING: m9_o23 has no 5_route/6_ outputs"
