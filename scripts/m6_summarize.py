#!/usr/bin/env python3
"""Summarise results/m6/*.txt into markdown tables (geomean IPC, mispredict rate) written to stdout."""
import glob
import math
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "results", "m6")
pat = re.compile(r"^(\w+) lat=(\d+): .*?(PASS|FAIL).*?retired=(\d+).*?cycles=(\d+) IPC=([\d.]+) br=(\d+) mispred=(\d+)")


def load(tag):
    d = {}
    for ln in open(os.path.join(ROOT, tag + ".txt")):
        m = pat.match(ln)
        if m:
            n, lat, st, ret, cyc, ipc, br, mp = m.groups()
            d[(n, int(lat))] = dict(st=st, ret=int(ret), cyc=int(cyc), ipc=float(ipc), br=int(br), mp=int(mp))
    return d


def gm(xs):
    return math.exp(sum(math.log(x) for x in xs) / len(xs)) if xs else float("nan")


tags = sorted((os.path.basename(f)[:-4] for f in glob.glob(os.path.join(ROOT, "*.txt"))), key=lambda t: (t != "base", t))
base = load("base")
print("| config | all PASS | geomean IPC lat0 | geomean IPC lat3 | vs base lat0 | vs base lat3 | mispredict/1k insts (lat0) |")
print("|---|---|---|---|---|---|---|")
for t in tags:
    d = load(t)
    ok = all(v["st"] == "PASS" for v in d.values()) and len(d) == 16
    g0 = gm([v["ipc"] for (n, l), v in d.items() if l == 0])
    g3 = gm([v["ipc"] for (n, l), v in d.items() if l == 3])
    b0 = gm([v["ipc"] for (n, l), v in base.items() if l == 0])
    b3 = gm([v["ipc"] for (n, l), v in base.items() if l == 3])
    mp = 1000.0 * sum(v["mp"] for (n, l), v in d.items() if l == 0) / max(1, sum(v["ret"] for (n, l), v in d.items() if l == 0))
    print(f"| {t} | {'yes' if ok else 'NO'} | {g0:.3f} | {g3:.3f} | {100*(g0/b0-1):+.1f}% | {100*(g3/b3-1):+.1f}% | {mp:.1f} |")
print()
names = sorted({n for (n, l) in base})
print("Per-benchmark IPC at lat 0 (mispredict rate %):")
print("| config | " + " | ".join(names) + " |")
print("|---|" + "---|" * len(names))
for t in tags:
    d = load(t)
    row = []
    for n in names:
        v = d.get((n, 0))
        row.append(f"{v['ipc']:.3f} ({100*v['mp']/max(1,v['br']):.1f}%)" if v else "-")
    print(f"| {t} | " + " | ".join(row) + " |")
