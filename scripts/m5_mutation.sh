#!/usr/bin/env bash
# M5 mutation sanity check: inject LSU / memory-ordering bugs and confirm the directed memory tests detect each one.
# A mutant is KILLED if any test does not report PASS or its retire trace differs from the golden trace
# (the golden trace of the unmodified RTL, which the regression already proves equal to Spike's).
# usage: scripts/m5_mutation.sh   (needs results/tests/directed/elf from scripts/m4_directed.sh)
cd "$(dirname "$0")/.."
source scripts/env.sh
TESTS="mem_fwd mem_order mem_fault_amo"
G=results/mut_gold; rm -rf $G; mkdir -p $G
declare -A TH
for t in $TESTS; do
  E=results/tests/directed/elf/$t
  riscv64-unknown-elf-objcopy -O binary $E $G/$t.bin
  TH[$t]=$(riscv64-unknown-elf-nm $E | awk '$3=="tohost"{print $1}')
  results/obj_ooo_core/sim_ooo_core +bin=$G/$t.bin +tohost=${TH[$t]} +trace=$G/$t.gold +lat=0 > $G/$t.log 2>&1
  grep -q PASS $G/$t.log || { echo "golden $t did not pass"; exit 1; }
done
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
  local killed="" t lat
  for t in $TESTS; do
    for lat in 0 3; do
      timeout 120 $D/obj/sim +bin=$G/$t.bin +tohost=${TH[$t]} +trace=$D/t.trace +lat=$lat +maxcyc=300000 > $D/run.log 2>&1
      if ! grep -q PASS $D/run.log; then killed="$killed $t@$lat(fail)"; continue; fi
      [ $lat = 0 ] && ! cmp -s $D/t.trace $G/$t.gold && killed="$killed $t@$lat(trace)"
    done
  done
  if [ -n "$killed" ]; then echo "mutation $name: KILLED by$killed"; else echo "mutation $name: SURVIVED"; fi
  rm -rf $D
}
# 1: a resolving store never flags younger loads that already started (no violation detection)
run_mut noviol lsu/iprv_lsu.sv "lq_viol_q[idx] <= 1'b1;" "lq_viol_q[idx] <= 1'b0;"
# 2: forwarding without the byte-cover check (partial overlap forwards stale/partial data)
run_mut nocover lsu/iprv_lsu.sv "m_cov = ((smask & lmask) == lmask);" "m_cov = 1'b1;"
# 3: mispredict does not roll the LQ tail back
run_mut nolqkill lsu/iprv_lsu.sv "lq_tail_q <= lq_tail_kill;" "lq_tail_q <= lq_tail_q;"
# 4: mispredict does not roll the SQ tail back
run_mut nosqkill lsu/iprv_lsu.sv "sq_tail_q <= sq_tail_kill;" "sq_tail_q <= sq_tail_q;"
# 5: wrong forwarding byte shift
run_mut fwdshift lsu/iprv_lsu.sv "sq_data_q[m_j] >> {la[2:0] - sq_addr_q[m_j][2:0], 3'b000}" "sq_data_q[m_j] >> {la[2:0], 3'b000}"
# 6: (removed) conservative mode after a replay: shown redundant, see ADR-0019
# 7: replay restarts at the instruction after the load
run_mut replaypc top/iprv_ooo_core.sv "else if (replay_commit)      flush_pc = h0.pc;" "else if (replay_commit)      flush_pc = h0.pc + 64'd4;"
# 8: stores may commit before the write response (store at head not waited for)
run_mut stnowait top/iprv_ooo_core.sv "(!h0_st || lsu_st_ok)" "(!h0_st || 1'b1)"
# 9: serial (AMO/CSR) dispatch barrier removed: younger loads may overtake a serial op
run_mut nobarrier top/iprv_ooo_core.sv "(!d_agu[0] || (afree >= 4'd1 && !ser_busy))" "(!d_agu[0] || (afree >= 4'd1))"
# 10: load exception ignored at commit (access/misaligned load retires silently)
run_mut ldexc top/iprv_ooo_core.sv "assign h0_ld_exc = h0_ld && lq_exc[0];" "assign h0_ld_exc = 1'b0;"
# Livelock freedom is structural (replay only at the ROB head, stores write before commit). Check: with the wait
# table also disabled, the violating loops must still complete (expected SURVIVED, only slower).
run_mut nowait lsu/iprv_lsu.sv "wt_q[wt_hash(replay_pc_i[8:1])] <= 1'b1;" "wt_q[wt_hash(replay_pc_i[8:1])] <= 1'b0;"
rm -rf $G
