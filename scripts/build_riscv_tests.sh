#!/usr/bin/env bash
# Build riscv-tests ISA tests (p environment) for rv64imac. Output: results/tests/riscv-tests/<suite>/<name>
# usage: scripts/build_riscv_tests.sh
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
TP=third_party
if [ ! -d "$TP/riscv-tests" ]; then
  unzip -q "$TP/riscv-tests.zip" -d "$TP" && mv "$TP/riscv-tests-master" "$TP/riscv-tests"
  rm -rf "$TP/riscv-tests/env"
  unzip -q "$TP/riscv-test-env.zip" -d "$TP" && mv "$TP/riscv-test-env-master" "$TP/riscv-tests/env"
fi
ISA_DIR="$TP/riscv-tests/isa"
ENV="$TP/riscv-tests/env"
OUT=results/tests/riscv-tests
mkdir -p "$OUT"
GCC=riscv64-unknown-elf-gcc
OPTS="-march=rv64imac_zicsr_zifencei -mabi=lp64 -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles"
fail=0
for suite in rv64ui rv64um rv64ua rv64uc rv64mi; do
  mkdir -p "$OUT/$suite"
  for src in "$ISA_DIR/$suite"/*.S; do
    t=$(basename "$src" .S)
    if ! $GCC $OPTS -I"$ENV/p" -I"$ISA_DIR/macros/scalar" -T"$ENV/p/link.ld" "$src" -o "$OUT/$suite/$suite-p-$t" 2> "$OUT/$suite/$t.build.log"; then
      echo "BUILD FAIL: $suite/$t"; fail=$((fail+1))
    else
      rm -f "$OUT/$suite/$t.build.log"
    fi
  done
  echo "$suite: $(find "$OUT/$suite" -type f ! -name '*.log' | wc -l) tests built"
done
echo "build failures: $fail"
