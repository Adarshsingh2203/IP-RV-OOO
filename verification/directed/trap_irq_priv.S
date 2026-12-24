#include "riscv_test.h"
#include "test_macros.h"

# Directed trap / interrupt / WFI / privilege test. Run in lock-step against Spike.
# Handler-private registers: t4,t5,t6. Counters: s0 = interrupts taken, s1 = exceptions taken, s6 = sum of causes.
# Timer interrupts are not covered here (mtime pacing differs between Spike and the RTL testbench).

RVTEST_RV64M
RVTEST_CODE_BEGIN

  la t0, handler
  csrw mtvec, t0
  li s0, 0
  li s1, 0
  li s6, 0
  li a7, 0
  li s2, 0x02000000            # CLINT msip

  # 1: synchronous exceptions from M-mode (non-compressed so handler can skip by 4)
  li TESTNUM, 5
  la t0, rdata
  .option push
  .option norvc
  lw t1, 1(t0)                 # load address misaligned (4)
  sw t1, 2(t0)                 # store address misaligned (6)
  ebreak                       # (3)
  ecall                        # from M (11)
  .word 0xffffffff             # illegal (2)
  csrr t1, 0x7ff               # nonexistent CSR (2)
  lh t1, 1(t0)                 # misaligned (4)
  .option pop

  # 2: drop to U-mode
  li TESTNUM, 6
  la t0, user_code
  csrw mepc, t0
  li t0, 0x1800
  csrc mstatus, t0             # MPP = U
  li t0, 0x200000
  csrs mstatus, t0             # TW=1: U-mode WFI is illegal (with TW=0 Spike would block in WFI)
  mret

user_code:
  .option push
  .option norvc
  li a7, 0
  ecall                        # from U (8)
  csrr t1, mstatus             # illegal in U (2)
  wfi                          # illegal in U (2)
  mret                         # illegal in U (2)
  csrr t1, cycle               # mcounteren=0 -> illegal (2)
  li t0, 0x0
  jalr x0, 0(t0)               # fetch from unmapped address -> instruction access fault (1)
  .option pop

back:
  li t4, 14
  bne s1, t4, fail
  csrci mstatus, 8
  la t0, trap_vector
  csrw mtvec, t0
  TEST_PASSFAIL

  .balign 4
handler:
  csrr t5, mcause
  bltz t5, irq
  addi s1, s1, 1
  add s6, s6, t5
  csrr t6, mtval
  add s6, s6, t6
  csrr t6, mepc
  la t4, user_ecall
  bne t6, t4, 2f
  la t6, back
  csrw mepc, t6
  li t6, 0x1800
  csrs mstatus, t6             # MPP = M
  mret
2:
  li t4, 1
  beq t5, t4, fetchfault
  addi t6, t6, 4
  csrw mepc, t6
  mret
fetchfault:
  la t6, user_exit
  csrw mepc, t6
  mret
irq:
  addi s0, s0, 1
  sw x0, 0(s2)
  mret

user_exit:
  .option push
  .option norvc
  li a7, 93
user_ecall:
  ecall
  .option pop

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 3
rdata:
  .dword 0x0123456789abcdef
  .dword 0xfedcba9876543210
RVTEST_DATA_END
