// tmac_base.c - ternary-weight dot product in plain RV32I: 64 int8
// activations times 64 weights in {-1, 0, +1}, repeated 8 times.
// Weights are stored one per byte, and each is applied with compare and
// add/subtract (no multiply needed). Baseline for tmac.c.
#include "bench.h"

#define N 64
static int8_t x[N], wt[N];

static void make_data(void) {
    uint32_t seed = 11u;
    for (int i = 0; i < N; i++) {
        x[i] = (int8_t)xorshift32(&seed);
        uint32_t t = xorshift32(&seed) & 3u;           // 1 -> +1, 2 -> -1, else 0
        wt[i] = (t == 1u) ? 1 : (t == 2u) ? -1 : 0;
    }
}

int main(void) {
    make_data();
    int32_t total = 0;
    for (int r = 0; r < 8; r++) {
        int32_t acc = 0;
        for (int i = 0; i < N; i++) {
            if (wt[i] > 0)      acc += x[i];
            else if (wt[i] < 0) acc -= x[i];
        }
        total += acc ^ r;
    }
    return total == EXPECT_TERN ? 0 : 1;
}
