#!/usr/bin/env bash
# M6 ablation and sweep driver. For every config: build (CFG=...), run the benchmarks at lat 0 and 3, store the raw lines.
# usage: scripts/m6_sweep.sh [name ...]   (default: all groups).  Raw results: results/m6/<tag>.txt
cd "$(dirname "$0")/.."
source scripts/env.sh
mkdir -p results/m6
declare -A CFGS=(
  [base]=""
  [bpu_bim]="BPU_MODE=1"
  [bpu_btfn]="BPU_MODE=2"
  [bpu_nt]="BPU_MODE=3"
  [no_ras]="RAS_EN=0"
  [no_btb]="BTB_EN=0"
  [rob16]="ROB_N=16"
  [rob32]="ROB_N=32"
  [prf64]="NPHYS=64"
  [prf160]="NPHYS=160"
  [iq8]="IQI_N=8 IQM_N=2 IQA_N=4"
  [iq_i8]="IQI_N=8"
  [iq_a4]="IQA_N=4"
  [nck2]="NCK=2"
  [nck7]="NCK=7"
)
NAMES=("$@"); [ ${#NAMES[@]} -eq 0 ] && NAMES=(base bpu_bim bpu_btfn bpu_nt no_ras no_btb rob16 rob32 prf64 prf160 iq8 iq_i8 iq_a4 nck2 nck7)
for n in "${NAMES[@]}"; do
  c="${CFGS[$n]}"
  if [ -z "$c" ]; then SIM=results/obj_ooo_core/sim_ooo_core; CFG="" bash scripts/build_sim_ooo.sh >/dev/null || { echo "BUILD FAIL $n"; continue; }
  else
    CFG="$c" bash scripts/build_sim_ooo.sh >/dev/null || { echo "BUILD FAIL $n ($c)"; continue; }
    SIM=results/obj_cfg_$(echo "$c" | sed 's/=/-/g; s/ /_/g')/sim_ooo_core
  fi
  : > results/m6/$n.txt
  for lat in 0 3; do bash scripts/bench_run.sh "$SIM" $lat >> results/m6/$n.txt; done
  echo "done $n ($c): $(grep -c PASS results/m6/$n.txt) PASS lines of $(wc -l < results/m6/$n.txt)"
done
