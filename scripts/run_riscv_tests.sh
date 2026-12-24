#!/usr/bin/env bash
# Run all riscv-tests suites in lock-step against Spike. usage: scripts/run_riscv_tests.sh [lat-list]
cd "$(dirname "$0")/.."
source scripts/env.sh
LAT="${1:-0,3}"
rc=0
for s in rv64ui rv64um rv64ua rv64uc rv64mi; do
  echo "=== $s (lat=$LAT)"
  python3 verification/run_tests.py results/tests/riscv-tests/$s results/tests/out_$s --lat "$LAT" > logs/riscv_$s.log 2>&1 || rc=1
  grep -v '^\[PASS' logs/riscv_$s.log || true
done
exit $rc
