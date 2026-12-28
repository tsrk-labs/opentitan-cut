// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// CPU + memory stress test with expected results and cycle counts.
//
//  1. Kernels (tests/stress/kernels.c): CRC32 bitwise and table-driven, copy,
//     matrix multiply, heapsort, div/rem, 64-bit multiply, Mandelbrot (Q12),
//     recursive Fibonacci, sieve. Each result is compared with the golden
//     value from the host build of the same source (stress_expected.h).
//     Every kernel runs with the ICache off (Ibex reset state, which is what
//     the ROM leaves) and then on; mcycle/minstret give cycles and CPI.
//  2. The table-driven CRC with its data in SRAM and in PSRAM.
//  3. Micro-benchmarks: cycles per dependent ALU op, MUL, MULH, DIV, load
//     from SRAM / PSRAM, store to SRAM / PSRAM.
//  4. RISC-V M-extension corner cases (division by zero, overflow, MULH*).
//  5. Misaligned word and halfword loads/stores (Ibex splits them).
// Prints "PASS" when every result matches.
#include "kernels.h"
#include "stress_expected.h"
#include "testlib.h"

#define CSR_CPUCTRLSTS 0x7c0   // Ibex: bit 0 = icache_enable

// Code, data, bss and stack are in PSRAM (psram.ld). SRAM is free while
// this test runs (the ROM is done with it): buffers at its start.
#define SRAM_BUF ((uint8_t *)(uintptr_t)TOP_SRAM_MAIN_BASE_ADDR)

static uint32_t psram_buf32[K_SIEVE_N / 4 + 1];   // >= K_CRC_BYTES as well
static uint32_t copy_dst32[K_COPY_BYTES / 4];
static uint32_t crc_table[256];
static int32_t ma[K_MAT_N * K_MAT_N], mb[K_MAT_N * K_MAT_N], mc[K_MAT_N * K_MAT_N];
static uint32_t sortv[K_SORT_N];
static uint8_t mandel_iters[K_MANDEL_W * K_MANDEL_H];

static inline uint32_t rdcycle(void) {
  uint32_t v;
  __asm__ volatile("csrr %0, mcycle" : "=r"(v));
  return v;
}
static inline uint32_t rdinstret(void) {
  uint32_t v;
  __asm__ volatile("csrr %0, minstret" : "=r"(v));
  return v;
}

static void icache(int on) {
  if (on) {
    __asm__ volatile("csrsi %0, 1\n fence.i" ::"i"(CSR_CPUCTRLSTS) : "memory");
  } else {
    __asm__ volatile("csrci %0, 1\n fence.i" ::"i"(CSR_CPUCTRLSTS) : "memory");
  }
}

static void putdec(uint32_t v) {
  char b[11];
  int i = 0;
  do {
    b[i++] = (char)('0' + v % 10);
    v /= 10;
  } while (v);
  while (i) putc_(b[--i]);
}

static void putdec_w(uint32_t v, int width) {
  uint32_t t = v;
  int d = 1;
  while (t >= 10) {
    t /= 10;
    d++;
  }
  for (; d < width; d++) putc_(' ');
  putdec(v);
}

// x / 100 with two decimals.
static void putfix2(uint32_t x100) {
  putdec(x100 / 100);
  putc_('.');
  putc_((char)('0' + (x100 / 10) % 10));
  putc_((char)('0' + x100 % 10));
}

static void pad(const char *s, int width) {
  int n = 0;
  while (s[n]) n++;
  puts_(s);
  for (; n < width; n++) putc_(' ');
}

static int failures_local;

// ---- 1. kernels ---------------------------------------------------------------------

enum { K_CRC, K_CRCT, K_COPY, K_MAT, K_SORT, K_DIV, K_M64, K_MANDEL, K_FIB, K_SIEVE, K_N };
static const char *const kname[K_N] = {"crc32 bitwise", "crc32 table",  "copy b/h/w",
                                       "matmul 24x24",  "heapsort 2048", "div/rem 4000",
                                       "mul64 4000",    "mandelbrot",    "fib(22)",
                                       "sieve 50000"};
