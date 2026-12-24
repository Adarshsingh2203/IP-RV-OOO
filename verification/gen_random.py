#!/usr/bin/env python3
"""Constrained-random RV64IMAC program generator (assembly, built with the riscv-tests 'p' environment).

usage: gen_random.py <seed> <ninstr> > prog.S

Register policy: x30 = data base (never written), x29 = AMO address temp, x28 = loop counter,
x1..x27 and x31 are free. Memory accesses stay naturally aligned inside a 2 KiB window, so no
misaligned traps; forward-only branches plus small counted loops guarantee termination.
The assembler compresses eligible instructions, so RVC is exercised implicitly.
"""
import random
import sys

DST = [i for i in range(1, 28) if i != 3] + [31]  # x3 is TESTNUM in the riscv-tests env
HOT = [5, 6, 7, 10, 11, 12, 13, 14, 15]  # biased pool -> frequent RAW hazards and RVC-eligible regs
WIN = 2040

RR = ["add", "sub", "sll", "slt", "sltu", "xor", "srl", "sra", "or", "and",
      "addw", "subw", "sllw", "srlw", "sraw"]
MUL = ["mul", "mulh", "mulhsu", "mulhu", "div", "divu", "rem", "remu",
       "mulw", "divw", "divuw", "remw", "remuw"]
RI = ["addi", "slti", "sltiu", "xori", "ori", "andi", "addiw"]
SHI = {"slli": 63, "srli": 63, "srai": 63, "slliw": 31, "srliw": 31, "sraiw": 31}
LD = {"lb": 1, "lbu": 1, "lh": 2, "lhu": 2, "lw": 4, "lwu": 4, "ld": 8}
ST = {"sb": 1, "sh": 2, "sw": 4, "sd": 8}
AMO_W = ["amoswap.w", "amoadd.w", "amoxor.w", "amoand.w", "amoor.w", "amomin.w", "amomax.w", "amominu.w", "amomaxu.w"]
AMO_D = [a[:-1] + "d" for a in AMO_W]
BR = ["beq", "bne", "blt", "bge", "bltu", "bgeu"]


def main():
    seed, n = int(sys.argv[1]), int(sys.argv[2])
    r = random.Random(seed)
    out = []
    pending = []  # [remaining, label]
    lab = [0]

    def src():
        return r.choice(HOT) if r.random() < 0.6 else r.choice(DST + [0])

    def dst():
        return r.choice(HOT) if r.random() < 0.5 else r.choice(DST)

    def newlabel():
        lab[0] += 1
        return f"L{lab[0]}"

    def imm12():
        return r.choice([0, 1, -1, 2047, -2048, r.randint(-2048, 2047), r.randint(-64, 64)])

    def emit(s):
        out.append("  " + s)

    def plain():
        k = r.random()
        if k < 0.22:
            emit(f"{r.choice(RR)} x{dst()}, x{src()}, x{src()}")
        elif k < 0.32:
            emit(f"{r.choice(MUL)} x{dst()}, x{src()}, x{src()}")
        elif k < 0.47:
            emit(f"{r.choice(RI)} x{dst()}, x{src()}, {imm12()}")
        elif k < 0.55:
            op = r.choice(list(SHI))
            emit(f"{op} x{dst()}, x{src()}, {r.randint(0, SHI[op])}")
        elif k < 0.60:
            emit(f"{r.choice(['lui', 'auipc'])} x{dst()}, {r.randint(0, 0xfffff)}")
        elif k < 0.75:
            op = r.choice(list(LD))
            emit(f"{op} x{dst()}, {r.randrange(0, WIN, LD[op])}(x30)")
        elif k < 0.88:
            op = r.choice(list(ST))
            emit(f"{op} x{src()}, {r.randrange(0, WIN, ST[op])}(x30)")
        elif k < 0.93:
            if r.random() < 0.5:
                w, ops = 4, AMO_W
            else:
                w, ops = 8, AMO_D
            emit(f"addi x29, x30, {r.randrange(0, WIN, w)}")
            emit(f"{r.choice(ops)} x{dst()}, x{src()}, (x29)")
        elif k < 0.95:
            w, sfx = (4, "w") if r.random() < 0.5 else (8, "d")
            emit(f"addi x29, x30, {r.randrange(0, WIN, w)}")
            emit(f"lr.{sfx} x{dst()}, (x29)")
            if r.random() < 0.8:
                emit(f"sc.{sfx} x{dst()}, x{src()}, (x29)")
        elif k < 0.97:
            emit("fence")
        elif k < 0.985:
            emit(f"mv x{dst()}, x{src()}")
        else:
            csr = r.choice(["mscratch", "mepc", "mcause", "mtval", "mie", "mstatus"])
            if csr == "mstatus":  # read-only here: random writes could drop to U-mode or enable interrupts
                emit(f"csrr x{dst()}, mstatus")
            elif r.random() < 0.5:
                emit(f"{r.choice(['csrrw', 'csrrs', 'csrrc'])} x{dst()}, {csr}, x{src()}")
            else:
                emit(f"{r.choice(['csrrwi', 'csrrsi', 'csrrci'])} x{dst()}, {csr}, {r.randint(0, 31)}")

    def forward_branch():
        l = newlabel()
        c = r.random()
        if c < 0.75:
            emit(f"{r.choice(BR)} x{src()}, x{src()}, {l}")
        elif c < 0.9:
            emit(f"{r.choice(['beqz', 'bnez'])} x{src()}, {l}")
        else:
            emit(f"j {l}")
        pending.append([r.randint(1, 6), l])

    def loop():
        l = newlabel()
        emit(f"li x28, {r.randint(2, 12)}")
        out.append(f"{l}:")
        for _ in range(r.randint(2, 8)):
            plain()
        emit("addi x28, x28, -1")
        emit(f"bnez x28, {l}")

    def jalr_fwd():
        l = newlabel()
        emit(f"la x29, {l}")
        emit(f"jalr x{r.choice([0, 1, 5])}, 0(x29)")
        pending.append([r.randint(1, 4), l])

    out.append('#include "riscv_test.h"')
    out.append('#include "test_macros.h"')
    out.append("RVTEST_RV64M")
    out.append("RVTEST_CODE_BEGIN")
    emit("la x30, rdata")
    for i in [x for x in range(1, 30) if x != 3] + [31]:
        emit(f"li x{i}, {r.getrandbits(64) if r.random() < 0.5 else r.choice([0, 1, -1, 0x7fffffffffffffff, -0x8000000000000000, 0xffffffff, 0x80000000])}")
    emit("la x30, rdata")
    emit("li x3, 1")

    count = 0
    while count < n:
        k = r.random()
        if k < 0.10:
            forward_branch()
        elif k < 0.12:
            loop()
        elif k < 0.13:
            jalr_fwd()
        else:
            plain()
        count += 1
        for p in pending[:]:
            p[0] -= 1
            if p[0] <= 0:
                out.append(f"{p[1]}:")
                pending.remove(p)
    for p in pending:
        out.append(f"{p[1]}:")
    emit("TEST_PASSFAIL")
    out.append("RVTEST_CODE_END")
    out.append("  .data")
    out.append("RVTEST_DATA_BEGIN")
    out.append("  .align 4")
    out.append("rdata:")
    for _ in range(WIN // 8 + 2):
        out.append(f"  .dword 0x{r.getrandbits(64):x}")
    out.append("RVTEST_DATA_END")
    print("\n".join(out))


main()
