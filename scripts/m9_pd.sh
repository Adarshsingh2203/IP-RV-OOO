#!/usr/bin/env bash
# M9 PD driver (run ALONE; do not run other heavy jobs; PC must not sleep).
# Right-sized core -> full ORFS flow -> detailed route -> GDS (via klayout shim).
# usage: bash scripts/m9_pd.sh [clk_ns=45] [util=30]
cd "$(dirname "$0")/.."
source scripts/env.sh
CLK="${1:-45}"; UTIL="${2:-30}"
TAG="m9_pd"
CFG="CHECKS=0 TRACE=0 ROB_N=16 NPHYS=64 BPU_MODE=1"
echo "$(date) start $TAG clk=$CLK util=$UTIL cfg=[$CFG]" | tee -a logs/m9_pd_progress.log
bash scripts/m9_flow.sh "$TAG" "$CLK" "$CFG" NUM_CORES=4 CORE_UTILIZATION="$UTIL" \
  KLAYOUT_CMD="$IPRV_ROOT/scripts/klayout_shim.sh" gds
echo "$(date) flow done rc=$?" | tee -a logs/m9_pd_progress.log
bash scripts/m9_metrics.sh "$TAG" > reports/m9_pd_metrics.txt 2>&1
R=results/orfs/$TAG
ls -l $R/results/sky130hd/iprv_ooo_core/base/6_final.gds 2>&1 | tee -a reports/m9_pd_metrics.txt
grep -rhE "Number of violations|violation" $R/logs/sky130hd/iprv_ooo_core/base/5_2_route.log 2>/dev/null | tail -12 >> reports/m9_pd_metrics.txt
echo "$(date) ALL DONE" | tee -a logs/m9_pd_progress.log