static const uint32_t kexp[K_N] = {EXP_CRC32,  EXP_CRC32T, EXP_COPY,   EXP_MATMUL, EXP_HEAPSORT,
                                   EXP_DIVMOD, EXP_MUL64,  EXP_MANDEL, EXP_FIB,    EXP_SIEVE};

static uint32_t run_kernel(int k) {
  uint8_t *buf = (uint8_t *)psram_buf32;
  switch (k) {
    case K_CRC:
      k_fill(buf, K_CRC_BYTES, 0x1c550001u);
      return k_crc32_bitwise(buf, K_CRC_BYTES);
    case K_CRCT:
      k_fill(buf, K_CRC_BYTES, 0x1c550001u);
      return k_crc32_table(buf, K_CRC_BYTES, crc_table);
    case K_COPY:
      k_fill(buf, K_CRC_BYTES, 0x1c550001u);
      return k_copy((uint8_t *)copy_dst32, buf, K_COPY_BYTES);
    case K_MAT:
      return k_matmul(ma, mb, mc, 12345u);
    case K_SORT:
      return k_heapsort(sortv, 777u);
    case K_DIV:
      return k_divmod(2024u);
    case K_M64:
      return k_mul64(99u);
    case K_MANDEL:
      return k_mandel(mandel_iters);
    case K_FIB:
      return k_fib(K_FIB_N);
    default:
      return k_sieve(buf);
  }
}

static uint32_t cyc_off[K_N];

static void kernels(int ic) {
  icache(ic);
  puts_(ic ? "\r\n-- kernels, ICache ON (code from PSRAM through the ICache)\r\n"
           : "\r\n-- kernels, ICache OFF (reset state: every fetch goes to PSRAM)\r\n");
  puts_("kernel          result    expected  ok      cycles     instret   CPI");
  puts_(ic ? "  speedup\r\n" : "\r\n");
  for (int k = 0; k < K_N; k++) {
    uint32_t c0 = rdcycle(), i0 = rdinstret();
    uint32_t r = run_kernel(k);
    uint32_t c = rdcycle() - c0, n = rdinstret() - i0;
    int ok = r == kexp[k];
    if (!ok) failures_local++;
    check(ok, kname[k]);
    pad(kname[k], 16);
    puthex(r);
    putc_(' ');
    puthex(kexp[k]);
    puts_(ok ? "  ok " : "  BAD");
    putdec_w(c, 12);
    putdec_w(n, 12);
    puts_("  ");
    putfix2(n >= 100 ? c / (n / 100) : 0);
    if (ic) {
      puts_("  x");
      putfix2(c >= 100 ? cyc_off[k] / (c / 100) : 0);
    } else {
      cyc_off[k] = c;
    }
    puts_("\r\n");
  }
}

static void mandel_art(void) {
  static const char shade[] = " .:-=+*#%@";
  puts_("\r\nMandelbrot (iterations, Q12 fixed point):\r\n");
  for (uint32_t y = 0; y < K_MANDEL_H; y++) {
    for (uint32_t x = 0; x < K_MANDEL_W; x++) {
      uint32_t it = mandel_iters[y * K_MANDEL_W + x];
      putc_(it >= K_MANDEL_IT ? '@' : shade[(it * 9) / K_MANDEL_IT]);
    }
    puts_("\r\n");
  }
}

// ---- 2. same kernel, data in SRAM vs PSRAM ------------------------------------------

static void sram_vs_psram(void) {
  // The 1 KiB lookup table sits in SRAM for both runs, so only the data moves.
  uint32_t *table = (uint32_t *)(uintptr_t)(TOP_SRAM_MAIN_BASE_ADDR + K_CRC_BYTES);
  puts_("\r\n-- crc32 table over 16 KiB, ICache on, table in SRAM: data in SRAM vs PSRAM\r\n");
  uint8_t *where[2] = {SRAM_BUF, (uint8_t *)psram_buf32};
  const char *name[2] = {"SRAM ", "PSRAM"};
  uint32_t cyc[2];
  for (int w = 0; w < 2; w++) {
    k_fill(where[w], K_CRC_BYTES, 0x1c550001u);
    uint32_t c0 = rdcycle();
    uint32_t r = k_crc32_table(where[w], K_CRC_BYTES, table);
    cyc[w] = rdcycle() - c0;
    check(r == EXP_CRC32T, "crc32 table SRAM/PSRAM");
    puts_(name[w]);
    puts_("  ");
    puthex(r);
    puts_(r == EXP_CRC32T ? " ok " : " BAD");
    putdec_w(cyc[w], 10);
    puts_(" cycles  ");
    putfix2(cyc[w] / (K_CRC_BYTES / 100));
    puts_(" cycles/byte\r\n");
  }
}

