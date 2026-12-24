#include "riscv_test.h"
#include "test_macros.h"

# Self-checking interrupt/WFI test (RTL only: Spike samples msip at scheduling boundaries, so
# interrupt timing cannot be lock-stepped; any bounded latency is architecturally legal).
# s0 = interrupts taken, s3 = last mcause seen, s4 = last mepc seen.

RVTEST_RV64M
RVTEST_CODE_BEGIN

  la t0, handler
  csrw mtvec, t0
  li s0, 0
  li s2, 0x02000000            # CLINT msip
  li t3, 1

  # 1: software interrupt taken in M-mode, with correct cause and a resumable mepc
  li TESTNUM, 2
  li t2, 8
  csrs mie, t2                 # MSIE
  csrsi mstatus, 8             # MIE
  sw t3, 0(s2)
  nop
  nop
  nop
  nop
  li t4, 1
  bne s0, t4, fail
  li t4, 0x8000000000000003
  .option push
  .option norvc
  li t4, -1
  slli t4, t4, 63
  addi t4, t4, 3
  .option pop
  bne s3, t4, fail

  # 2: WFI with MIE=0 and a pending interrupt wakes without trapping
  li TESTNUM, 3
  csrci mstatus, 8
  sw t3, 0(s2)
  wfi
  csrr t0, mip
  andi t0, t0, 8
  beqz t0, fail                # MSIP must be visible in mip
  sw x0, 0(s2)
  li t4, 1
  bne s0, t4, fail

  # 3: pending interrupt is taken once MIE is re-enabled, and not before
  li TESTNUM, 4
  sw t3, 0(s2)
  nop
  nop
  li t4, 1
  bne s0, t4, fail
  csrsi mstatus, 8
  nop
  nop
  nop
  li t4, 2
  bne s0, t4, fail
  csrci mstatus, 8

  # 4: masked by mie -> no interrupt
  li TESTNUM, 5
  csrc mie, t2
  csrsi mstatus, 8
  sw t3, 0(s2)
  nop
  nop
  nop
  li t4, 2
  bne s0, t4, fail
  sw x0, 0(s2)
  csrci mstatus, 8

  la t0, trap_vector
  csrw mtvec, t0
  TEST_PASSFAIL

  .balign 4
handler:
  csrr s3, mcause
  csrr s4, mepc
  addi s0, s0, 1
  sw x0, 0(s2)
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
RVTEST_DATA_END
