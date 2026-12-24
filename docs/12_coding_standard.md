# IP-RV-OOO – RTL Coding Standard

1. Language: SystemVerilog-2012 synthesizable subset, accepted by both Verilator 5.020 and yosys-slang.
2. One module per file; file name = module name; directory = functional area (`rtl/<area>/`).
3. Shared types and constants live in `rtl/interfaces/iprv_pkg.sv` and its parameter package; no magic numbers.
4. Naming: modules/packages `iprv_*`; ports `_i`/`_o`; active-low `_n`; registers next-state `_d`, current `_q`; parameters `UPPER_CASE`; typedefs `_t`.
5. Sequential logic: `always_ff @(posedge clk_i)` with non-blocking assignments only. Combinational: `always_comb` with blocking assignments, defaults assigned at the top.
6. Reset: synchronous, active-low `rst_ni`. Control/state registers are reset; datapath registers (PRF, ROB payload, queue payload) are not (doc 06).
7. No latches, no tri-states, no `initial` blocks in RTL (except under `ifndef SYNTHESIS` in tb), no `#` delays, no `casex`; `unique case` with `default`.
8. No combinational loops. Any intended loop (wakeup→select) is broken by a register or documented.
9. Parameterisation: widths and counts through parameters; `$clog2` for indices; width-specified literals; no implicit width truncation (lint-enforced).
10. Assertions live in separate `*_sva.sv` or under `ifdef IPRV_ASSERT`; they are excluded from synthesis.
11. Clocking: single clock, no gated clocks in v1.0.
12. Lint: Verilator `-Wall` must be clean, with waivers only in `verilator.vlt`, each with a comment and reason. yosys-slang elaboration is a second check.
13. Comments only where intent is not obvious from the code.
