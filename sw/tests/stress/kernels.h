// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// Portable compute/memory kernels for the `stress` test. The same source is
// built for the target (riscv32 gcc, sw/tests/stress.c) and for the host
// (gen_expected.c), which produces the golden results the target compares
// against. Keep it free of undefined and target-dependent behaviour:
// fixed-width types, no signed overflow, no INT_MIN / -1.
#ifndef STRESS_KERNELS_H_
#define STRESS_KERNELS_H_
#include <stdint.h>

#define K_CRC_BYTES  (16u * 1024u)   // CRC32 buffer
#define K_MAT_N      24u             // matrix multiply N x N
#define K_SORT_N     2048u           // heapsort words
#define K_DIV_N      4000u           // division pairs
#define K_MUL64_N    4000u           // 64-bit products
#define K_MANDEL_W   48u             // Mandelbrot (Q12 fixed point)
#define K_MANDEL_H   20u
#define K_MANDEL_IT  64u
#define K_FIB_N      22u             // recursive Fibonacci: 17711
#define K_SIEVE_N    50000u          // primes below N: 5133
#define K_COPY_BYTES (8u * 1024u)    // byte/half/word copies

uint32_t xorshift32(uint32_t *s);
uint32_t fnv(uint32_t h, uint32_t v);

// Each kernel returns a 32-bit digest of everything it computed.
void     k_fill(uint8_t *buf, uint32_t n, uint32_t seed);
uint32_t k_crc32_bitwise(const uint8_t *buf, uint32_t n);
uint32_t k_crc32_table(const uint8_t *buf, uint32_t n, uint32_t *table /* 256 words */);
uint32_t k_matmul(int32_t *a, int32_t *b, int32_t *c, uint32_t seed);
uint32_t k_heapsort(uint32_t *v, uint32_t seed);
uint32_t k_divmod(uint32_t seed);
uint32_t k_mul64(uint32_t seed);
uint32_t k_mandel(uint8_t *iters /* W*H bytes */);
uint32_t k_fib(uint32_t n);
uint32_t k_sieve(uint8_t *flags /* K_SIEVE_N bytes */);
uint32_t k_copy(uint8_t *dst, const uint8_t *src, uint32_t n);
#endif
