#!/usr/bin/env python3
"""Run ELF tests on Spike and the RTL simulator and compare traces.

usage: run_tests.py <elf_dir> <out_dir> [--lat 0,3] [--jobs 8] [--filter regex]
"""
import argparse
import concurrent.futures as cf
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(__file__))
from compare_trace import compare  # noqa: E402

ISA = "rv64imac_zicsr_zifencei_zicntr_zihpm"
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
# Tests that exercise features outside the M+U/no-PMP/no-Sdtrig/fixed-misa profile (see reports/m2_review.md)
EXCLUDED = {
    "rv64ui-p-ma_data": "needs HW misaligned access; ISA spec traps instead",
    "rv64mi-p-ma_fetch": "writes misa to clear C; misa is fixed",
    "rv64mi-p-breakpoint": "needs Sdtrig",
    "rv64mi-p-pmpaddr": "needs PMP",
}
SIM = os.environ.get("IPRV_SIM") or os.path.join(ROOT, "results/obj_ref_core/sim_ref_core")


def sh(cmd, timeout=600):
    return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)


def tohost_addr(elf):
    out = sh(["riscv64-unknown-elf-nm", elf]).stdout
    for ln in out.splitlines():
        p = ln.split()
        if len(p) == 3 and p[2] == "tohost":
            return p[0]
    return None


def run_one(elf, outdir, lats, maxcyc):
    name = os.path.basename(elf)
    base = os.path.join(outdir, name)
    res = {"name": name, "status": "PASS", "detail": ""}
    selfcheck = name.startswith("selfchk_")  # RTL-only: result is the program's own tohost pass/fail
    sp_log = base + ".spike.log"
    if not selfcheck:
        r = sh(["spike", f"--isa={ISA}", "--priv=mu", "--pmpregions=0", "--triggers=0", "--instructions=20000000", "-l", "--log-commits",
                f"--log={sp_log}", elf], timeout=300)
        res["spike_rc"] = r.returncode
        if r.returncode != 0:
            res["status"] = "SPIKE_FAIL"
            res["detail"] = f"spike exit code {r.returncode}"
            return res
    binf = base + ".bin"
    sh(["riscv64-unknown-elf-objcopy", "-O", "binary", elf, binf])
    th = tohost_addr(elf)
    for lat in lats:
        tr = f"{base}.lat{lat}.trace"
        r = sh([SIM, f"+bin={binf}", f"+tohost={th}", f"+trace={tr}", f"+lat={lat}", f"+seed={abs(hash(name)) % 9999}",
                f"+maxcyc={maxcyc}"] + os.environ.get("VERILATOR_RAND_ARGS", "").split(), timeout=900)
        line = r.stdout.strip().splitlines()[-1] if r.stdout.strip() else ""
        if "PASS" not in line:
            res["status"] = "RTL_FAIL"
            res["detail"] = f"lat={lat}: {line}"
            return res
        if selfcheck:
            res["detail"] = f"lat={lat}: self-check PASS (no Spike comparison)"
            continue
        ok, msg = compare(sp_log, tr)
        if not ok:
            res["status"] = "MISMATCH"
            res["detail"] = f"lat={lat}: {msg}"
            return res
        res["detail"] = f"lat={lat}: {msg}"
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("elf_dir")
    ap.add_argument("out_dir")
    ap.add_argument("--lat", default="0,3")
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--filter", default=".*")
    ap.add_argument("--maxcyc", type=int, default=20000000)
    a = ap.parse_args()
    os.makedirs(a.out_dir, exist_ok=True)
    lats = [int(x) for x in a.lat.split(",")]
    elfs = sorted(os.path.join(a.elf_dir, f) for f in os.listdir(a.elf_dir)
                  if not f.endswith((".dump", ".bin", ".log", ".trace")) and re.search(a.filter, f)
                  and f not in EXCLUDED)
    results = []
    with cf.ThreadPoolExecutor(a.jobs) as ex:
        for res in ex.map(lambda e: run_one(e, a.out_dir, lats, a.maxcyc), elfs):
            results.append(res)
            print(f"[{res['status']:10s}] {res['name']:32s} {res['detail'].splitlines()[0] if res['detail'] else ''}",
                  flush=True)
    npass = sum(r["status"] == "PASS" for r in results)
    print(f"SUMMARY: {npass}/{len(results)} PASS")
    for r in results:
        if r["status"] != "PASS":
            print(f"--- {r['name']} {r['status']}\n{r['detail']}")
    sys.exit(0 if npass == len(results) else 1)


if __name__ == "__main__":
    main()
