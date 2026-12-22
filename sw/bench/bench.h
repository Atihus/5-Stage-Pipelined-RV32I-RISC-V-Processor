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

#endif
