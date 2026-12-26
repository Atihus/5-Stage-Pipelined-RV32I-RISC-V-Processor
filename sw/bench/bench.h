// bench.h - helpers shared by the benchmarks (no C library available).
#ifndef BENCH_H
#define BENCH_H

#include <stdint.h>
#include "expected.h"

// xorshift32: cheap pseudo-random numbers using only shifts and XORs
static inline uint32_t xorshift32(uint32_t *s) {
    uint32_t x = *s;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    return *s = x;
}

// RV32I has no multiply instruction, so multiply by shift-and-add.
// Phase 4's custom instruction is meant to replace loops like this.
static inline int32_t mul32(int32_t a, int32_t b) {
    uint32_t ua = (uint32_t)a, ub = (uint32_t)b, r = 0;
    while (ub) {
        if (ub & 1u) r += ua;
        ua <<= 1;
        ub >>= 1;
    }
    return (int32_t)r;
}

// ---------------- Phase 4 custom instructions ----------------
// DOT4: acc + sum of four int8 x int8 products (rs1, rs2 packed 4 x int8)
static inline int32_t dot4(int32_t acc, uint32_t a, uint32_t b) {
    __asm__(".insn r 0x0B, 0, 0, %0, %1, %2" : "+r"(acc) : "r"(a), "r"(b));
    return acc;
}

// TMAC: acc + sum of four (ternary weight x int8). w holds 16 ternary
// weights (2 bits each); K (0..3, a constant) picks which byte is used.
#define TMAC(acc, a, w, K) \
    __asm__(".insn r 0x0B, 1, " #K ", %0, %1, %2" : "+r"(acc) : "r"(a), "r"(w))

// pack four bytes into a word, byte 0 in bits [7:0]
static inline uint32_t pack4(const int8_t *p) {
    return (uint32_t)(uint8_t)p[0] | ((uint32_t)(uint8_t)p[1] << 8) |
           ((uint32_t)(uint8_t)p[2] << 16) | ((uint32_t)(uint8_t)p[3] << 24);
}

#endif
