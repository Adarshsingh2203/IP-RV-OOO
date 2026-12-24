#!/usr/bin/env bash
# Build the Verilator simulator for the out-of-order core (M3+).  XINIT=1 -> x-initial unique build.
# CFG="ROB_N=32 NPHYS=64" -> pass -DCFG_<NAME>=<VALUE> and build into results/obj_cfg_<NAME-VALUE joined by _>.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
OBJ=results/obj_ooo_core
LOG=logs/build_ooo_core.log
XOPT=""
if [ "${XINIT:-0}" = "1" ]; then OBJ=results/obj_ooo_core_xinit; XOPT="--x-initial unique --x-assign unique"; fi
DOPT=""
TAG=""
for kv in ${CFG:-}; do
  DOPT="$DOPT -DCFG_${kv}"
  TAG="${TAG:+${TAG}_}${kv//=/-}"
done
if [ -n "$TAG" ]; then OBJ=results/obj_cfg_${TAG}; LOG=logs/build_ooo_core_${TAG}.log; fi
mapfile -t FILES < <(find rtl -name '*.sv' | sort)
PKG=$(printf '%s\n' "${FILES[@]}" | grep -E '_pkg\.sv$' | tr '\n' ' ')
REST=$(printf '%s\n' "${FILES[@]}" | grep -vE '_pkg\.sv$' | grep -v iprv_ref_core | tr '\n' ' ')
rm -rf "$OBJ"
verilator --cc --exe --build -j 8 -O2 -Wno-fatal --unroll-count 256 $XOPT $DOPT --top-module iprv_ooo_core \
  -Mdir "$OBJ" -o sim_ooo_core verilator.vlt $PKG $REST "$(pwd)/tb/tb_ooo_core.cpp" > "$LOG" 2>&1 \
  || { grep -E "%Error" -A3 "$LOG" | head -n 60; exit 1; }
echo "BUILD OK: $OBJ/sim_ooo_core"