// ---- 3. micro-benchmarks ------------------------------------------------------------

// 32 dependent operations between two mcycle reads; run twice so the second
// run hits the ICache. Result: cycles per operation x 100.
#define BENCH(name, setup, insn)                                                          \
  static uint32_t name(void) {                                                            \
    uint32_t best = 0xffffffffu;                                                           \
    for (int rep = 0; rep < 2; rep++) {                                                    \
      uint32_t t0, t1;                                                                     \
      setup;                                                                               \
      __asm__ volatile("csrr %0, mcycle\n .rept 32\n " insn "\n .endr\n csrr %1, mcycle" \
                       : "=&r"(t0), "=&r"(t1), "+r"(x)                                     \
                       : "r"(y)                                                            \
                       : "memory");                                                        \
      if (t1 - t0 < best) best = t1 - t0;                                                  \
    }                                                                                      \
    return best * 100u / 32u;                                                              \
  }

static volatile uint32_t psram_word;   // in .bss = PSRAM
#define SRAM_WORD ((volatile uint32_t *)(uintptr_t)(TOP_SRAM_MAIN_BASE_ADDR + 0x6f00u))

BENCH(b_add, uint32_t x = 1; uint32_t y = 3, "add %2, %2, %3")
BENCH(b_mul, uint32_t x = 3; uint32_t y = 5, "mul %2, %2, %3")
BENCH(b_mulh, uint32_t x = 0x12345678; uint32_t y = 0x9abcdef1, "mulh %2, %2, %3")
BENCH(b_div, uint32_t x = 0xfedcba98; uint32_t y = 3, "divu %2, %2, %3")
BENCH(b_div0, uint32_t x = 0xfedcba98; uint32_t y = 0, "divu %2, %2, %3")
BENCH(b_ld_sram, uint32_t x = (uint32_t)(uintptr_t)SRAM_WORD; uint32_t y = 0;
      *SRAM_WORD = x, "lw %2, 0(%2)")
BENCH(b_ld_psram, uint32_t x = (uint32_t)(uintptr_t)&psram_word; uint32_t y = 0;
      psram_word = x, "lw %2, 0(%2)")
BENCH(b_st_sram, uint32_t x = (uint32_t)(uintptr_t)SRAM_WORD; uint32_t y = 0, "sw %3, 0(%2)")
BENCH(b_st_psram, uint32_t x = (uint32_t)(uintptr_t)&psram_word; uint32_t y = 0, "sw %3, 0(%2)")

static void microbench(void) {
  struct {
    const char *name;
    uint32_t (*fn)(void);
  } const b[] = {
      {"add (dependent)", b_add}, {"mul", b_mul},          {"mulh", b_mulh},
      {"divu", b_div},            {"divu by 0", b_div0},   {"load SRAM (chase)", b_ld_sram},
      {"load PSRAM (chase)", b_ld_psram}, {"store SRAM", b_st_sram}, {"store PSRAM", b_st_psram},
  };
  puts_("\r\n-- micro-benchmarks, ICache on: cycles per instruction (32 in a row)\r\n");
  for (unsigned i = 0; i < sizeof(b) / sizeof(b[0]); i++) {
    pad(b[i].name, 20);
    putfix2(b[i].fn());
    puts_("\r\n");
  }
}

// ---- 4. RISC-V M corner cases (values from the ISA spec) ----------------------------

#define OP(insn, a, b)                                                     \
  ({                                                                       \
    uint32_t r_;                                                           \
    __asm__ volatile(insn " %0, %1, %2" : "=r"(r_) : "r"(a), "r"(b));      \
    r_;                                                                    \
  })

