#!/usr/bin/env python3
"""Aggregate OpenSTA endpoint slacks by register-array name and describe the worst path (SYN tier)."""
import re, sys, collections

ep_file, path_file = sys.argv[1], sys.argv[2]
groups = collections.OrderedDict()
n_ep = 0
for line in open(ep_file):
    m = re.match(r"^(\S+)/D \(\S+\)\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)", line) or \
        re.match(r"^(\S+?)(?:/\S+)? \(\S+\)\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)", line)
    if not m:
        continue
    name, slack = m.group(1), float(m.group(4))
    n_ep += 1
    key = re.sub(r"\[\d+\]", "[]", name)
    key = re.sub(r"\$_.*", "", key)
    g = groups.setdefault(key, [slack, 0])
    g[0] = min(g[0], slack)
    g[1] += 1

print(f"endpoints analysed: {n_ep}")
print()
print("| rank | endpoint register group | worst slack (ns) | endpoints |")
print("|---|---|---|---|")
for i, (k, (s, c)) in enumerate(sorted(groups.items(), key=lambda kv: kv[1][0])[:15], 1):
    print(f"| {i} | `{k}` | {s:.2f} | {c} |")

txt = open(path_file).read()
w = txt.split("worst setup path")[1] if "worst setup path" in txt else txt
w = w.split("Startpoint")[1].split("slack")[0]
cells = re.findall(r"^\s*(\d+)\s+([\d.]+)\s+([\d.]+)\s+[v^]\s+(\S+)\s+\((\S+)\)", w, re.M)
tot = float(cells[-1][2]) if cells else 0.0
hi = sorted(((float(d), int(f), n, t) for f, d, a, n, t in cells), reverse=True)[:5]
fo_delay = sum(float(d) for f, d, a, n, t in cells if int(f) >= 20)
print()
print(f"worst path: {len(cells)} cells, arrival {tot:.1f} ns; cells driving fanout>=20 contribute {fo_delay:.1f} ns "
      f"({100*fo_delay/tot if tot else 0:.0f}%)")
print("largest single-stage delays: " + ", ".join(f"{d:.1f} ns (fo={f}, {t})" for d, f, n, t in hi))
