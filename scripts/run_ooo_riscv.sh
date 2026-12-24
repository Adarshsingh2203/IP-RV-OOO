#!/usr/bin/env bash
# Run all riscv-tests suites in lock-step against Spike on the OoO core. usage: scripts/run_ooo_riscv.sh [lat-list]
cd "$(dirname "$0")/.."
LAT="${1:-0,3,7}"
rc=0
for s in rv64ui rv64um rv64ua rv64uc rv64mi; do
  echo "=== $s (lat=$LAT)"
  bash scripts/run_ooo_one.sh results/tests/riscv-tests/$s results/o3/out_$s --lat "$LAT" > logs/ooo_riscv_$s.log 2>&1 || rc=1
  grep -v '^\[PASS' logs/ooo_riscv_$s.log | head -40 || true
done
exit $rc
