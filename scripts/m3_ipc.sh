#!/usr/bin/env bash
# IPC snapshot (M3 baseline): ref core vs OoO core on random programs, lat 0 and 3.  usage: scripts/m3_ipc.sh
cd "$(dirname "$0")/.."
source scripts/env.sh
for s in 100 101 102; do
  E=results/tests/random/elf/rnd_$s
  [ -f "$E" ] || continue
  riscv64-unknown-elf-objcopy -O binary $E results/ipc.bin
  TH=$(riscv64-unknown-elf-nm $E | awk '$3=="tohost"{print $1}')
  for lat in 0 3; do
    R=$(results/obj_ref_core/sim_ref_core +bin=results/ipc.bin +tohost=$TH +trace=results/ipc_r.trace +lat=$lat | sed 's/.*retired=\([0-9]*\).*cycles=\([0-9]*\).*/\1 \2/')
    O=$(results/obj_ooo_core/sim_ooo_core +bin=results/ipc.bin +tohost=$TH +trace=results/ipc_o.trace +lat=$lat | grep -o 'retired=[0-9]* \|cycles=[0-9]* \|IPC=[0-9.]*' | tr '\n' ' ')
    echo "rnd_$s lat=$lat | ref(retired cycles)=$R | ooo $O"
  done
done
rm -f results/ipc.bin results/ipc_r.trace results/ipc_o.trace
