#!/usr/bin/env bash
# Lint all RTL with Verilator -Wall and elaborate with yosys-slang.
# Usage: [CFG="ROB_N=32 NPHYS=64"] scripts/lint.sh [top_module]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
TOP="${1:-iprv_core_top}"
VDEF=""; SDEF=""
for kv in ${CFG:-}; do VDEF="$VDEF -DCFG_${kv}"; SDEF="$SDEF -D CFG_${kv}"; done
mapfile -t FILES < <(find rtl -name '*.sv' | sort)
if [ ${#FILES[@]} -eq 0 ]; then echo "No RTL files yet (expected before M2)."; exit 0; fi
PKG=$(printf '%s\n' "${FILES[@]}" | grep -E '_pkg\.sv$' | tr '\n' ' ' || true)
REST=$(printf '%s\n' "${FILES[@]}" | grep -vE '_pkg\.sv$' | tr '\n' ' ' || true)
echo "== Verilator lint =="
verilator --lint-only -Wall --unroll-count 256 $VDEF --top-module "$TOP" verilator.vlt $PKG $REST
echo "== yosys-slang elaboration =="
yosys -m "$YOSYS_SLANG_SO" -q -p "read_slang $SDEF --top $TOP $PKG $REST; hierarchy -check -top $TOP"
echo "LINT PASS"
