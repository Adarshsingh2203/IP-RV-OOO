#!/usr/bin/env bash
# Build the riscv-tests benchmark set (bare metal, RV64IMAC) into results/bench/elf.
# The HTIF console and the cycle/instret CSR reads of the stock syscalls.c are patched out (sed on a copy)
# so each benchmark only signals pass/fail through tohost; the third_party sources are not modified.
cd "$(dirname "$0")/.."
shopt -s nullglob
source scripts/env.sh
B=third_party/riscv-tests/benchmarks
OUT=results/bench; rm -rf "$OUT"; mkdir -p "$OUT/elf" "$OUT/rt"
sed -e 's/tohost = (uintptr_t)magic_mem;//' -e 's/while (fromhost == 0)/while (0)/' \
    -e 's/READ_CTR(mcycle);//' -e 's/READ_CTR(minstret);//' $B/common/syscalls.c > $OUT/rt/syscalls.c
OPTS="-U_FORTIFY_SOURCE -DPREALLOCATE=1 -mcmodel=medany -static -std=gnu99 -O2 -ffast-math -fno-common -fno-builtin-printf -fno-tree-loop-distribute-patterns -Wno-implicit-int -Wno-implicit-function-declaration -march=rv64imac_zicsr_zifencei -mabi=lp64"
for b in ${BENCHES:-dhrystone median qsort towers rsort multiply memcpy vvadd}; do  # mm/spmv need FP (no soft-float libgcc)
  mkdir -p "$OUT/src/$b"; cp $B/$b/* "$OUT/src/$b/"
  # dhrystone times itself with mcycle and re-runs x10 if "too small": make it a fixed 500-iteration run
  [ -f "$OUT/src/$b/dhrystone.h" ] && sed -i -e 's/Begin_Time = read_csr(mcycle)/Begin_Time = 0/' -e 's/End_Time = read_csr(mcycle)/End_Time = 1000000000/' "$OUT/src/$b/dhrystone.h"
  riscv64-unknown-elf-gcc -I third_party/riscv-tests/env -I $B/common -I $OUT/src/$b $OPTS -o "$OUT/elf/$b" \
    $OUT/src/$b/*.c $OUT/src/$b/*.S $OUT/rt/syscalls.c $B/common/crt.S -static -nostdlib -nostartfiles -lm -lgcc -T $B/common/test.ld 2> "$OUT/$b.build.log" \
    || { echo "BUILD FAIL $b"; head -5 "$OUT/$b.build.log"; continue; }
  echo "built $b"
done
