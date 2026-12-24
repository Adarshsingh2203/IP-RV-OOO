#include "riscv_test.h"
#include "test_macros.h"

# M5 test 3 (lock-step vs Spike): precise memory exceptions, wrong-path memory ops and AMO/LR/SC ordering.
# Handler-private registers: t4,t5,t6. s1 = exceptions taken, s6 = sum of cause+tval.

RVTEST_RV64M
RVTEST_CODE_BEGIN

  la t0, handler
  csrw mtvec, t0
  li s1, 0
  li s6, 0
  li s2, 0
  la s0, buf

  # 1: faulting loads/stores amid in-flight memory ops. Younger memory ops after the fault must not retire or
  # touch memory.
  li TESTNUM, 2
  .option push
  .option norvc
  .rept 8
  li t1, 0x55
  sd t1, 0(s0)
  lw t2, 1(s0)               # misaligned load (4)
  sd t1, 8(s0)               # must retire after the trap
  sw t1, 2(s0)               # misaligned store (6)
  ld t3, 8(s0)
  lw t2, 0(x0)               # load access fault (5)
  sd t1, 16(s0)
  sw t1, 0(x0)               # store access fault (7)
  ld t3, 16(s0)
  add s2, s2, t3
  add s2, s2, t2
  .endr
  .option pop

  # 2: wrong-path loads/stores/faults behind late-resolving branches never become visible
  li TESTNUM, 3
  li s7, 1
  li s3, 40
1:
  mul t1, s7, s7
  mul t1, t1, t1
  bnez t1, 2f
  .option push
  .option norvc
  lw t2, 0(x0)
  sw t1, 0(x0)
  sd t1, 24(s0)
  lw t2, 1(s0)
  .option pop
2:
  ld t3, 24(s0)
  add s2, s2, t3
  addi s3, s3, -1
  bnez s3, 1b

  # 3: AMO/LR/SC between ordinary stores and loads (serial ops must see all older stores, no younger loads early)
  li TESTNUM, 4
  li s3, 40
  li t1, 5
  addi a4, s0, 32
  addi a5, s0, 40
  addi a6, s0, 48
3:
  sd t1, 32(s0)
  amoadd.d t2, t1, (a4)
  ld t3, 32(s0)
  sd t3, 40(s0)
  lr.d t4, (a5)
  addi t4, t4, 1
  sc.d t5, t4, (a5)
  ld t6, 40(s0)
  amoswap.w t2, t1, (a6)
  lw t3, 48(s0)
  add s2, s2, t2
  add s2, s2, t3
  add s2, s2, t6
  add s2, s2, t5
  addi s3, s3, -1
  bnez s3, 3b

  # 4: CSR access between memory ops, loads feeding stores around a fence
  li TESTNUM, 5
  li s3, 20
4:
  ld t1, 32(s0)
  csrw mscratch, t1
  sd t1, 56(s0)
  fence
  csrr t2, mscratch
  ld t3, 56(s0)
  add s2, s2, t3
  add s2, s2, t2
  addi s3, s3, -1
  bnez s3, 4b

  li t1, 32
  bne s1, t1, fail
  la t0, trap_vector
  csrw mtvec, t0
  TEST_PASSFAIL

  .balign 4
handler:
  csrr t5, mcause
  addi s1, s1, 1
  add s6, s6, t5
  csrr t6, mtval
  add s6, s6, t6
  csrr t6, mepc
  addi t6, t6, 4
  csrw mepc, t6
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 3
buf:
  .fill 16, 8, 0
RVTEST_DATA_END
