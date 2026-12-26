// tmac.c - the same ternary dot product as tmac_base.c, using the custom TMAC
// instruction. Weights are packed 2 bits each (16 per word, 4x smaller than
// tmac_base.c), activations 4 per word. One TMAC does 4 weight-activation
// terms; four TMACs (byte 0..3) use up one weight word.
// Weight code: 00 = 0, 01 = +1, 11 = -1.
#include "bench.h"

#define N 64
static int8_t x[N], wt[N];
static uint32_t pa[N / 4];      // activations, 4 per word
static uint32_t pw[N / 16];     // weights, 16 per word

int main(void) {
    uint32_t seed = 11u;        // same data as tmac_base.c
    for (int i = 0; i < N; i++) {
        x[i] = (int8_t)xorshift32(&seed);
        uint32_t t = xorshift32(&seed) & 3u;
        wt[i] = (t == 1u) ? 1 : (t == 2u) ? -1 : 0;
    }
    for (int i = 0; i < N / 4; i++) pa[i] = pack4(&x[4 * i]);
    for (int j = 0; j < N / 16; j++) {
        uint32_t wv = 0;
        for (int i = 0; i < 16; i++) {
            int8_t v = wt[16 * j + i];
            uint32_t code = (v > 0) ? 1u : (v < 0) ? 3u : 0u;
            wv |= code << (2 * i);
        }
        pw[j] = wv;
    }

    int32_t total = 0;
    for (int r = 0; r < 8; r++) {
        int32_t acc = 0;
        for (int j = 0; j < N / 16; j++) {
            uint32_t wv = pw[j];
            TMAC(acc, pa[4 * j + 0], wv, 0);
            TMAC(acc, pa[4 * j + 1], wv, 1);
            TMAC(acc, pa[4 * j + 2], wv, 2);
            TMAC(acc, pa[4 * j + 3], wv, 3);
        }
        total += acc ^ r;
    }
    return total == EXPECT_TERN ? 0 : 1;     // same answer as tmac_base.c
}
