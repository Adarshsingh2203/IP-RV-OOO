#!/usr/bin/env bash
# Build one CFG variant of the OoO core and run riscv-tests + directed tests on it (lock-step vs Spike).
# usage: scripts/run_cfg_regress.sh "ROB_N=32 NPHYS=64" [lat-list]
cd "$(dirname "$0")/.."
source scripts/env.sh
export CFG="${1:-}"
LAT="${2:-0,3,7}"
TAG=""
for kv in $CFG; do TAG="${TAG:+${TAG}_}${kv//=/-}"; done
bash scripts/build_sim_ooo.sh | tail -1 || exit 1
export IPRV_SIM="$(pwd)/results/obj_cfg_${TAG}/sim_ooo_core"
OUT=results/tests/cfg_${TAG}; rm -rf "$OUT"; mkdir -p "$OUT"
for s in rv64ui rv64um rv64ua rv64uc rv64mi; do
  python3 verification/run_tests.py results/tests/riscv-tests/$s "$OUT/out_$s" --lat "$LAT" > "$OUT/$s.log" 2>&1
  echo "[$TAG] $s: $(grep SUMMARY "$OUT/$s.log")"
done
python3 verification/run_tests.py results/tests/directed/elf "$OUT/out_directed" --lat "$LAT" > "$OUT/directed.log" 2>&1
echo "[$TAG] directed: $(grep SUMMARY "$OUT/directed.log")"
