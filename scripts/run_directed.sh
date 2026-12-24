#!/usr/bin/env bash
# Build and run directed tests (verification/directed/*.S) in lock-step vs Spike.
# usage: scripts/run_directed.sh [lat-list]
cd "$(dirname "$0")/.."
source scripts/env.sh
LAT="${1:-0,3,7}"
ENV=third_party/riscv-tests/env; ISA_DIR=third_party/riscv-tests/isa
OUT=results/tests/directed; rm -rf "$OUT"; mkdir -p "$OUT/elf"
OPTS="-march=rv64imac_zicsr_zifencei -mabi=lp64 -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles"
for src in verification/directed/*.S; do
  t=$(basename "$src" .S)
  riscv64-unknown-elf-gcc $OPTS -I$ENV/p -I$ISA_DIR/macros/scalar -T$ENV/p/link.ld "$src" -o "$OUT/elf/$t" || exit 1
done
python3 verification/run_tests.py "$OUT/elf" "$OUT/out" --lat "$LAT" > logs/directed.log 2>&1
rc=$?
cat logs/directed.log | head -n 40
exit $rc
