#!/usr/bin/env bash
# Usage: scripts/orfs_run.sh <config.mk path (absolute or relative to ORFS flow/)> <work_dir_name> [make-goals...] [VAR=val ...]
# Runs the pinned ORFS with the system Yosys/OpenROAD. Work dir: results/orfs/<work_dir_name>
set -e
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
CFG="$1"; NAME="$2"; shift 2
cd "$FLOW_HOME"
make DESIGN_CONFIG="$CFG" YOSYS_EXE="$YOSYS_EXE" OPENROAD_EXE="$OPENROAD_EXE" \
     WORK_HOME="$IPRV_ROOT/results/orfs/$NAME" "$@"
