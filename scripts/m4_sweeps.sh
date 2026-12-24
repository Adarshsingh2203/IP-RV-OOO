#!/usr/bin/env bash
# M4 seed sweeps of the speculative-interrupt test at several memory latencies, then the directed set.
cd "$(dirname "$0")/.."
for l in 0 3 7; do
  echo "== lat $l =="
  bash scripts/seed_sweep.sh results/tests/directed/elf/selfchk_irq_spec "$l" 30 1000000
done
bash scripts/m4_directed.sh 2>&1 | tail -15
