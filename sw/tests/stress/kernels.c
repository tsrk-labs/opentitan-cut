// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
// Portable kernels (see kernels.h): built for the target and for the host.
#include "kernels.h"

uint32_t xorshift32(uint32_t *s) {
  uint32_t x = *s;
  x ^= x << 13;
  x ^= x >> 17;
  x ^= x << 5;
  *s = x;
  return x;
}

// FNV-1a style fold: one multiply per word.
uint32_t fnv(uint32_t h, uint32_t v) { return (h ^ v) * 0x01000193u; }

void k_fill(uint8_t *buf, uint32_t n, uint32_t seed) {
  for (uint32_t i = 0; i < n; i++) buf[i] = (uint8_t)xorshift32(&seed);
}

// CRC-32 (IEEE, reflected 0xEDB88320), one bit at a time: shifts and branches.
uint32_t k_crc32_bitwise(const uint8_t *buf, uint32_t n) {
  uint32_t crc = 0xffffffffu;
  for (uint32_t i = 0; i < n; i++) {
    crc ^= buf[i];
    for (int b = 0; b < 8; b++) crc = (crc >> 1) ^ (0xedb88320u & (0u - (crc & 1u)));
  }
  return ~crc;
}

// Same CRC table-driven: a 1 KiB table lookup per byte (load-heavy).
uint32_t k_crc32_table(const uint8_t *buf, uint32_t n, uint32_t *table) {
  for (uint32_t i = 0; i < 256; i++) {
    uint32_t c = i;
    for (int b = 0; b < 8; b++) c = (c >> 1) ^ (0xedb88320u & (0u - (c & 1u)));
    table[i] = c;
  }
  uint32_t crc = 0xffffffffu;
  for (uint32_t i = 0; i < n; i++) crc = table[(crc ^ buf[i]) & 0xffu] ^ (crc >> 8);
  return ~crc;
}

// C = A * B, N x N int32, entries in [-2048, 2047]: |c| < 24 * 2^22 fits.
uint32_t k_matmul(int32_t *a, int32_t *b, int32_t *c, uint32_t seed) {
  const uint32_t n = K_MAT_N;
  for (uint32_t i = 0; i < n * n; i++) {
    a[i] = (int32_t)(xorshift32(&seed) & 0xfffu) - 2048;
    b[i] = (int32_t)(xorshift32(&seed) & 0xfffu) - 2048;
  }
  for (uint32_t i = 0; i < n; i++) {
    for (uint32_t j = 0; j < n; j++) {
      int32_t acc = 0;
      for (uint32_t k = 0; k < n; k++) acc += a[i * n + k] * b[k * n + j];
      c[i * n + j] = acc;
    }
  }
  uint32_t h = 0x811c9dc5u;
  for (uint32_t i = 0; i < n * n; i++) h = fnv(h, (uint32_t)c[i]);
  return h;
}

static void sift_down(uint32_t *v, uint32_t root, uint32_t end) {
  while (2 * root + 1 < end) {
    uint32_t child = 2 * root + 1;
    if (child + 1 < end && v[child] < v[child + 1]) child++;
    if (v[root] >= v[child]) return;
    uint32_t t = v[root];
    v[root] = v[child];
    v[child] = t;
    root = child;
  }
}

// Heapsort of pseudo-random words; the digest includes an order check.
uint32_t k_heapsort(uint32_t *v, uint32_t seed) {
  const uint32_t n = K_SORT_N;
  for (uint32_t i = 0; i < n; i++) v[i] = xorshift32(&seed);
  for (uint32_t i = n / 2; i-- > 0;) sift_down(v, i, n);
  for (uint32_t end = n - 1; end > 0; end--) {
    uint32_t t = v[0];
    v[0] = v[end];
    v[end] = t;
    sift_down(v, 0, end);
  }
  uint32_t h = 0x811c9dc5u, unsorted = 0;
  for (uint32_t i = 0; i < n; i++) {
    if (i && v[i - 1] > v[i]) unsorted++;
    h = fnv(h, v[i]);
  }
  return h ^ (unsorted * 0x9e3779b9u);
}

