"""Generates docs/images/block_diagram.png (core block diagram). Run: python make_block_diagram.py"""
import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch

fig, ax = plt.subplots(figsize=(18, 11.4))
ax.set_xlim(0, 180)
ax.set_ylim(-1, 113)
ax.axis("off")

GROUPS = {
    "fe": "#e8f0fe", "rn": "#e6f4ea", "rt": "#fef3e0", "rf": "#f3e8fd",
    "iq": "#e0f7fa", "ex": "#fdecea", "ls": "#fff8e1",
}
EDGE = "#37474f"


def group(x1, y1, x2, y2, label, key):
    ax.add_patch(FancyBboxPatch((x1, y1), x2 - x1, y2 - y1, boxstyle="round,pad=0,rounding_size=1.5",
                                fc=GROUPS[key], ec="#90a4ae", lw=1.4, ls="--", zorder=0))
    ax.text(x1 + 1.5, y2 - 2.6, label, fontsize=11, fontweight="bold", color="#455a64", va="center", zorder=2)


def box(x, y, w, h, text, fc="white", fs=10, bold=False):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0,rounding_size=0.8",
                                fc=fc, ec=EDGE, lw=1.4, zorder=2))
    ax.text(x + w / 2, y + h / 2, text, ha="center", va="center", fontsize=fs,
            fontweight="bold" if bold else "normal", zorder=3, linespacing=1.25)


def arrow(pts, text=None, both=False, tpos=0.5, toff=(0, 1.2), color=EDGE, fs=8.5):
    for a, b in zip(pts[:-2], pts[1:-1]):
        ax.plot([a[0], b[0]], [a[1], b[1]], color=color, lw=1.6, zorder=1, solid_capstyle="round")
    ax.plot([pts[-2][0], pts[-1][0]], [pts[-2][1], pts[-1][1]], alpha=0)
    ax.add_patch(FancyArrowPatch(pts[-2], pts[-1], arrowstyle="<|-|>" if both else "-|>", mutation_scale=14,
                                 color=color, lw=1.6, shrinkA=0, shrinkB=0, zorder=4))
    if text:
        a, b = pts[0], pts[-1]
        ax.text(a[0] + (b[0] - a[0]) * tpos + toff[0], a[1] + (b[1] - a[1]) * tpos + toff[1], text,
                fontsize=fs, ha="center", va="center", color="#263238", zorder=5, style="italic",
                bbox=dict(fc="white", ec="none", pad=0.6, alpha=0.85))


ax.text(90, 111.5, "IP-RV-OOO  -  2-wide out-of-order RV64IMAC core", fontsize=18, fontweight="bold",
        ha="center", color="#263238")

# ---- groups ----
group(2, 56, 50, 97, "FRONTEND", "fe")
group(54, 56, 90, 97, "RENAME / DISPATCH", "rn")
group(94, 56, 132, 97, "RETIREMENT", "rt")
group(2, 18, 50, 54, "REGISTER FILE", "rf")
group(54, 18, 90, 54, "ISSUE", "iq")
group(94, 18, 132, 54, "EXECUTE", "ex")
group(136, 18, 178, 54, "LOAD / STORE UNIT", "ls")

# ---- frontend ----
box(3, 101, 22, 8, "Instruction\nmemory I/F", "#cfd8dc", bold=True)
box(5, 79, 20, 10, "PC generation\n+ fetch", bold=True)
box(28, 79, 19, 10, "Branch predictor\nTAGE-lite, BTB,\nRAS", fs=9)
box(5, 61, 20, 10, "Fetch buffer\n+ RVC expand", fs=9.5)
box(28, 61, 19, 10, "2-wide\ndecode", bold=True)
# ---- rename / dispatch ----
box(57, 80, 30, 9, "Rename\nspeculative RAT / ARAT", fs=9.5)
box(57, 69, 30, 8, "Free list +\nbranch checkpoints", fs=9.5)
box(57, 59, 30, 7, "Dispatch", bold=True)
# ---- retirement ----
box(97, 79, 32, 10, "Commit / CSR / traps\nprecise exceptions, WFI", fs=9.5)
box(97, 62, 32, 12, "Reorder buffer\n64 entries, in-order retire", fs=9.5, bold=True)
box(136, 80, 40, 10, "Interrupts\nMSIP / MTIP / MEIP", "#cfd8dc", bold=True)
# ---- register file / issue / execute / lsu ----
box(6, 28, 40, 18, "Physical register file\n96 x 64-bit", bold=True)
box(57, 40, 30, 8, "INT issue queue (16)", fs=9.5)
box(57, 30.5, 30, 8, "MUL/DIV queue (4)", fs=9.5)
box(57, 21, 30, 8, "AGU queue (8)", fs=9.5)
box(97, 40, 32, 8, "2x integer ALU\n+ branch unit", fs=9.5)
box(97, 30.5, 32, 8, "Multiplier / divider", fs=9.5)
box(97, 21, 32, 8, "Address generation", fs=9.5)
box(139, 40, 36, 8, "Load queue", fs=9.5)
box(139, 30.5, 36, 8, "Store queue", fs=9.5)
box(139, 21, 36, 8, "Forwarding, ordering check,\nreplay", fs=8.5)
box(136, 0.5, 42, 7, "Data memory I/F", "#cfd8dc", bold=True)
box(2, 6, 131, 6, "Result broadcast / bypass network", "#ffe0b2", fs=11, bold=True)

# ---- arrows: frontend ----
arrow([(12, 101), (12, 89)], "fetch", toff=(4, 4.5))
arrow([(25, 84), (28, 84)], both=True)
arrow([(15, 79), (15, 71)])
arrow([(25, 66), (28, 66)])
arrow([(47, 66), (52, 66), (52, 84.5), (57, 84.5)])
arrow([(72, 80), (72, 77)])
arrow([(72, 69), (72, 66)])
arrow([(87, 63.5), (97, 63.5)], "allocate", toff=(0, 2.2))
arrow([(113, 74), (113, 79)], "retire", toff=(6, 0))
arrow([(136, 85), (129, 85)])
arrow([(125, 89), (125, 99.5), (24, 99.5), (24, 89)])
ax.text(75, 101.2, "redirect: mispredict / trap / interrupt / fence.i", fontsize=9, ha="center",
        style="italic", color="#263238")
# ---- arrows: backend ----
arrow([(72, 59), (72, 48)], "dispatch", toff=(7, 0))
arrow([(87, 44), (97, 44)])
arrow([(87, 34.5), (97, 34.5)])
arrow([(87, 25), (97, 25)])
arrow([(46, 37), (57, 37)], "operands", both=True, toff=(0, 2.2))
arrow([(129, 25), (139, 25)], "address", toff=(0, 2.2))
arrow([(113, 18), (113, 12)], "results", toff=(7, 0))
arrow([(72, 12), (72, 18)], "wakeup", toff=(7, 0))
arrow([(26, 12), (26, 28)], "write-back", toff=(8, 0))
arrow([(131, 12), (131, 68), (129, 68)])
ax.text(131, 15, "complete", fontsize=8.5, ha="right", style="italic", color="#263238", rotation=90, va="bottom")
arrow([(140, 18), (140, 9), (133, 9)], "load data", toff=(2, 2.2))
arrow([(157, 21), (157, 7.5)], "load / store", toff=(8, 0))

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "block_diagram.png")
fig.savefig(out, dpi=140, bbox_inches="tight", facecolor="white")
print(out)
