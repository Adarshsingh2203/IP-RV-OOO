#include "riscv_test.h"
#include "test_macros.h"

# M4 self-checking test (RTL only): interrupts taken while the core is deep in branch speculation.
# The same data-dependent kernel runs once with interrupts off (reference checksum) and once with a
# software interrupt raised every 64 iterations. The checksum must be identical and exactly 31
# interrupts must be taken: an interrupt may neither lose nor repeat any committed work.

RVTEST_RV64M
RVTEST_CODE_BEGIN

  la t0, handler
  csrw mtvec, t0
  li s0, 0
  li s2, 0x02000000            # CLINT msip
  li t3, 1
  li s5, 0

  li TESTNUM, 2
  li a0, 0x1234567
  li a1, 2000
  call kernel
  mv s9, a0                    # reference checksum
  bnez s0, fail

  li TESTNUM, 3
  li t2, 8
  csrs mie, t2                 # MSIE
  csrsi mstatus, 8             # MIE
  li s5, 1
  li a0, 0x1234567
  li a1, 2000
  call kernel
  csrci mstatus, 8
  bne a0, s9, fail
  li t4, 31
  bne s0, t4, fail

  TEST_PASSFAIL

kernel:
  li a2, 0
1:
  slli t0, a0, 13
  xor a0, a0, t0
  srli t0, a0, 7
  xor a0, a0, t0
  slli t0, a0, 17
  xor a0, a0, t0
  andi t1, a0, 1
  beqz t1, 2f
  mul t2, a0, a0
  add a2, a2, t2
  j 3f
2:
  addi a2, a2, 7
  divu t2, a0, a1
  add a2, a2, t2
3:
  andi t1, a1, 63
  bnez t1, 4f
  beqz s5, 4f
  sw t3, 0(s2)
4:
  addi a1, a1, -1
  bnez a1, 1b
  mv a0, a2
  ret

  .balign 4
handler:
  csrr t4, mcause
  li t5, 11
  beq t4, t5, trap_vector      # ecall from the pass/fail macros goes to the test environment
  addi s0, s0, 1
  sw x0, 0(s2)
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
RVTEST_DATA_END
