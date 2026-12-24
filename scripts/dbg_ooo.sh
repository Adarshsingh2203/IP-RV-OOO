#!/usr/bin/env bash
# Debug helper: run one ELF on the OoO core and show the tail of its trace.  usage: scripts/dbg_ooo.sh <elf> [maxcyc] [lat]
cd "$(dirname "$0")/.."
source scripts/env.sh
E="$1"; M="${2:-20000}"; L="${3:-0}"
riscv64-unknown-elf-objcopy -O binary "$E" results/dbg.bin
TH=$(riscv64-unknown-elf-nm "$E" | awk '$3=="tohost"{print $1}')
results/obj_ooo_core/sim_ooo_core +bin=results/dbg.bin +tohost=$TH +trace=results/dbg.trace +lat=$L +seed=${SEED:-1} +maxcyc=$M | tail -3
wc -l results/dbg.trace
tail -n "${4:-40}" results/dbg.trace
