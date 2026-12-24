#!/usr/bin/env bash
# M9: full ORFS flow (synth -> floorplan -> place -> CTS -> route -> report) for iprv_ooo_core on sky130hd.
# usage: scripts/m9_flow.sh <tag> <clk_ns> "<CFG list>" [REUSE=<m8 run tag>] [make vars...]
#   REUSE=<tag>: copy that run's synthesized netlist (1_2_yosys.v) and re-derive 1_synth.* for the new clock.
#                Only valid when the RTL/config is identical to the reused run (documented in the report).
set -e
cd "$(dirname "$0")/.."
source scripts/env.sh
TAG="${1:?tag}"; PERIOD="${2:?clk}"; CFGS="${3:-}"; shift 3 || shift $#
REUSE=""; EXTRA=()
for a in "$@"; do case "$a" in REUSE=*) REUSE="${a#REUSE=}";; *) EXTRA+=("$a");; esac; done
DEFS=""; for kv in $CFGS; do DEFS="$DEFS -D CFG_${kv}"; done
W="$IPRV_ROOT/results/orfs/$TAG"; mkdir -p logs "$W"
SDC="$W/constraint.sdc"
sed "s/@CLK_PERIOD@/$PERIOD/" constraints/iprv_ooo_core.sdc.in > "$SDC.new"
if cmp -s "$SDC.new" "$SDC"; then rm "$SDC.new"; else mv "$SDC.new" "$SDC"; fi   # keep mtime so make can resume
R=results/sky130hd/iprv_ooo_core/base
if [ -n "$REUSE" ] && [ ! -e "$W/$R/1_2_yosys.v" ]; then
  mkdir -p "$W/$R" "$W/logs/sky130hd/iprv_ooo_core/base" "$W/reports/sky130hd/iprv_ooo_core/base" "$W/objects"
  cp -r "$IPRV_ROOT/results/orfs/$REUSE/objects/." "$W/objects/"
  echo "$PERIOD" > "$W/$R/clock_period.txt"; sleep 1
  cp "$IPRV_ROOT/results/orfs/$REUSE/$R/mem.json" "$W/$R/"
  cp "$IPRV_ROOT/results/orfs/$REUSE/$R/1_1_yosys_canonicalize.rtlil" "$W/$R/"; sleep 1
  cp "$IPRV_ROOT/results/orfs/$REUSE/$R/1_2_yosys.v" "$W/$R/"; sleep 1
  cp "$SDC" "$W/$R/1_2_yosys.sdc"
  touch "$W"/logs/sky130hd/iprv_ooo_core/base/ 2>/dev/null || true
fi
bash scripts/orfs_run.sh "$IPRV_ROOT/synthesis/iprv_ooo_core.mk" "$TAG" \
  "SDC_FILE=$SDC" "VERILOG_DEFINES=$DEFS" "SLANG_PLUGIN_PATH=$YOSYS_SLANG_SO" "${EXTRA[@]}" 2>&1 \
  | tee "logs/m9_flow_$TAG.log" | tail -n 40
