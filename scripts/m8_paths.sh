#!/usr/bin/env bash
# M8 critical-path list: worst slack per endpoint structure + anatomy of the worst path. usage: scripts/m8_paths.sh <tag>
# SYN tier: ideal clock, no wire RC, NO buffering/sizing repair (fanout-heavy nets are penalised heavily).
cd "$(dirname "$0")/.."
source scripts/env.sh
TAG="${1:?tag}"
R=results/orfs/$TAG/results/sky130hd/iprv_ooo_core/base
LIB=$FLOW_HOME/platforms/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
cat > results/orfs/$TAG/m8_paths.tcl <<EOF
read_liberty $LIB
read_verilog $R/1_2_yosys.v
link_design iprv_ooo_core
read_sdc $R/1_2_yosys.sdc
report_checks -path_delay max -group_path_count 20000 -unique_paths_to_endpoint -format end
exit
EOF
sta -no_init -exit results/orfs/$TAG/m8_paths.tcl > results/orfs/$TAG/m8_endpoints.txt 2>&1
python3 scripts/m8_paths.py results/orfs/$TAG/m8_endpoints.txt results/orfs/$TAG/m8_sta.txt | tee results/orfs/$TAG/m8_critical_paths.md
