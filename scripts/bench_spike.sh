#!/usr/bin/env bash
# Spike sanity run of every benchmark ELF: exit code 0 = self-check passed; prints retired instruction count.
cd "$(dirname "$0")/.."
source scripts/env.sh
for E in ${1:-results/bench/elf}/*; do
  n=$(basename "$E")
  spike --isa=rv64imac_zicsr_zifencei_zicntr_zihpm --priv=mu --pmpregions=0 --triggers=0 -l --log=results/bench/$n.spike.log "$E" >/dev/null 2>&1
  rc=$?
  echo "$n spike_rc=$rc insts=$(grep -c '^core' results/bench/$n.spike.log)"
done
