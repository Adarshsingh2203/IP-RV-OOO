#!/usr/bin/env bash
# Full M2 regression: riscv-tests suites + constrained-random, lock-step vs Spike.
# usage: scripts/m2_regress.sh [random_seeds] [instrs_per_prog]
cd "$(dirname "$0")/.."
NS="${1:-300}"; N="${2:-3000}"
bash scripts/run_random.sh 100 "$NS" "$N" 0,3,7 | tail -n 5
python3 - <<'EOF'
import re
tot = n = 0
for l in open("logs/random.log"):
    m = re.search(r"(\d+) instrs match", l)
    if m:
        tot += int(m.group(1)); n += 1
print(f"random: {n} (program,latency) runs matched Spike, {tot} lock-step instructions total")
EOF
bash scripts/run_riscv_tests.sh 0,3,7 2>&1 | grep -E '===|SUMMARY'
echo "=== directed"; bash scripts/run_directed.sh 0,3,7 | grep -E 'SUMMARY|^\[(MISM|RTL|SPIKE)'
