#!/usr/bin/env bash
# Build the Verilator simulator for the M2 reference core.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
OBJ=results/obj_ref_core
XOPT=""
if [ "${XINIT:-0}" = "1" ]; then OBJ=results/obj_ref_core_xinit; XOPT="--x-initial unique --x-assign unique"; fi
mapfile -t FILES < <(find rtl -name '*.sv' | sort)
PKG=$(printf '%s\n' "${FILES[@]}" | grep -E '_pkg\.sv$' | tr '\n' ' ')
REST=$(printf '%s\n' "${FILES[@]}" | grep -vE '_pkg\.sv$' | tr '\n' ' ')
rm -rf "$OBJ"
verilator --cc --exe --build -j 8 -O2 -Wno-fatal $XOPT --top-module iprv_ref_core \
  -Mdir "$OBJ" -o sim_ref_core verilator.vlt $PKG $REST "$PWD/tb/tb_ref_core.cpp" > logs/build_ref_core.log 2>&1 \
  || { tail -n 40 logs/build_ref_core.log; exit 1; }
echo "BUILD OK: $OBJ/sim_ref_core"
