#include "riscv_test.h"
#include "test_macros.h"

# M5 test 1 (lock-step vs Spike): store-to-load forwarding.
# Every store size/offset is followed back-to-back by every load size/offset/signedness over the same 8-byte
# block, so loads see full-cover forwards, partial overlaps (must wait for the store to drain), multiple older
# stores to one block (youngest wins) and plain memory. Part 2 delays the store data with a divide chain so the
# loads race ahead of the store (memory-order violation -> replay).

RVTEST_RV64M
RVTEST_CODE_BEGIN

  la s0, buf
  li s1, 0x8877665544332211
  li s2, 0
  li s5, 3

  .macro LOADS
  .irp o,0,1,2,3,4,5,6,7
  lb t0, \o(s0)
  lbu t1, \o(s0)
  add s2, s2, t0
  xor s2, s2, t1
  .endr
  .irp o,0,2,4,6
  lh t0, \o(s0)
  lhu t1, \o(s0)
  add s2, s2, t0
  xor s2, s2, t1
  .endr
  .irp o,0,4
  lw t0, \o(s0)
  lwu t1, \o(s0)
  add s2, s2, t0
  xor s2, s2, t1
  .endr
  ld t0, 0(s0)
  add s2, s2, t0
  .endm

  .macro NEWDATA
  mul s1, s1, s5
  addi s1, s1, 0x5b
  .endm

  # 1: one store, then all loads
  li TESTNUM, 2
  .irp o,0,1,2,3,4,5,6,7
  NEWDATA
  sb s1, \o(s0)
  LOADS
  .endr
  .irp o,0,2,4,6
  NEWDATA
  sh s1, \o(s0)
  LOADS
  .endr
  .irp o,0,4
  NEWDATA
  sw s1, \o(s0)
  LOADS
  .endr
  NEWDATA
  sd s1, 0(s0)
  LOADS

  # 2: several stores in flight to the same block before the loads (youngest-older-match selection)
  li TESTNUM, 3
  .rept 8
  NEWDATA
  sd s1, 0(s0)
  sb s1, 3(s0)
  sh s1, 4(s0)
  sw s1, 0(s0)
  sb s1, 7(s0)
  LOADS
  sh s1, 2(s0)
  sd s1, 8(s0)
  lw t0, 8(s0)
  lb t1, 3(s0)
  add s2, s2, t0
  add s2, s2, t1
  .endr

  # 3: late store data (divide chain): younger loads may issue first and must be replayed
  li TESTNUM, 4
  li s6, 40
  li s7, 3
1:
  li t2, 0x7fffffff
  div t2, t2, s7
  div t2, t2, s7
  div t2, t2, s7
  add t2, t2, s1
  sd t2, 0(s0)
  ld t3, 0(s0)
  lw t4, 4(s0)
  lb t5, 1(s0)
  add s2, s2, t3
  add s2, s2, t4
  add s2, s2, t5
  addi s6, s6, -1
  bnez s6, 1b

  # 4: loads whose result feeds a store that a later load reads back (load -> store -> load chain)
  li TESTNUM, 5
  li s6, 32
2:
  ld t0, 0(s0)
  addi t0, t0, 1
  sd t0, 8(s0)
  ld t1, 8(s0)
  sw t1, 16(s0)
  lw t2, 16(s0)
  sd t2, 0(s0)
  addi s6, s6, -1
  bnez s6, 2b
  ld t3, 0(s0)

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 3
buf:
  .dword 0x0123456789abcdef
  .dword 0xfedcba9876543210
  .dword 0
  .dword 0
RVTEST_DATA_END