static void m_corner_cases(void) {
  struct {
    const char *what;
    uint32_t got, exp;
  } const t[] = {
      {"div  x/0 = -1", OP("div", 1234u, 0u), 0xffffffffu},
      {"divu x/0 = 2^32-1", OP("divu", 1234u, 0u), 0xffffffffu},
      {"rem  x%0 = x", OP("rem", 0x80001234u, 0u), 0x80001234u},
      {"remu x%0 = x", OP("remu", 1234u, 0u), 1234u},
      {"div  INT_MIN/-1", OP("div", 0x80000000u, 0xffffffffu), 0x80000000u},
      {"rem  INT_MIN%-1", OP("rem", 0x80000000u, 0xffffffffu), 0u},
      {"div  -7/2 = -3", OP("div", 0xfffffff9u, 2u), 0xfffffffdu},
      {"rem  -7%2 = -1", OP("rem", 0xfffffff9u, 2u), 0xffffffffu},
      {"mulh  -1*-1", OP("mulh", 0xffffffffu, 0xffffffffu), 0u},
      {"mulhu max*max", OP("mulhu", 0xffffffffu, 0xffffffffu), 0xfffffffeu},
      {"mulhsu -1*max", OP("mulhsu", 0xffffffffu, 0xffffffffu), 0xffffffffu},
      {"mulh INT_MIN^2", OP("mulh", 0x80000000u, 0x80000000u), 0x40000000u},
      {"mul  INT_MIN*-1", OP("mul", 0x80000000u, 0xffffffffu), 0x80000000u},
  };
  puts_("\r\n-- RV32M corner cases\r\n");
  for (unsigned i = 0; i < sizeof(t) / sizeof(t[0]); i++) {
    int ok = t[i].got == t[i].exp;
    check(ok, t[i].what);
    if (!ok) failures_local++;
    pad(t[i].what, 20);
    puthex(t[i].got);
    puts_(ok ? "  ok\r\n" : "  BAD\r\n");
  }
}

// ---- 5. misaligned accesses ---------------------------------------------------------

static void misaligned(void) {
  puts_("\r\n-- misaligned loads/stores (SRAM and PSRAM)\r\n");
  uint8_t *where[2] = {SRAM_BUF + 0x5000, (uint8_t *)psram_buf32};
  int bad = 0;
  for (int w = 0; w < 2; w++) {
    volatile uint8_t *p = where[w];
    for (int i = 0; i < 16; i++) p[i] = (uint8_t)(0x10 + i);
    for (int off = 1; off < 4; off++) {
      uint32_t exp = (uint32_t)p[off] | (uint32_t)p[off + 1] << 8 | (uint32_t)p[off + 2] << 16 |
                     (uint32_t)p[off + 3] << 24;
      uint32_t got = *(volatile uint32_t *)(p + off);
      uint16_t got16 = *(volatile uint16_t *)(p + off);
      if (got != exp || got16 != (uint16_t)exp) bad++;
    }
    *(volatile uint32_t *)(p + 5) = 0xa1b2c3d4u;
    if (p[4] != 0x14 || p[5] != 0xd4 || p[6] != 0xc3 || p[7] != 0xb2 || p[8] != 0xa1 ||
        p[9] != 0x19)
      bad++;
    *(volatile uint16_t *)(p + 11) = 0xbeefu;
    if (p[10] != 0x1a || p[11] != 0xef || p[12] != 0xbe || p[13] != 0x1d) bad++;
  }
  check(bad == 0, "misaligned");
  if (bad) failures_local++;
  puts_(bad ? "misaligned BAD\r\n" : "word/half loads at +1..+3, word store at +1, half store at +3: ok\r\n");
}

int main(void) {
  puts_("stress: Ibex RV32IMC, ");
  putfix2(TOP_CLK_HZ / 10000u);
  puts_(" MHz\r\n");
  kernels(0);
  kernels(1);
  mandel_art();
  sram_vs_psram();
  microbench();
  m_corner_cases();
  misaligned();
  puts_("\r\nstress: ");
  putdec((uint32_t)failures_local);
  puts_(" mismatches\r\n");
  return 0;
}
