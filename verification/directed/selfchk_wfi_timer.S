#include "riscv_test.h"
#include "test_macros.h"

# Self-checking timer interrupt / blocking-WFI test (RTL only: timing is not lock-steppable against Spike).
# CLINT: mtimecmp @ 0x02004000, mtime @ 0x0200BFF8.  s0 = interrupts taken, s3 = last mcause.

RVTEST_RV64M
RVTEST_CODE_BEGIN

  la t0, handler
  csrw mtvec, t0
  li s0, 0
  li s1, 0x02004000            # mtimecmp
  li s2, 0x0200BFF8            # mtime
  li t3, -1
  sd t3, 0(s1)                 # no timer interrupt yet
  li t2, 0x80
  csrs mie, t2                 # MTIE

  # 1: WFI with MIE=0 blocks until the timer compare fires, then continues without trapping
  li TESTNUM, 2
  csrci mstatus, 8
  ld t0, 0(s2)
  addi t0, t0, 40
  sd t0, 0(s1)
  wfi
  csrr t0, mip
  andi t0, t0, 0x80
  beqz t0, fail                # MTIP must be set once WFI returns
  bnez s0, fail                # no trap was taken
  ld t0, 0(s2)
  ld t4, 0(s1)
  bltu t0, t4, fail            # mtime really reached mtimecmp
  li t3, -1
  sd t3, 0(s1)                 # drop MTIP before re-enabling MIE

  # 2: same wake-up with MIE=1 takes the interrupt (cause = interrupt|7) and resumes after the wfi
  li TESTNUM, 3
  csrsi mstatus, 8
  ld t0, 0(s2)
  addi t0, t0, 40
  sd t0, 0(s1)
  wfi
  nop
  nop
  li t4, 1
  bne s0, t4, fail
  li t4, -1
  slli t4, t4, 63
  addi t4, t4, 7
  bne s3, t4, fail
  csrci mstatus, 8

  # 3: with MTIE clear a due timer neither wakes WFI-less code nor traps
  li TESTNUM, 4
  csrc mie, t2
  csrsi mstatus, 8
  ld t0, 0(s2)
  sd t0, 0(s1)                 # compare == now: pending
  nop
  nop
  nop
  li t4, 1
  bne s0, t4, fail
  csrci mstatus, 8
  li t3, -1
  sd t3, 0(s1)

  la t0, trap_vector
  csrw mtvec, t0
  TEST_PASSFAIL

  .balign 4
handler:
  csrr s3, mcause
  bgez s3, trap_vector
  addi s0, s0, 1
  li t5, -1
  li t6, 0x02004000
  sd t5, 0(t6)                 # clear the timer interrupt
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
RVTEST_DATA_END
