// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
// TRNG register test plus a raw stream for host statistics (FPGA).
// Reads 1024 words through the register port, checks health status and a
// loose monobit / repeat bound, prints the first 8 words, then PASS/FAIL.
// Stream mode: if an 's' is already waiting in the UART RX FIFO when the
// checks are done (the host sends it before resuming the hart), the test
// streams words forever as hex lines instead of finishing (host:
// scripts/fpga_test.py trng; the ring entropy can only be judged on hardware).
#include "testlib.h"
#include "autogen/uart_regs.h"

// Next word; 0 with *ok = 0 if none arrives within ~10 ms (or the health
// test has failed: the core then stops for good).
static uint32_t trng_word(int *ok) {
  for (uint32_t spins = 0; spins < 200000; spins++) {
    uint32_t st = REG32(TOP_TRNG_BASE_ADDR + TRNG_STATUS_REG_OFFSET);
    if (st & (1u << TRNG_STATUS_DATA_VALID_BIT)) {
      *ok = 1;
      return REG32(TOP_TRNG_BASE_ADDR + TRNG_DATA_REG_OFFSET);
    }
    if (st & (1u << TRNG_STATUS_HEALTH_FAIL_BIT)) break;
  }
  *ok = 0;
  return 0;
}

static uint32_t popcount32(uint32_t v) {
  uint32_t n = 0;
  while (v) {
    v &= v - 1;
    n++;
  }
  return n;
}

#define UART(off) REG32(TOP_UART0_BASE_ADDR + (off))

int main(void) {
  puts_("trng_dump\r\n");
#ifdef TRNG_DUMP_WORDS
  const uint32_t n = TRNG_DUMP_WORDS;
#else
  const uint32_t n = 1024;
#endif
  uint32_t ones = 0, repeats = 0, prev = 0, got = 0;
  for (uint32_t i = 0; i < n; i++) {
    int ok;
    uint32_t w = trng_word(&ok);
    if (!ok) {
      puts_("no word after ");
      puthex(i);
      puts_("\r\n");
      break;
    }
    got++;
    if ((i & 127) == 127) {   // progress: words so far, cycles
      uint32_t c;
      __asm__ volatile("csrr %0, mcycle" : "=r"(c));
      puts_("w=");
      puthex(i + 1);
      puts_(" cyc=");
      puthex(c);
      puts_("\r\n");
    }
    ones += popcount32(w);
    if (i && w == prev) repeats++;
    prev = w;
    if (i < 8) {
      puthex(w);
      puts_("\r\n");
    }
  }
  uint32_t st = REG32(TOP_TRNG_BASE_ADDR + TRNG_STATUS_REG_OFFSET);
  puts_("ones=");
  puthex(ones);
  puts_(" of ");
  puthex(32 * got);
  puts_(" status=");
  puthex(st);
  puts_("\r\n");
  check(got == n, "trng words");
  check(!(st & (1u << TRNG_STATUS_HEALTH_FAIL_BIT)), "trng health");
  // 32 * n bits: expect half ones (1 sigma = sqrt(8 n)); allow +- 1/32 of the bits.
  check(ones > 16 * n - n && ones < 16 * n + n, "trng monobit");
  check(repeats == 0, "trng repeated word");
  if (!(UART(UART_STATUS_REG_OFFSET) & (1u << UART_STATUS_RXEMPTY_BIT)) &&
      (UART(UART_RDATA_REG_OFFSET) & 0xffu) == 's') {
    puts_("stream\r\n");
    for (;;) {
      int ok;
      uint32_t w = trng_word(&ok);
      if (!ok) {
        puts_("stalled\r\n");
        break;
      }
      puthex(w);
      puts_("\r\n");
    }
  }
  return 0;
}
