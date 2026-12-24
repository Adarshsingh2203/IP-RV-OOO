#!/usr/bin/env bash
# Per-module area/cell table from a hierarchical ORFS synth stat. usage: scripts/m8_modarea.sh <tag>
cd ~/eda/projects/IP-RV-OOO/results/orfs/${1:?tag}/reports/sky130hd/iprv_ooo_core/base
python3 - <<'PY'
import re
t=open('synth_stat.txt').read()
# split per module blocks "=== name ===" ; take 'Chip area for module' lines
for m in re.finditer(r"Chip area for module '\\?([^']+)': ([0-9.eE+]+)", t):
    print(f"{m.group(1):40s} {float(m.group(2)):12.0f}")
i=t.find('design hierarchy')
print(t[i:i+3000] if i>=0 else 'no hierarchy summary')
PY
