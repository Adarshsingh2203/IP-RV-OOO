#!/usr/bin/env python3
"""M8 SYN-tier summary table across all ORFS synth runs in results/orfs. Runs scripts/m8_report.sh where STA is missing."""
import os, re, subprocess, sys

root = os.path.join(os.path.dirname(__file__), "..")
orfs = os.path.join(root, "results", "orfs")
rows = []
for tag in sorted(os.listdir(orfs)):
    stat = os.path.join(orfs, tag, "reports", "sky130hd", "iprv_ooo_core", "base", "synth_stat.txt")
    if not os.path.exists(stat) or tag.startswith("m0"):
        continue
    sta = os.path.join(orfs, tag, "m8_sta.txt")
    if not os.path.exists(sta):
        subprocess.run(["bash", os.path.join(root, "scripts", "m8_report.sh"), tag], cwd=root,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    t = open(stat).read()
    area = float(re.search(r"Chip area for module '\\?iprv_ooo_core': ([\d.]+)", t).group(1))
    seq = float(re.search(r"used for sequential elements: ([\d.]+)", t).group(1))
    cells = re.findall(r"^\s*(\d+)\s+\S+\s+\d+\s+\S+\s+sky130_fd_sc_hd__(\w+)", t, re.M)
    ncell = sum(int(n) for n, _ in cells)
    nff = sum(int(n) for n, c in cells if re.match(r"(e?df|sdf|dlx|dfr|dfs)", c))
    wns = "n/a"
    if os.path.exists(sta):
        m = re.search(r"^wns max\s+([-\d.]+)", open(sta).read(), re.M)
        wns = m.group(1) if m else "n/a"
    rows.append((tag, area / 1e6, seq / 1e6, ncell, nff, wns))

print("| run | area (mm2) | of which seq (mm2) | cells | flops | raw WNS @20 ns (ns) |")
print("|---|---|---|---|---|---|")
for r in rows:
    print(f"| {r[0]} | {r[1]:.3f} | {r[2]:.3f} | {r[3]} | {r[4]} | {r[5]} |")
