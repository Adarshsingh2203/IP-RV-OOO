#!/usr/bin/env bash
# M0 smoke tests: every claimed capability is exercised here. Output -> reports/m0_smoke.log
set -u
source "$(dirname "$0")/env.sh"
cd "$IPRV_ROOT"
W=results/m0_smoke; rm -rf $W; mkdir -p $W
pass(){ echo "[PASS] $1"; }; fail(){ echo "[FAIL] $1"; }

# 1. RISC-V toolchain + Spike (RV64GC)
cat > $W/t.c <<'EOF'
volatile unsigned long tohost __attribute__((section(".tohost")));
volatile unsigned long fromhost __attribute__((section(".tohost")));
int main(void){ unsigned long s=0; for(int i=1;i<=10;i++) s+=i*i; return s==385 ? 0 : 1; }
void __attribute__((naked)) _start(void){ asm volatile("la sp, _stack_top\n call main\n slli a0,a0,1\n ori a0,a0,1\n la t0, tohost\n sd a0,0(t0)\n1: j 1b"); }
EOF
cat > $W/l.ld <<'EOF'
ENTRY(_start)
SECTIONS { . = 0x80000000; .text : { *(.text*) } .tohost ALIGN(0x1000) : { *(.tohost) } .data : { *(.data*) *(.bss*) *(.sdata*) } . = ALIGN(16); . += 0x2000; _stack_top = .; }
EOF
riscv64-unknown-elf-gcc -march=rv64gc -mabi=lp64d -O1 -mcmodel=medany -nostdlib -T $W/l.ld $W/t.c -o $W/t.elf && pass "gcc rv64gc build" || fail "gcc build"
timeout 20 spike --isa=rv64gc $W/t.elf; [ $? -eq 0 ] && pass "spike runs rv64gc ELF (exit 0 via tohost)" || fail "spike"
timeout 20 spike --isa=rv64gc -l --log-commits $W/t.elf 2>&1 | grep -c "^core" | xargs echo "spike commit-log lines:"

# 2. Verilator lint+sim
cat > $W/a.sv <<'EOF'
module a(input logic clk, output logic [7:0] q); always_ff @(posedge clk) q<=q+1; endmodule
EOF
cat > $W/tb.sv <<'EOF'
module tb; logic clk=0; logic [7:0] q; a u(.*); initial begin q=0; repeat(10) #1 clk=~clk; $display("VL_Q=%0d",q); $finish; end endmodule
EOF
verilator --binary --timing -Wall --Mdir $W/obj $W/a.sv $W/tb.sv --top-module tb >/dev/null 2>$W/vl.err && $W/obj/Vtb | grep -q VL_Q && pass "verilator --binary sim" || { fail "verilator"; tail -n 5 $W/vl.err; }

# 3. Yosys + slang plugin (SV frontend) + sby formal
cat > $W/f.sv <<'EOF'
module f(input logic clk, input logic rst); logic [3:0] c; always_ff @(posedge clk) c <= rst ? 0 : (c==9 ? 0 : c+1);
 initial assume(c==0); always @* assert(c<=9); endmodule
EOF
cat > $W/f.sby <<'EOF'
[options]
mode prove
depth 12
[engines]
smtbmc z3
[script]
read -formal f.v
prep -top f
[files]
f.v
EOF
cp $W/f.sv $W/f.v
(cd $W && PATH=$HOME/eda/oss-cad-suite-bin/bin:$PATH sby -f f.sby >sby.log 2>&1); grep -q "DONE (PASS" $W/sby.log && pass "sby+z3 k-induction" || { fail "sby"; tail -n 5 $W/sby.log; }
yosys -m $YOSYS_SLANG_SO -p "read_slang $W/a.sv; synth -top a; stat" 2>&1 | grep -q "DFF_P_" && pass "system yosys + slang plugin" || fail "system yosys + slang"
$HOME/eda/oss-cad-suite-bin/bin/yosys -m slang -p "read_slang $W/a.sv; synth -top a; stat" 2>&1 | grep -q "DFF_P_" && pass "oss-cad yosys + slang" || fail "oss-cad yosys + slang"

# 4. ORFS smoke: gcd on sky130hd (synth->final), system yosys/openroad
cd $FLOW_HOME
for P in sky130hd; do
  make DESIGN_CONFIG=./designs/$P/gcd/config.mk YOSYS_EXE=$YOSYS_EXE OPENROAD_EXE=$OPENROAD_EXE \
       WORK_HOME=$IPRV_ROOT/$W/orfs_$P -j4 > $IPRV_ROOT/$W/orfs_$P.log 2>&1 \
    && pass "ORFS gcd $P full flow" || { fail "ORFS gcd $P"; tail -n 20 $IPRV_ROOT/$W/orfs_$P.log; }
done
echo M0_SMOKE_END
