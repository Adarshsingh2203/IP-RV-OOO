#!/usr/bin/env bash
# M7 coverage: build the OoO core simulator with Verilator line+toggle coverage, run the full ELF corpus
# (riscv-tests, directed, benchmarks, random) at lat 0 and 3, merge and report.  Coverage is of the RTL under the
# regression stimulus only; it is a hole-finding tool, not a correctness claim.
# usage: scripts/m7_coverage.sh [n_random]
cd "$(dirname "$0")/.."
source scripts/env.sh
NR="${1:-40}"
OBJ=results/obj_cov; COV=results/cov
rm -rf "$OBJ" "$COV"; mkdir -p "$COV/raw"
mapfile -t FILES < <(find rtl -name '*.sv' | sort)
PKG=$(printf '%s\n' "${FILES[@]}" | grep -E '_pkg\.sv$' | tr '\n' ' ')
REST=$(printf '%s\n' "${FILES[@]}" | grep -vE '_pkg\.sv$' | grep -v iprv_ref_core | tr '\n' ' ')
verilator --cc --exe --build -j 8 -O2 -Wno-fatal --unroll-count 256 --coverage-line --coverage-toggle \
  --top-module iprv_ooo_core -Mdir "$OBJ" -o sim_cov verilator.vlt $PKG $REST "$(pwd)/tb/tb_ooo_core.cpp" > logs/build_cov.log 2>&1 \
  || { grep -E "%Error" -A3 logs/build_cov.log | head -30; exit 1; }
ELFS=$(ls results/tests/riscv-tests/rv64u*/*  results/tests/riscv-tests/rv64mi/* results/tests/directed/elf/* results/bench/elf/* 2>/dev/null | grep -v -E '\.(dump|bin|log|trace)$')
RND=$(ls results/tests/random/elf/* 2>/dev/null | head -n "$NR")
n=0
for E in $ELFS $RND; do
  [ -f "$E" ] || continue
  riscv64-unknown-elf-nm "$E" >/dev/null 2>&1 || continue
  TH=$(riscv64-unknown-elf-nm "$E" | awk '$3=="tohost"{print $1}'); [ -n "$TH" ] || continue
  b=$(basename "$E"); riscv64-unknown-elf-objcopy -O binary "$E" "$COV/$b.bin"
  for lat in 0 3; do
    IPRV_COVFILE="$COV/raw/${b}_$lat.dat" "$OBJ/sim_cov" +bin="$COV/$b.bin" +tohost="$TH" +trace=/dev/null +lat=$lat >/dev/null 2>&1
  done
  rm -f "$COV/$b.bin"; n=$((n+1))
done
echo "ran $n ELFs, $(ls $COV/raw | wc -l) coverage files"
verilator_coverage --write "$COV/merged.dat" "$COV"/raw/*.dat > /dev/null
verilator_coverage --annotate "$COV/annotated" --annotate-min 1 "$COV/merged.dat" 2>&1 | tail -5
