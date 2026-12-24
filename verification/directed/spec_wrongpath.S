#include "riscv_test.h"
#include "test_macros.h"

# M4 speculation test 1 (lock-step vs Spike): wrong-path hazards.
# Every static branch below is seen for the first time while the predictor believes "not taken", so the
# core fetches, renames and dispatches the wrong path before the branch resolves. The wrong path holds
# an illegal instruction, ecall, a division, a load from an unmapped address, a store and a CSR write:
# none of them may ever become architecturally visible.

RVTEST_RV64M
RVTEST_CODE_BEGIN

  li TESTNUM, 2
  li s1, 0
  li s7, 0
  la t6, scratch

  # 1: always-taken branches whose condition resolves late (mul chain), wrong path = fall-through
  .rept 64
  li t1, 1
  mul t1, t1, t1
  mul t1, t1, t1
  mul t1, t1, t1
  bnez t1, 1f
  .option push
  .option norvc
  .word 0xffffffff
  .option pop
  ecall
  div t2, t1, x0
  lw t5, 0(x0)
  sd t1, 0(t6)
  csrw mscratch, t1
  addi s7, s7, 100
1:
  addi s1, s1, 1
  .endr
  li t2, 64
  bne s1, t2, fail
  bnez s7, fail

  # 2: never-taken branches, wrong path = target (a jump into the weeds)
  li TESTNUM, 3
  li s1, 0
  .rept 64
  li t1, 0
  mul t1, t1, t1
  mul t1, t1, t1
  bnez t1, wrong
  addi s1, s1, 1
  .endr
  li t2, 64
  bne s1, t2, fail

  # 3: indirect jumps (jalr) whose target resolves late; BTB is cold so wrong path is fall-through
  li TESTNUM, 4
  li s1, 0
  .rept 32
  la t1, 2f
  mul t0, t1, t1
  jalr x0, 0(t1)
  .option push
  .option norvc
  .word 0xffffffff
  .option pop
2:
  addi s1, s1, 1
  .endr
  li t2, 32
  bne s1, t2, fail

  # 4: mul/div in flight on the wrong path while the older branch resolves
  li TESTNUM, 5
  li s1, 0
  li s2, 12345
  li s3, 7
  .rept 32
  li t1, 1
  mul t1, t1, t1
  mul t1, t1, t1
  bnez t1, 3f
  div s2, s2, s3
  rem s2, s2, s3
  mul s2, s2, s2
3:
  addi s1, s1, 1
  .endr
  li t2, 12345
  bne s2, t2, fail

  TEST_PASSFAIL

wrong:
  j fail

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
scratch: .dword 0
RVTEST_DATA_END
