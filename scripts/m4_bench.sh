#!/usr/bin/env bash
# Predictor benefit on a predictable loop/call kernel: OoO core (with BPU) vs the M2 in-order reference core.
# usage: scripts/m4_bench.sh [elf]
cd "$(dirname "$0")/.."
source scripts/env.sh
E="${1:-results/tests/directed/elf/spec_loops_calls}"
riscv64-unknown-elf-objcopy -O binary "$E" results/b.bin
TH=$(riscv64-unknown-elf-nm "$E" | awk '$3=="tohost"{print $1}')
for lat in 0 3; do
  echo "OOO lat=$lat: $(results/obj_ooo_core/sim_ooo_core +bin=results/b.bin +tohost=$TH +trace=results/b.tr +lat=$lat | tail -1)"
  echo "REF lat=$lat: $(results/obj_ref_core/sim_ref_core +bin=results/b.bin +tohost=$TH +trace=results/b.tr +lat=$lat 2>&1 | tail -1)"
done
rm -f results/b.bin results/b.tr
