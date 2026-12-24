#!/usr/bin/env bash
# Mutation sanity check for the invariant monitors: inject known rename/free-list bugs and confirm that the
# simulator reports an INVARIANT CHECK FAILURE (or lock-step mismatch). usage: scripts/m3_mutation.sh
cd "$(dirname "$0")/.."
source scripts/env.sh
ELF=results/tests/riscv-tests/rv64ui/rv64ui-p-add
BIN=results/mut_add.bin
riscv64-unknown-elf-objcopy -O binary $ELF $BIN
TH=$(riscv64-unknown-elf-nm $ELF | awk '$3=="tohost"{print $1}')
run_mut() {
  local name="$1" file="$2" from="$3" to="$4"
  local D=results/mut_$name
  rm -rf $D; mkdir -p $D/rtl; cp -r rtl/* $D/rtl/
  python3 - "$D/rtl/$file" "$from" "$to" <<'EOF'
import sys
p, a, b = sys.argv[1:4]
s = open(p).read()
assert a in s, "mutation anchor not found"
open(p, "w").write(s.replace(a, b, 1))
EOF
  local FILES PKG REST
  mapfile -t FILES < <(find $D/rtl -name '*.sv' | sort)
  PKG=$(printf '%s\n' "${FILES[@]}" | grep -E '_pkg\.sv$' | tr '\n' ' ')
  REST=$(printf '%s\n' "${FILES[@]}" | grep -vE '_pkg\.sv$' | grep -v iprv_ref_core | tr '\n' ' ')
  verilator --cc --exe --build -j 8 -O2 -Wno-fatal --top-module iprv_ooo_core -Mdir $D/obj -o sim verilator.vlt \
    $PKG $REST "$(pwd)/tb/tb_ooo_core.cpp" > $D/build.log 2>&1 || { echo "$name: BUILD FAILED"; return; }
  echo "--- mutation $name:"; $D/obj/sim +bin=$BIN +tohost=$TH +trace=$D/t.trace +maxcyc=200000 2>&1 | tail -n 3
  rm -rf $D/obj
}
# 1: stale register is not returned to the free list at commit (leak)
run_mut leak rename/iprv_rename.sv "ring_q[cpt_q[5:0]]  <= cmt_stale_i[0];" "ring_q[cpt_q[5:0]]  <= cmt_pdst_i[0];"
# 2: flush does not restore the speculative RAT
run_mut rat rename/iprv_rename.sv "for (int i = 0; i < 32; i++) spec_q[i] <= arat_q[i];" "for (int i = 6; i < 32; i++) spec_q[i] <= arat_q[i];"
# 3: flush forgets to return in-flight registers (free-list head not rolled back)
run_mut head rename/iprv_rename.sv "head_q <= cpt_q + 7'(c_dst[0]) + 7'(c_dst[1]);" "head_q <= head_q + 7'(a0) + 7'(a1);"
rm -f $BIN
