#!/usr/bin/env bash
# Seed sweep for one ELF on the OoO core; prints the failing seeds.  usage: scripts/seed_sweep.sh <elf> <lat> <nseeds> [maxcyc]
cd "$(dirname "$0")/.."
source scripts/env.sh
E="$1"; L="$2"; N="$3"; M="${4:-1000000}"
riscv64-unknown-elf-objcopy -O binary "$E" results/sw.bin
TH=$(riscv64-unknown-elf-nm "$E" | awk '$3=="tohost"{print $1}')
for s in $(seq 1 "$N"); do
  out=$(results/obj_ooo_core/sim_ooo_core +bin=results/sw.bin +tohost=$TH +trace=results/sw.trace +lat=$L +seed=$s +maxcyc=$M | tail -1)
  case "$out" in *PASS*) ;; *) echo "seed=$s $out";; esac
done
echo "sweep done"
