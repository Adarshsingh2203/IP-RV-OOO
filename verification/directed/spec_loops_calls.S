#include "riscv_test.h"
#include "test_macros.h"

# M4 speculation test 2 (lock-step vs Spike): nested/predictable loops, history patterns,
# recursion deeper than the RAS (8 entries), indirect jumps through a table (BTB), and an LFSR-driven
# mispredict storm mixed with MUL/DIV.

RVTEST_RV64M
RVTEST_CODE_BEGIN

  la sp, stack_top
  li TESTNUM, 2

  # 1: nested loops
  li s0, 0
  li t0, 40
1:
  li t1, 17
2:
  add s0, s0, t1
  addi t1, t1, -1
  bnez t1, 2b
  addi t0, t0, -1
  bnez t0, 1b
  li t2, 6120
  bne s0, t2, fail

  # 2: periodic patterns (period 2, 3, 5) -> exercises the tagged predictor tables
  li TESTNUM, 3
  li s0, 0
  li t0, 600
  li s2, 0
  li s3, 0
  li s4, 0
1:
  andi t1, t0, 1
  beqz t1, 2f
  addi s0, s0, 1
2:
  addi s2, s2, 1
  li t2, 3
  blt s2, t2, 3f
  li s2, 0
  addi s0, s0, 2
3:
  addi s3, s3, 1
  li t2, 5
  blt s3, t2, 4f
  li s3, 0
  addi s0, s0, 4
4:
  addi t0, t0, -1
  bnez t0, 1b
  li t2, 1180
  bne s0, t2, fail

  # 3: recursive fib (depth 13 > RAS depth)
  li TESTNUM, 4
  li a0, 13
  call fib
  li t2, 233
  bne a0, t2, fail

  # 4: indirect call through a 4-entry table, round robin
  li TESTNUM, 5
  la s5, tbl
  li s6, 0
  li s7, 0
  li s8, 100
1:
  andi t1, s7, 3
  slli t1, t1, 3
  add t1, t1, s5
  ld t2, 0(t1)
  jalr ra, 0(t2)
  addi s7, s7, 1
  bne s7, s8, 1b
  li t2, 250
  bne s6, t2, fail

  # 5: mispredict storm: xorshift64 drives unpredictable branches, MUL/DIV on both sides
  li TESTNUM, 6
  li s0, 0xACE1
  li s1, 1
  li t0, 1500
1:
  slli t1, s0, 13
  xor s0, s0, t1
  srli t1, s0, 7
  xor s0, s0, t1
  slli t1, s0, 17
  xor s0, s0, t1
  andi t2, s0, 1
  bnez t2, 2f
  mul s1, s1, s0
  divu t3, s1, s0
  add s1, s1, t3
  j 3f
2:
  remu t3, s0, s1
  add s1, s1, t3
  addi s1, s1, 5
3:
  andi t2, s0, 6
  beqz t2, 4f
  addi s1, s1, 3
4:
  addi t0, t0, -1
  bnez t0, 1b
  # Spike lock-step already checked every value; require only that the loop completed
  TEST_PASSFAIL

fib:
  addi sp, sp, -32
  sd ra, 24(sp)
  sd a0, 16(sp)
  li t0, 2
  blt a0, t0, 9f
  addi a0, a0, -1
  call fib
  sd a0, 8(sp)
  ld a0, 16(sp)
  addi a0, a0, -2
  call fib
  ld t1, 8(sp)
  add a0, a0, t1
9:
  ld ra, 24(sp)
  addi sp, sp, 32
  ret

t_a: addi s6, s6, 1
     ret
t_b: addi s6, s6, 2
     ret
t_c: addi s6, s6, 3
     ret
t_d: addi s6, s6, 4
     ret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .balign 8
tbl: .dword t_a, t_b, t_c, t_d
  .balign 16
stack: .skip 2048
stack_top:
RVTEST_DATA_END
