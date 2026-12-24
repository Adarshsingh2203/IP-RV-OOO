#!/usr/bin/env bash
# usage: m9_metrics.sh <tag>  -> per-stage setup WNS/TNS, instance area, power from ORFS stage JSON logs
d=~/eda/projects/IP-RV-OOO/results/orfs/$1/logs/sky130hd/iprv_ooo_core/base
for f in $d/*.json; do
  echo "== $(basename $f .json)"
  grep -E 'timing__setup__(ws|tns)"|timing__hold__ws"|design__instance__area"|design__instance__utilization"|power__total"|route__drc_errors"|clock__skew__setup"' "$f" | tr -d '\t,' | sed 's/^/  /'
done
