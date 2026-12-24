#!/usr/bin/env bash
# Constrained-random lock-step regression vs Spike.
# usage: scripts/run_random.sh <first_seed> <num_seeds> <instrs_per_prog> [lat-list]
cd "$(dirname "$0")/.."
source scripts/env.sh
S0="${1:-1}"; NS="${2:-20}"; N="${3:-3000}"; LAT="${4:-0,3}"
ENV=third_party/riscv-tests/env; ISA_DIR=third_party/riscv-tests/isa
OUT=results/tests/random; rm -rf "$OUT"; mkdir -p "$OUT/elf"
OPTS="-march=rv64imac_zicsr_zifencei -mabi=lp64 -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles"
for ((s=S0; s<S0+NS; s++)); do
  python3 verification/gen_random.py "$s" "$N" > "$OUT/rnd_$s.S" || exit 1
  riscv64-unknown-elf-gcc $OPTS -I$ENV/p -I$ISA_DIR/macros/scalar -T$ENV/p/link.ld "$OUT/rnd_$s.S" -o "$OUT/elf/rnd_$s" || exit 1
done
python3 verification/run_tests.py "$OUT/elf" "$OUT/out" --lat "$LAT" > logs/random.log 2>&1
rc=$?
grep -v '^\[PASS' logs/random.log | head -n 40
exit $rc
