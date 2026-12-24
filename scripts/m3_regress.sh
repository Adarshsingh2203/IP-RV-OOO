#!/usr/bin/env bash
# Full M3 regression on the OoO core: riscv-tests + constrained-random + directed, lock-step vs Spike.
# usage: scripts/m3_regress.sh [random_seeds] [instrs_per_prog]   (XINIT=1 uses the x-initial-unique build)
cd "$(dirname "$0")/.."
NS="${1:-300}"; N="${2:-3000}"
if [ "${XINIT:-0}" = "1" ]; then
  export IPRV_SIM="$(pwd)/results/obj_ooo_core_xinit/sim_ooo_core"
  export VERILATOR_RAND_ARGS="+verilator+rand+reset+2"
else
  export IPRV_SIM="$(pwd)/results/obj_ooo_core/sim_ooo_core"
fi
echo "SIM=$IPRV_SIM"
bash scripts/run_random.sh 100 "$NS" "$N" 0,3,7 | tail -n 8
python3 - <<'EOF'
import re
tot = n = 0
for l in open("logs/random.log"):
    m = re.search(r"(\d+) instrs match", l)
    if m:
        tot += int(m.group(1)); n += 1
print(f"random: {n} (program,latency) runs matched Spike, {tot} lock-step instructions total")
EOF
bash scripts/run_riscv_tests.sh 0,3,7 2>&1 | grep -E '===|SUMMARY|^\[(MISM|RTL|SPIKE)'
echo "=== directed"; bash scripts/run_directed.sh 0,3,7 | grep -E 'SUMMARY|^\[(MISM|RTL|SPIKE)'
