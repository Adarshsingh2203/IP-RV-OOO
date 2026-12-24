#!/usr/bin/env bash
# Minimal klayout CLI shim over the pip klayout module (supports: -v, -zz, -rd k=v, -r script.py)
export PYTHONPATH=/mnt/d/Adarsh/VLSI/pylibs${PYTHONPATH:+:$PYTHONPATH}
script=""; defs=()
while [ $# -gt 0 ]; do
  case "$1" in
    -v) echo "KLayout 0.30.14 (pip shim)"; exit 0;;
    -rd) defs+=("$2"); shift 2;;
    -r) script="$2"; shift 2;;
    *) shift;;
  esac
done
[ -z "$script" ] && exit 0
exec python3 - "$script" "${defs[@]}" <<'PY'
import sys
script = sys.argv[1]
g = {"__name__": "__main__", "__file__": script}
for kv in sys.argv[2:]:
    k, v = kv.split("=", 1)
    g[k] = v
exec(compile(open(script).read(), script, "exec"), g)
PY
