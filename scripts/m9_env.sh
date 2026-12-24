#!/usr/bin/env bash
echo "klayout: $(command -v klayout || echo none)"
ls ~/eda/oss-cad-suite/bin 2>/dev/null | grep -i -E 'klayout|magic|eqy|netgen' | tr '\n' ' '; echo
python3 -c "import klayout.db as d; print('pip klayout', d.__version__ if hasattr(d,'__version__') else 'ok')" 2>&1 | tail -1
pip --version 2>&1 | head -1
echo "openroad write_gds:"; echo 'puts [info commands write_gds]' | openroad -no_init -exit 2>&1 | tail -2
grep -n 'KLAYOUT' ~/eda/ORFS/flow/scripts/variables.mk ~/eda/ORFS/flow/scripts/*.mk 2>/dev/null | head -8
ls ~/eda/ORFS/flow/platforms/sky130hd/*.gds ~/eda/ORFS/flow/platforms/sky130hd/gds 2>/dev/null | head -3
df -h /mnt/d | tail -1; free -m | sed -n 2p; nproc
