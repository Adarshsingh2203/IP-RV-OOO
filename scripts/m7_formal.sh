#!/usr/bin/env bash
# M7 formal driver. Runs all formal jobs and prints a PASS/FAIL table.
#   bash scripts/m7_formal.sh                      # everything (long: ~3 h wall, jobs run in parallel)
#   STAGES="mut" bash scripts/m7_formal.sh         # subset of: prove bmc mut core
# Mutants are EXPECTED to FAIL (a counterexample = the formal setup catches the injected bug).
# prove_p2 / prove_p4 are known to time out (k-induction not closed): reported as BOUNDED in reports/m7_formal.md.
cd "$(dirname "$0")/.."
STAGES=${STAGES:-"prove bmc mut core"}
H=formal/rename/rename_formal.sv
B="NPHYS=36 NCK=2 ROB_N=16"
R=formal/run_sby.sh
mkdir -p formal/results
has() { [[ " $STAGES " == *" $1 "* ]]; }

if has prove; then
  # k-induction (sby k=2: asserts are sampled one cycle late), FLN=4, NCK=2, solver bitwuzla
  $R prove_core rename_formal prove 2 bitwuzla "$B NO_P1=1 NO_P2=1 NO_P4=1 NO_P5=1 NO_P6=1 NO_P7=1" $H "" 3000 >/dev/null &
  $R prove_p1   rename_formal prove 2 bitwuzla "$B NO_P2=1 NO_P4=1 NO_P5=1 NO_P6=1 NO_P7=1" $H "" 3000 >/dev/null &
  $R prove_p67  rename_formal prove 2 bitwuzla "$B NO_P1=1 NO_P2=1 NO_P4=1 NO_P5=1" $H "" 3000 >/dev/null &
  wait
  $R prove_p5   rename_formal prove 2 bitwuzla "$B NO_P1=1 NO_P2=1 NO_P4=1 NO_P6=1 NO_P7=1" $H "" 3000 >/dev/null &
  $R prove_p2   rename_formal prove 2 bitwuzla "$B NO_P1=1 NO_P4=1 NO_P5=1 NO_P6=1 NO_P7=1" $H "" 2400 >/dev/null &
  $R prove_p4   rename_formal prove 2 bitwuzla "$B NO_P1=1 NO_P2=1 NO_P5=1 NO_P6=1 NO_P7=1" $H "" 2400 >/dev/null &
  wait
fi
if has bmc; then
  # all properties except pairwise P1 (covered by ghost certificate L0); reaches only ~5 steps
  $R bmc_all16 rename_formal bmc 16 bitwuzla "$B NO_P1=1" $H "" 1800 >/dev/null
fi
if has mut; then
  rm -f formal/results/mut_*
  MUT_CFG="$B NO_P1=1 NO_P2=1 NO_P4=1 NO_P5=1 NO_L0=1" MUT_DEPTH=12 MUT_TMO=900 MUT_PAR=4 \
    bash formal/run_mutants.sh > formal/results/mut_run.out 2>&1
fi
if has core; then
  PREP_EXTRA=memory_map $R core_bmc core_formal bmc 40 bitwuzla \
    "NPHYS=64 NCK=2 ROB_N=8 IQI_N=4 IQM_N=2 IQA_N=4" formal/core/core_formal.sv "" 1500 >/dev/null
fi

echo
echo "=== M7 formal results (name|mode|depth|solver|result|seconds[|failing assertions]) ==="
for f in formal/results/prove_*.res formal/results/bmc_all16.res formal/results/core_bmc.res formal/results/mut_*.line; do
  [ -f "$f" ] && cat "$f"
done
if [ -f formal/work/core_bmc.log ]; then
  echo "core_bmc: $(grep -oE 'Checking assertions in step [0-9]+' formal/work/core_bmc.log | tail -1) (earlier steps completed without failure)"
fi
echo "Legend: prove_*/bmc_*/core: PASS = holds, TIMEOUT = unresolved (BOUNDED only up to the last completed step)."
echo "        mut_*: FAIL = bug caught (expected); PASS/TIMEOUT = bug NOT caught."
