#include "riscv_test.h"
#include "test_macros.h"

# M7 coverage test (lock-step vs Spike): faults raised by the serial AMO/LR/SC path (misaligned and access faults).
# Handler-private registers: t5,t6. s1 = exceptions taken, s6 = sum of cause+tval.

RVTEST_RV64M
RVTEST_CODE_BEGIN

  la t0, handler
  csrw mtvec, t0
  li s1, 0
  li s6, 0
  li s2, 0
  la s0, buf

  li TESTNUM, 2
  li t1, 7
  addi a4, s0, 1
  addi a5, s0, 4
  addi a6, s0, 8
  .option push
  .option norvc
  .rept 8
  sd t1, 8(s0)
  amoadd.w t2, t1, (a4)      # misaligned AMO
  amoadd.d t2, t1, (a5)      # misaligned AMO (8-byte at +4)
  amoadd.d t2, t1, (x0)      # AMO access fault
  lr.d t3, (x0)              # LR access fault
  amoswap.d t2, t1, (a6)     # legal AMO right after the faults
  ld t3, 8(s0)
  add s2, s2, t3
  add s2, s2, t2
  .endr
  .option pop

  la t0, trap_vector
  csrw mtvec, t0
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
