#!/usr/bin/env bash
# usage: m9_prog.sh <tag>  -> latest ORFS log stage and tail
d=~/eda/projects/IP-RV-OOO/results/orfs/$1/logs/sky130hd/iprv_ooo_core/base
f=$(ls -t $d | head -1)
echo "$f"; tail -n 4 "$d/$f"
