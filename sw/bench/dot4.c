// dot4.c - the same 64-element int8 dot product as dot.c, repeated 8 times,
// using the custom DOT4 instruction: one instruction per 4 multiply-adds.
// The data is generated exactly as in dot.c, then packed 4 bytes per word
// (the packing is included in the measured time).
#include "bench.h"

#define N 64
static int8_t x[N], w[N];
static uint32_t px[N / 4], pw[N / 4];

int main(void) {
    uint32_t seed = 7u;
    for (int i = 0; i < N; i++) {
        x[i] = (int8_t)xorshift32(&seed);
        w[i] = (int8_t)xorshift32(&seed);
    }
    for (int i = 0; i < N / 4; i++) {
        px[i] = pack4(&x[4 * i]);
        pw[i] = pack4(&w[4 * i]);
    }
    int32_t total = 0;
    for (int r = 0; r < 8; r++) {
        int32_t acc = 0;
        for (int i = 0; i < N / 4; i++) acc = dot4(acc, px[i], pw[i]);
        total += acc ^ r;
    }
    return total == EXPECT_DOT ? 0 : 1;      // same answer as dot.c
}
