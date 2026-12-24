#!/usr/bin/env bash
# Re-stamp a run's artifacts in ORFS stage order so make resumes instead of re-synthesizing. usage: m9_restamp.sh <tag>
cd ~/eda/projects/IP-RV-OOO/results/orfs/$1 || exit 1
find objects -type f -exec touch {} + ; sleep 1
cd results/sky130hd/iprv_ooo_core/base || exit 1
for f in clock_period.txt mem.json 1_1_yosys_canonicalize.rtlil 1_2_yosys.v 1_2_yosys.sdc 1_synth.odb 1_synth.sdc \
  2_1_floorplan.odb 2_1_floorplan.sdc 2_2_floorplan_macro.odb 2_3_floorplan_tapcell.odb 2_4_floorplan_pdn.odb 2_floorplan.odb 2_floorplan.sdc \
  3_1_place_gp_skip_io.odb 3_2_place_iop.odb 3_3_place_gp.odb 3_4_place_resized.odb 3_5_place_dp.odb 3_place.odb 3_place.sdc \
  4_1_cts.odb 4_cts.odb 4_cts.sdc 5_1_grt.odb 5_2_route.odb 5_route.odb 5_route.sdc; do
  [ -e "$f" ] && touch "$f" && sleep 0.05
done
ls -l --time-style=full-iso 1_2_yosys.v 3_place.odb | cut -c30-
