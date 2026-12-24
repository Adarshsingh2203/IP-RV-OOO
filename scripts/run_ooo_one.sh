#!/usr/bin/env bash
# Run run_tests.py against the OoO core. usage: scripts/run_ooo_one.sh <elf_dir> <out_dir> [run_tests.py args...]
cd "$(dirname "$0")/.."
source scripts/env.sh
if [ "${XINIT:-0}" = "1" ]; then export IPRV_SIM="$(pwd)/results/obj_ooo_core_xinit/sim_ooo_core"; else export IPRV_SIM="$(pwd)/results/obj_ooo_core/sim_ooo_core"; fi
python3 verification/run_tests.py "$@"
