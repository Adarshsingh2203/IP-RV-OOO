#!/usr/bin/env bash
# GDS smoke test: ORFS gcd on sky130hd through make gds using the klayout shim.
cd "$(dirname "$0")/.."
source scripts/env.sh
cd "$FLOW_HOME"
make DESIGN_CONFIG=./designs/sky130hd/gcd/config.mk WORK_HOME=$IPRV_ROOT/results/orfs/gcd_smoke \
  YOSYS_EXE=$YOSYS_EXE OPENROAD_EXE=$OPENROAD_EXE NUM_CORES=4 \
  KLAYOUT_CMD=$IPRV_ROOT/scripts/klayout_shim.sh gds > $IPRV_ROOT/logs/gcd_smoke.log 2>&1
echo "make exit=$?"
tail -5 $IPRV_ROOT/logs/gcd_smoke.log
find $IPRV_ROOT/results/orfs/gcd_smoke -name '*.gds*' -exec ls -l {} \;
