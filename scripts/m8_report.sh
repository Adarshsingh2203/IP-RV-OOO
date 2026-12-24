#!/usr/bin/env bash
# M8 SYN-tier report: cell count/area from Yosys stat and ideal-wire (no parasitics) STA on the mapped netlist.
# usage: scripts/m8_report.sh <tag>      writes results/orfs/<tag>/m8_sta.txt
cd "$(dirname "$0")/.."
source scripts/env.sh
TAG="${1:?tag}"
R=results/orfs/$TAG/results/sky130hd/iprv_ooo_core/base
S=results/orfs/$TAG/reports/sky130hd/iprv_ooo_core/base/synth_stat.txt
LIB=$FLOW_HOME/platforms/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
OUT=results/orfs/$TAG/m8_sta.txt
grep -E 'Number of cells|Chip area|sequential' "$S" | head -5
cat > results/orfs/$TAG/m8_sta.tcl <<EOF
read_liberty $LIB
read_verilog $R/1_2_yosys.v
link_design iprv_ooo_core
read_sdc $R/1_2_yosys.sdc
puts "=== worst setup path (SYN tier: ideal clock, no wire parasitics) ==="
report_checks -path_delay max -group_path_count 1 -format full -fields {fanout} -digits 3
puts "=== tns/wns ==="
report_tns
report_wns
puts "=== top 15 endpoints by slack ==="
report_checks -path_delay max -group_path_count 15 -unique_paths_to_endpoint -format end
puts "=== power (default activity, SYN tier) ==="
report_power
exit
EOF
sta -no_init -exit results/orfs/$TAG/m8_sta.tcl > "$OUT" 2>&1
grep -E 'slack|wns|tns|Total' "$OUT" | head -20
