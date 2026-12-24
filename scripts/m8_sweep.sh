#!/usr/bin/env bash
# M8 config sweep: ORFS synth (ABC area script, no checks/trace) for each configuration, 2 jobs at a time.
# usage: scripts/m8_sweep.sh   -> results/orfs/cfg_<name>/ ; table via scripts/m8_summarize.py
cd "$(dirname "$0")/.."
run() { n="$1"; shift; [ -f "results/orfs/cfg_$n/results/sky130hd/iprv_ooo_core/base/1_2_yosys.v" ] && return 0
        bash scripts/m8_synth.sh "cfg_$n" 20 "$1" ABC_AREA=1 > /dev/null 2>&1; }
export -f run
printf '%s\n' \
  "trace|CHECKS=0 TRACE=1" \
  "rob32|CHECKS=0 TRACE=0 ROB_N=32" \
  "prf64|CHECKS=0 TRACE=0 NPHYS=64" \
  "nck2|CHECKS=0 TRACE=0 NCK=2" \
  "iqsmall|CHECKS=0 TRACE=0 IQI_N=8 IQM_N=2 IQA_N=4" \
  "bimodal|CHECKS=0 TRACE=0 BPU_MODE=1" \
  "rob16|CHECKS=0 TRACE=0 ROB_N=16" \
  | xargs -P${M8_JOBS:-2} -I{} bash -c 'IFS="|" read n c <<< "{}"; run "$n" "$c"'
echo SWEEP DONE
