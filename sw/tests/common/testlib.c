// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
#include "testlib.h"
#include "autogen/uart_regs.h"

static int failures;

void putc_(char c) {
  while (REG32(TOP_UART0_BASE_ADDR + UART_STATUS_REG_OFFSET) & (1u << UART_STATUS_TXFULL_BIT)) {
  }
  REG32(TOP_UART0_BASE_ADDR + UART_WDATA_REG_OFFSET) = (uint8_t)c;
}

void puts_(const char *s) {
  while (*s) putc_(*s++);
}

void puthex(uint32_t v) {
  for (int i = 28; i >= 0; i -= 4) putc_("0123456789abcdef"[(v >> i) & 0xf]);
}

void check(int cond, const char *msg) {
  if (!cond) {
    failures++;
    puts_("check failed: ");
    puts_(msg);
    puts_("\r\n");
  }
}

void test_finish(void) {
  puts_(failures ? "FAIL\r\n" : "PASS\r\n");
  for (;;) __asm__ volatile("wfi");
}

// Interrupt hook for tests: return nonzero if the interrupt was handled.
__attribute__((weak)) int test_irq(uint32_t mcause) {
  (void)mcause;
  return 0;
}

void test_trap(void) {
  uint32_t mcause, mepc, mtval;
  __asm__ volatile("csrr %0, mcause" : "=r"(mcause));
  if ((mcause & 0x80000000u) && test_irq(mcause)) {
    return;
  }
  __asm__ volatile("csrr %0, mepc" : "=r"(mepc));
  __asm__ volatile("csrr %0, mtval" : "=r"(mtval));
  puts_("trap mcause=");
  puthex(mcause);
  puts_(" mepc=");
  puthex(mepc);
  puts_(" mtval=");
  puthex(mtval);
  puts_("\r\nFAIL\r\n");
  for (;;) __asm__ volatile("wfi");
}
