#!/usr/bin/env bash
# M9 isolated-optimisation ablation at SYN tier (serial; each run ~1-1.5 h with the ABC speed script).
# Same small config for all; only the optimisation switches change. Reports area + synthesis WNS at 40 ns.
cd "$(dirname "$0")/.."
source scripts/env.sh
BASE="CHECKS=0 TRACE=0 ROB_N=16 NPHYS=64 BPU_MODE=1"
run() { # tag, extra cfg
  echo "$(date) start $1" | tee -a logs/m9_abl_progress.log
  bash scripts/m8_synth.sh "$1" 40 "$BASE $2" NUM_CORES=4 > /dev/null 2>&1
  bash scripts/m8_report.sh "$1" > "reports/m9_abl_$1.txt" 2>&1
  echo "$(date) done $1" | tee -a logs/m9_abl_progress.log
}
run abl_none  "UPD_REG=0 PAR_SEL=0"
run abl_o2    "UPD_REG=1 PAR_SEL=0"
run abl_o3    "UPD_REG=0 PAR_SEL=1"
run abl_both  "UPD_REG=1 PAR_SEL=1"
echo "$(date) ALL DONE" | tee -a logs/m9_abl_progress.log
