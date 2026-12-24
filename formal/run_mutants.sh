#!/usr/bin/env bash
# Mutation sanity: every mutant must FAIL (BMC finds a counterexample). Cheap property set (P3,P6,P7,P8,L1).
cd "$(dirname "$0")/.."
H=formal/rename/rename_formal.sv
CFGM="${MUT_CFG:-NPHYS=36 NCK=2 ROB_N=16 NO_P1=1 NO_P2=1 NO_P4=1 NO_P5=1 NO_L0=1 NO_L2=1 NO_L3=1}"
MUTS=${MUT_LIST:-formal/mutants/*.sv}
DEPTH=${MUT_DEPTH:-14}
TMO=${MUT_TMO:-600}
SOLVER=${MUT_SOLVER:-bitwuzla}
PAR=${MUT_PAR:-4}
run1() {
  m=$(basename $1 .sv)
  formal/run_sby.sh mut_$m rename_formal bmc $DEPTH $SOLVER "$CFGM" $H $1 $TMO >/dev/null
  log=formal/work/mut_$m.log
  a=$(grep -oE 'failed assertion rename_formal\.[A-Za-z0-9_]+ at [^ ]+ step [0-9]+' $log | sed -E 's/failed assertion rename_formal\.//; s/ at [^ ]+ step / @step /' | tr '\n' ',')
  echo "$(cat formal/results/mut_$m.res)|${a:-none}" > formal/results/mut_$m.line
}
export -f run1; export H CFGM DEPTH TMO SOLVER
ls $MUTS | xargs -P $PAR -I{} bash -c 'run1 {}'
echo "mutant|mode|depth|solver|result|sec|failing assertion"
cat formal/results/mut_*.line
