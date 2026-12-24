#!/usr/bin/env bash
# Install the KLayout Python module (no root) into D:\Adarsh\VLSI\pylibs and check it.
set -e
L=/mnt/d/Adarsh/VLSI/pylibs
mkdir -p "$L"
pip install --break-system-packages --target "$L" klayout 2>&1 | tail -3
PYTHONPATH="$L" python3 -c 'import klayout.db as d; print("klayout python module OK", d.__version__ if hasattr(d, "__version__") else "")'
ls "$L"; ls "$L/bin" 2>/dev/null || true
sed -n 660,700p ~/eda/ORFS/flow/Makefile
