// listwalk.c - follow a shuffled linked list of 256 nodes, 4 times round.
// Exercises: pointer chasing, where every load feeds the next load's address
// (worst case for load-use stalls; also the access pattern caches dislike).
#include "bench.h"

#define N 256
static uint32_t next_idx[N];
static uint32_t value[N];

int main(void) {
    uint32_t order[N], seed = 99u;
    for (uint32_t i = 0; i < N; i++) order[i] = i;
    for (int i = N - 1; i > 0; i--) {                 // Fisher-Yates shuffle
        // pick j in [0, i] without division (RV32I has no divide):
        // draw from the next power of two and retry if too large
        uint32_t m = 1, j;
        while (m < (uint32_t)i) m = (m << 1) | 1u;
        do { j = xorshift32(&seed) & m; } while (j > (uint32_t)i);
        uint32_t t = order[i]; order[i] = order[j]; order[j] = t;
    }
    for (int i = 0; i < N; i++) {
        next_idx[order[i]] = order[(i + 1) & (N - 1)];
        value[i] = xorshift32(&seed) & 0xFFu;
    }

    uint32_t p = order[0], sum = 0;
    for (int k = 0; k < 4 * N; k++) { sum += value[p]; p = next_idx[p]; }
    return sum == EXPECT_LIST ? 0 : 1;
}
