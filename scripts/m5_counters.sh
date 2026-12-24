#!/usr/bin/env bash
# TB summary lines (IPC, mispredicts, forwards, replays) for ELFs at one memory latency.
# usage: scripts/m5_counters.sh [lat] [elf...]   (default ELFs: the M5 directed tests + spec_loops_calls)
cd "$(dirname "$0")/.."
source scripts/env.sh
LAT="${1:-0}"; shift
D=results/tests/directed/elf
[ $# -eq 0 ] && set -- $D/mem_fwd $D/mem_order $D/mem_fault_amo $D/spec_loops_calls
for E in "$@"; do
  riscv64-unknown-elf-objcopy -O binary "$E" results/c.bin
  TH=$(riscv64-unknown-elf-nm "$E" | awk '$3=="tohost"{print $1}')
  echo "$(basename "$E") lat=$LAT: $(timeout 300 results/obj_ooo_core/sim_ooo_core +bin=results/c.bin +tohost=$TH +trace=results/c.tr +lat=$LAT | tail -1 | sed 's/^TB: //')"
done
rm -f results/c.bin results/c.tr
