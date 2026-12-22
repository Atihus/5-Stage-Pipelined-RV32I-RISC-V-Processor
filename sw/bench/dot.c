// dot.c - 64-element signed 8-bit dot product, repeated 8 times.
// This is the plain-RV32I baseline for Phase 4's custom instruction:
// without a multiplier, every product is a shift-and-add loop.
#include "bench.h"

#define N 64
static int8_t x[N], w[N];

int main(void) {
    uint32_t seed = 7u;
    for (int i = 0; i < N; i++) {
        x[i] = (int8_t)xorshift32(&seed);
        w[i] = (int8_t)xorshift32(&seed);
    }
    int32_t total = 0;
    for (int r = 0; r < 8; r++) {
        int32_t acc = 0;
        for (int i = 0; i < N; i++) acc += mul32(x[i], w[i]);
        total += acc ^ r;
    }
    return total == EXPECT_DOT ? 0 : 1;
}
