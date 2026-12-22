// crc32.c - bitwise CRC-32 (IEEE 802.3) over 512 bytes.
// Exercises: a tight loop with a hard-to-predict branch on every bit.
#include "bench.h"

#define N 512
static uint8_t buf[N];

int main(void) {
    uint32_t seed = 2026u;
    for (int i = 0; i < N; i++) buf[i] = (uint8_t)xorshift32(&seed);

    uint32_t crc = 0xFFFFFFFFu;
    for (int i = 0; i < N; i++) {
        crc ^= buf[i];
        for (int b = 0; b < 8; b++) {
            if (crc & 1u) crc = (crc >> 1) ^ 0xEDB88320u;
            else          crc >>= 1;
        }
    }
    crc = ~crc;
    return crc == EXPECT_CRC ? 0 : 1;
}
