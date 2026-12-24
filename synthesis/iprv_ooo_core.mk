# ORFS design config for IP-RV-OOO (iprv_ooo_core) on sky130hd.  Used by scripts/m8_synth.sh.
# Overridable: CFG_DEFS (e.g. "-DCFG_ROB_N=32"), CLK_PERIOD_NS (read by the SDC), SYNTH_ONLY flows.
export IPRV_ROOT ?= $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../..)

export DESIGN_NICKNAME = iprv_ooo_core
export DESIGN_NAME     = iprv_ooo_core
export PLATFORM        = sky130hd

export VERILOG_FILES = $(sort $(wildcard $(IPRV_ROOT)/rtl/interfaces/*_pkg.sv)) \
    $(sort $(filter-out %_pkg.sv %iprv_ref_core.sv,$(wildcard $(IPRV_ROOT)/rtl/*/*.sv)))

export SYNTH_HDL_FRONTEND = slang
export VERILOG_DEFINES ?=

export SDC_FILE ?= $(IPRV_ROOT)/constraints/iprv_ooo_core.sdc.in

export CORE_UTILIZATION = 40
export PLACE_DENSITY_LB_ADDON = 0.20
export SYNTH_MEMORY_MAX_BITS = 200000   # all arrays (PRF, ROB, queues) are deliberately flop-based; no SRAM macros
