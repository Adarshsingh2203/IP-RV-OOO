#!/usr/bin/env bash
# Generic SymbiYosys runner (yosys-slang front end).
# Usage: formal/run_sby.sh NAME TOP MODE DEPTH ENGINE "CFG list e.g. NPHYS=48 NCK=2" HARNESS.sv [RENAME_OVERRIDE.sv] [TIMEOUT_S]
# MODE: bmc|prove. Result line appended to formal/results/NAME.res: NAME|MODE|DEPTH|ENGINE|RESULT|SECONDS
set -uo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
NAME=$1; TOP=$2; MODE=$3; DEPTH=$4; ENGINE=$5; CFG=$6; HARN=$7; OVR=${8:-}; TMO=${9:-0}
W=formal/work; mkdir -p $W formal/results
SBY=$W/$NAME.sby
SDEF=""; for kv in $CFG; do SDEF="$SDEF -D CFG_$kv"; done
FILES=$(find rtl -name '*.sv' | sort | grep -E '_pkg\.sv$')
OTHER=$(find rtl -name '*.sv' | sort | grep -vE '_pkg\.sv$')
if [ -n "$OVR" ]; then
  OTHER=$(echo "$OTHER" | grep -v 'rtl/rename/iprv_rename.sv'); OTHER="$OTHER $OVR"
fi
# core-level jobs drop the TB-only files if any; harness is added last
{
  echo "[options]"
  echo "mode $MODE"
  echo "depth $DEPTH"
  echo "[engines]"
  case "$ENGINE" in abc*|aiger*) echo "$ENGINE";; *) echo "smtbmc $ENGINE";; esac
  echo "[script]"
  echo "plugin -i $YOSYS_SLANG_SO"
  echo "read_slang $SDEF --top $TOP $(for f in $FILES $OTHER $HARN; do echo -n "$(basename $f) "; done)"
  echo "prep -top $TOP"
  [ -n "${PREP_EXTRA:-}" ] && echo "$PREP_EXTRA"
  echo "[files]"
  for f in $FILES $OTHER $HARN; do echo "$PWD/$f"; done
} > $SBY
# sby [files] with duplicate basenames would clash; all RTL basenames are unique.
rm -rf $W/$NAME
S=$(date +%s)
if [ "$TMO" != "0" ]; then T="timeout $TMO"; else T=""; fi
$T sby -f $SBY > $W/$NAME.log 2>&1
RC=$?
E=$(date +%s)
if grep -q "DONE (PASS" $W/$NAME.log; then R=PASS
elif grep -q "DONE (FAIL" $W/$NAME.log; then R=FAIL
elif [ $RC -eq 124 ]; then R=TIMEOUT
else R=ERROR; fi
echo "$NAME|$MODE|$DEPTH|$ENGINE|$R|$((E-S))" | tee formal/results/$NAME.res
