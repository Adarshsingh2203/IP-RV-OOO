#!/usr/bin/env bash
# M8: ORFS/Yosys synthesis of iprv_ooo_core on sky130hd (SYN tier: no placement/CTS/routing).
# usage: scripts/m8_synth.sh <tag> [clk_period_ns] ["ROB_N=32 NPHYS=64"] [extra make vars, e.g. ABC_AREA=1]
# Output: results/orfs/<tag>/ (netlist, reports, logs); area/timing summary via scripts/m8_report.sh <tag>
set -e
cd "$(dirname "$0")/.."
source scripts/env.sh
TAG="${1:?tag}"; PERIOD="${2:-20.0}"; CFGS="${3:-}"; shift 3 || shift $#
DEFS=""; for kv in $CFGS; do DEFS="$DEFS -D CFG_${kv}"; done
mkdir -p logs "results/orfs/$TAG"
SDC="$IPRV_ROOT/results/orfs/$TAG/constraint.sdc"
sed "s/@CLK_PERIOD@/$PERIOD/" constraints/iprv_ooo_core.sdc.in > "$SDC"
bash scripts/orfs_run.sh "$IPRV_ROOT/synthesis/iprv_ooo_core.mk" "$TAG" synth \
  "SDC_FILE=$SDC" "VERILOG_DEFINES=$DEFS" "SLANG_PLUGIN_PATH=$YOSYS_SLANG_SO" "$@" 2>&1 | tee "logs/m8_synth_$TAG.log" | tail -n 25
