// sort.c - insertion sort of 128 pseudo-random words.
// Exercises: data-dependent branches, load-use pairs, inner loops.
#include "bench.h"

#define N 128
static uint32_t a[N];

int main(void) {
    uint32_t seed = 12345u, sum = 0;
    for (int i = 0; i < N; i++) a[i] = xorshift32(&seed) & 0xFFFFu;

    for (int i = 1; i < N; i++) {
        uint32_t key = a[i];
        int j = i - 1;
        while (j >= 0 && a[j] > key) { a[j + 1] = a[j]; j--; }
        a[j + 1] = key;
    }

    for (int i = 1; i < N; i++) if (a[i - 1] > a[i]) return 1;   // not sorted
    for (int i = 0; i < N; i++) sum ^= a[i] + (uint32_t)i;
    return sum == EXPECT_SORT ? 0 : 2;
}
