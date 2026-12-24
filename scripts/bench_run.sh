#!/usr/bin/env bash
# Run the benchmark ELFs on a given RTL simulator (RTL-only, self-checking: tohost==1) and print one perf line each.
# usage: scripts/bench_run.sh <sim-binary> [lat] [elf-dir]
cd "$(dirname "$0")/.."
source scripts/env.sh
SIM="${1:-results/obj_ooo_core/sim_ooo_core}"; LAT="${2:-0}"; DIR="${3:-results/bench/elf}"
T=$(mktemp -d)
for E in "$DIR"/*; do
  n=$(basename "$E")
  riscv64-unknown-elf-objcopy -O binary "$E" "$T/$n.bin"
  TH=$(riscv64-unknown-elf-nm "$E" | awk '$3=="tohost"{print $1}')
  echo "$n lat=$LAT: $("$SIM" +bin="$T/$n.bin" +tohost="$TH" +trace="$T/$n.tr" +lat="$LAT" | tail -1)"
done
rm -rf "$T"
