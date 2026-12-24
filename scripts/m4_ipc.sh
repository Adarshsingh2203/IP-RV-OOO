#!/usr/bin/env bash
# IPC + branch-prediction snapshot on constrained-random programs.  usage: scripts/m4_ipc.sh [first_seed] [count]
cd "$(dirname "$0")/.."
source scripts/env.sh
S0="${1:-100}"; N="${2:-3}"
for s in $(seq "$S0" $((S0 + N - 1))); do
  E=results/tests/random/elf/rnd_$s
  [ -f "$E" ] || continue
  riscv64-unknown-elf-objcopy -O binary "$E" results/ipc.bin
  TH=$(riscv64-unknown-elf-nm "$E" | awk '$3=="tohost"{print $1}')
  for lat in 0 3; do
    O=$(results/obj_ooo_core/sim_ooo_core +bin=results/ipc.bin +tohost=$TH +trace=results/ipc_o.trace +lat=$lat | grep -o 'retired=[0-9]* \|cycles=[0-9]* \|IPC=[0-9.]* \|br=[0-9]* \|mispred=[0-9]* ' | tr '\n' ' ')
    echo "rnd_$s lat=$lat | $O"
  done
done
rm -f results/ipc.bin results/ipc_o.trace