// Unsigned and signed division / remainder with divisors of every width.
uint32_t k_divmod(uint32_t seed) {
  uint32_t h = 0x811c9dc5u, bad = 0;
  for (uint32_t i = 0; i < K_DIV_N; i++) {
    uint32_t a = xorshift32(&seed);
    uint32_t b = xorshift32(&seed) >> (i & 31u);
    if (b == 0) b = 7;
    uint32_t q = a / b, r = a % b;
    if (q * b + r != a || r >= b) bad++;
    int32_t sa = (int32_t)a, sb = (int32_t)b;
    if (i & 1u) sb = -sb;              // b < 2^31 after the shift for i & 31 != 0
    if (sa == INT32_MIN && sb == -1) sb = 3;
    int32_t sq = sa / sb, sr = sa % sb;
    if ((uint32_t)sq * (uint32_t)sb + (uint32_t)sr != (uint32_t)sa) bad++;
    h = fnv(fnv(fnv(fnv(h, q), r), (uint32_t)sq), (uint32_t)sr);
  }
  return h ^ (bad * 0x9e3779b9u);
}

// 64-bit products (mul + mulhu / mulh on RV32) and 64-bit adds and shifts.
uint32_t k_mul64(uint32_t seed) {
  uint64_t acc = 0x0123456789abcdefull;
  int64_t sacc = 0;
  for (uint32_t i = 0; i < K_MUL64_N; i++) {
    uint32_t a = xorshift32(&seed), b = xorshift32(&seed);
    uint64_t p = (uint64_t)a * b;
    acc = (acc ^ p) + (acc >> 7) + (p << 3);
    int64_t sp = (int64_t)(int32_t)a * (int32_t)b;   // |sp| <= 2^62
    sacc = (sacc >> 1) + (sp >> 2);                   // stays well inside int64
  }
  return (uint32_t)acc ^ (uint32_t)(acc >> 32) ^ (uint32_t)sacc ^ (uint32_t)((uint64_t)sacc >> 32);
}

// Mandelbrot set in Q12 fixed point: re in [-2.5, 1.0), im in [-1.25, 1.25).
// While |z| <= 2, |zr| <= 6.5 and |zi| <= 5.25 after an update, so the
// products stay below 2^31.
uint32_t k_mandel(uint8_t *iters) {
  uint32_t h = 0x811c9dc5u;
  for (uint32_t y = 0; y < K_MANDEL_H; y++) {
    int32_t ci = -5120 + (int32_t)((y * 10240u) / K_MANDEL_H);
    for (uint32_t x = 0; x < K_MANDEL_W; x++) {
      int32_t cr = -10240 + (int32_t)((x * 14336u) / K_MANDEL_W);
      int32_t zr = 0, zi = 0;
      uint32_t it = 0;
      while (it < K_MANDEL_IT) {
        int32_t zr2 = (zr * zr) / 4096, zi2 = (zi * zi) / 4096;
        if (zr2 + zi2 > 4 * 4096) break;
        zi = (zr * zi) / 2048 + ci;
        zr = zr2 - zi2 + cr;
        it++;
      }
      iters[y * K_MANDEL_W + x] = (uint8_t)it;
      h = fnv(h, it);
    }
  }
  return h;
}

__attribute__((noinline)) static uint32_t fib(uint32_t n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }

uint32_t k_fib(uint32_t n) { return fib(n); }

// Sieve of Eratosthenes over a byte array: returns the prime count.
uint32_t k_sieve(uint8_t *flags) {
  const uint32_t n = K_SIEVE_N;
  for (uint32_t i = 0; i < n; i++) flags[i] = 1;
  flags[0] = flags[1] = 0;
  for (uint32_t i = 2; i * i < n; i++)
    if (flags[i])
      for (uint32_t j = i * i; j < n; j += i) flags[j] = 0;
  uint32_t count = 0;
  for (uint32_t i = 0; i < n; i++) count += flags[i];
  return count;
}

// Copies with byte, halfword and word accesses at shifted offsets.
uint32_t k_copy(uint8_t *dst, const uint8_t *src, uint32_t n) {
  for (uint32_t i = 0; i < n; i++) dst[i] = src[i];
  uint32_t h = 0x811c9dc5u;
  for (uint32_t i = 0; i < n; i += 4)
    h = fnv(h, (uint32_t)dst[i] | (uint32_t)dst[i + 1] << 8 | (uint32_t)dst[i + 2] << 16 |
                   (uint32_t)dst[i + 3] << 24);
  uint16_t *d16 = (uint16_t *)dst;
  for (uint32_t i = 0; i < n / 2; i++) d16[i] = (uint16_t)(d16[i] + i);
  uint32_t *d32 = (uint32_t *)dst;
  for (uint32_t i = 0; i < n / 4; i++) {
    d32[i] = (d32[i] << 3 | d32[i] >> 29) ^ i;
    h = fnv(h, d32[i]);
  }
  return h;
}
