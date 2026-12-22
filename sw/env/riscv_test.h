// riscv_test.h
// Minimal bare-metal environment for running the official riscv-tests
// (isa/rv32ui) on this core. It replaces the standard environment, which
// needs CSRs and traps that Phase 1 does not implement.
//
// End of test: store to TOHOST.  1 = PASS,  (TESTNUM << 1) | 1 = FAIL.

#ifndef RV32I_CORE_RISCV_TEST_H
#define RV32I_CORE_RISCV_TEST_H

#define TOHOST_ADDR 0x00010000

#define RVTEST_RV32U  .macro init; .endm
#define RVTEST_RV64U  RVTEST_RV32U

#define TESTNUM gp

#define RVTEST_CODE_BEGIN       \
        .section .text.init;    \
        .align 2;               \
        .globl _start;          \
_start:                         \
        li TESTNUM, 0;

#define RVTEST_CODE_END unimp

#define RVTEST_PASS             \
        li t0, TOHOST_ADDR;     \
        li t1, 1;               \
        sw t1, 0(t0);           \
1:      j 1b;

#define RVTEST_FAIL             \
        li t0, TOHOST_ADDR;     \
        slli t1, TESTNUM, 1;    \
        ori t1, t1, 1;          \
        sw t1, 0(t0);           \
1:      j 1b;

#define EXTRA_DATA

#define RVTEST_DATA_BEGIN       \
        EXTRA_DATA              \
        .align 4;               \
        .global begin_signature;\
begin_signature:

#define RVTEST_DATA_END         \
        .align 4;               \
        .global end_signature;  \
end_signature:

#endif
