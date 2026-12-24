#!/usr/bin/env bash
# Check the M9 switches and the PD config: lint all combinations, default directed tests, small-config regression.
cd "$(dirname "$0")/.."
source scripts/env.sh
sed -i 's/\r$//' rtl/top/iprv_ooo_core.sv rtl/interfaces/iprv_types_pkg.sv
for c in "UPD_REG=1 PAR_SEL=1" "UPD_REG=0 PAR_SEL=1" "UPD_REG=1 PAR_SEL=0" "UPD_REG=0 PAR_SEL=0"; do
  echo "== lint [$c]: $(CFG="$c" bash scripts/lint.sh iprv_ooo_core 2>&1 | grep -E 'LINT|%Error' | tr '\n' ' ')"
done
CFG="" bash scripts/build_sim_ooo.sh | tail -1
bash scripts/m4_directed.sh 2>&1 | tail -1
PDCFG="ROB_N=16 NPHYS=64 BPU_MODE=1"
bash scripts/run_cfg_regress.sh "$PDCFG" 0,3,7
