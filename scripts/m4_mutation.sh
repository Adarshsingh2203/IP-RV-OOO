#!/usr/bin/env bash
# M4 mutation sanity check: inject speculation-recovery bugs and confirm the self-checking speculative-interrupt
# test (or an invariant monitor) detects each one. A mutant is KILLED if the run does not report PASS.
# usage: scripts/m4_mutation.sh
cd "$(dirname "$0")/.."
source scripts/env.sh
ELF=results/tests/directed/elf/selfchk_irq_spec
BIN=results/mut_spec.bin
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
  [ $? -eq 0 ] || { echo "$name: ANCHOR NOT FOUND"; return; }
  local FILES PKG REST
  mapfile -t FILES < <(find $D/rtl -name '*.sv' | sort)
  PKG=$(printf '%s\n' "${FILES[@]}" | grep -E '_pkg\.sv$' | tr '\n' ' ')
  REST=$(printf '%s\n' "${FILES[@]}" | grep -vE '_pkg\.sv$' | grep -v iprv_ref_core | tr '\n' ' ')
  verilator --cc --exe --build -j 8 -O2 -Wno-fatal --top-module iprv_ooo_core -Mdir $D/obj -o sim verilator.vlt \
    $PKG $REST "$(pwd)/tb/tb_ooo_core.cpp" > $D/build.log 2>&1 || { echo "$name: BUILD FAILED"; return; }
  echo "--- mutation $name:"; $D/obj/sim +bin=$BIN +tohost=$TH +trace=$D/t.trace +maxcyc=400000 2>&1 | tail -n 2
  rm -rf $D/obj
}
# 1: checkpoint restore does not roll the free-list head back (leaks squashed pregs)
run_mut ckhead rename/iprv_rename.sv "head_q <= ck_head_q[ck_rest_id_i];" "head_q <= head_q;"
# 2: spec RAT not restored from the checkpoint on a mispredict
run_mut ckrat rename/iprv_rename.sv "spec_q[i] <= ck_rat_q[ck_rest_id_i][i];" "spec_q[i] <= spec_q[i];"
# 3: a squashed (younger) MUL/DIV result is still broadcast
run_mut mdkill top/iprv_ooo_core.sv "md_done && !md_kill_q && !flush && !md_young &&" "md_done && !md_kill_q && !flush &&"
# 4: ROB tail rollback keeps one wrong-path entry
run_mut robtail top/iprv_ooo_core.sv "rob_tail_q <= rob_head_q + 7'(br_age) + 7'd1;" "rob_tail_q <= rob_head_q + 7'(br_age) + 7'd2;"
# 5: integer issue-queue entries younger than the branch are not squashed
run_mut iqkill top/iprv_ooo_core.sv "for (int i = 0; i < IQI_N; i++) if (kill_ii[i]) ii_v[i] <= 1'b0;" "for (int i = 0; i < 0; i++) if (kill_ii[i]) ii_v[i] <= 1'b0;"
rm -f $BIN
