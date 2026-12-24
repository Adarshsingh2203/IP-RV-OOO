#!/usr/bin/env bash
# Verifies that Spike accepts the IP-RV-OOO v1 ISA profile and that the profile's key behaviours match the spec.
set -u
source "$(dirname "$0")/env.sh"
cd "$IPRV_ROOT"; W=results/m1_isa_check; rm -rf $W; mkdir -p $W
ISA=rv64imac_zicsr_zifencei
cat > $W/t.S <<'EOF'
.globl _start
_start:
  la t0, trap
  csrw mtvec, t0
  # 1. misaligned load must trap (cause 4)
  la t1, buf+1
  lw t2, 0(t1)
  j fail
.balign 4
trap:
  csrr t3, mcause
  li t4, 4
  bne t3, t4, fail
  # 2. FP instruction must be illegal (cause 2) because F/D absent
  la t0, trap2
  csrw mtvec, t0
  fadd.s f0, f0, f0
  j fail
.balign 4
trap2:
  csrr t3, mcause
  li t4, 2
  bne t3, t4, fail
  # 3. S-mode CSR must be illegal (no S extension) -> satp read traps
  la t0, trap3
  csrw mtvec, t0
  csrr t5, satp
  j fail
.balign 4
trap3:
  csrr t3, mcause
  li t4, 2
  bne t3, t4, fail
  # 4. misa
  csrr t5, misa
  li t6, 0x8000000000101105   # MXL=2, A,C,I,M
  bne t5, t6, fail
  li a0, 1
  j done
fail: li a0, 3
done:
  la t0, tohost
  sd a0, 0(t0)
1: j 1b
.section .tohost,"aw",@progbits
.align 6
.globl tohost
tohost: .dword 0
.globl fromhost
fromhost: .dword 0
.data
buf: .dword 0,0
EOF
cat > $W/l.ld <<'EOF'
ENTRY(_start)
SECTIONS { . = 0x80000000; .text : { *(.text*) } . = ALIGN(0x1000); .tohost : { *(.tohost) } .data : { *(.data*) } }
EOF
riscv64-unknown-elf-gcc -march=rv64gc -mabi=lp64 -nostdlib -mcmodel=medany -T $W/l.ld $W/t.S -o $W/t.elf || { echo "[FAIL] build"; exit 1; }
timeout 20 spike --isa=$ISA --priv=mu --pmpregions=0 $W/t.elf; rc=$?
[ $rc -eq 0 ] && echo "[PASS] spike --isa=$ISA --priv=mu: misaligned traps, FP illegal, no S-mode CSRs, misa=0x8000000000101105 (MXL=2,A,C,I,M,U)" || echo "[FAIL] rc=$rc"
spike --help 2>&1 | grep -E "misaligned|pmpregions|priv" | head -n 5
