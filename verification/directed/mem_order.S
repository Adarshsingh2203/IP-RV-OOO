#include "riscv_test.h"
#include "test_macros.h"

# M5 test 2 (lock-step vs Spike): memory-ordering violation, replay and livelock freedom.
# A store whose address resolves late (mul chain) is followed by loads to the same address. Loads speculate past
# the unknown-address store, then the store resolves and finds the younger load already started: the load must be
# replayed from its own PC with the store's data. The loops repeat the pattern hundreds of times from one static
# PC so the wait-table / conservative-mode path (no repeated replay) is exercised.

RVTEST_RV64M
RVTEST_CODE_BEGIN

  la s0, buf
  li s2, 0
  li s7, 1

  # 1: single static store/load pair, 300 iterations (same PC every time)
  li TESTNUM, 2
  li s6, 300
  li s1, 0x1111
1:
  mul t1, s7, s7
  mul t1, t1, t1
  mul t1, t1, t1             # t1 = 1, late
  addi t1, t1, -1            # 0, late
  add t0, s0, t1             # store address depends on the mul chain
  addi s1, s1, 7
  sd s1, 0(t0)
  ld t2, 0(s0)               # same address, must see s1
  add s2, s2, t2
  addi s6, s6, -1
  bnez s6, 1b

  # 2: mixed sizes, store narrower than the load (partial overlap after replay)
  li TESTNUM, 3
  li s6, 100
2:
  mul t1, s7, s7
  mul t1, t1, t1
  addi t1, t1, -1
  add t0, s0, t1
  addi s1, s1, 3
  sb s1, 5(t0)
  sh s1, 8(t0)
  lw t2, 4(s0)
  ld t3, 8(s0)
  lbu t4, 5(s0)
  add s2, s2, t2
  add s2, s2, t3
  add s2, s2, t4
  addi s6, s6, -1
  bnez s6, 2b

  # 3: two unknown-address stores, loads in between hit one, miss the other
  li TESTNUM, 4
  li s6, 100
3:
  mul t1, s7, s7
  mul t1, t1, t1
  addi t1, t1, -1
  add t0, s0, t1
  addi t5, t0, 16
  addi s1, s1, 11
  sd s1, 0(t0)
  ld t2, 16(s0)
  sd s1, 0(t5)
  ld t3, 0(s0)
  ld t4, 16(s0)
  add s2, s2, t2
  add s2, s2, t3
  add s2, s2, t4
  addi s6, s6, -1
  bnez s6, 3b

  # 4: replay near a mispredicted loop exit (squash + violation interplay)
  li TESTNUM, 5
  li s6, 64
4:
  mul t1, s7, s7
  mul t1, t1, t1
  addi t1, t1, -1
  add t0, s0, t1
  addi s1, s1, 1
  sd s1, 0(t0)
  ld t2, 0(s0)
  andi t3, t2, 1
  beqz t3, 5f
  addi s2, s2, 1
  ld t4, 0(s0)
  add s2, s2, t4
5:
  addi s6, s6, -1
  bnez s6, 4b

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 3
buf:
  .dword 0
  .dword 0
  .dword 0
  .dword 0
RVTEST_DATA_END
