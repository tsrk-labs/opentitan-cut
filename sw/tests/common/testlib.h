// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
// Minimal bare-metal test library. The UART is already set up by the ROM.
// A test reports "PASS" / "FAIL <msg>" on the UART (the cocotb bench watches it).
#ifndef TESTLIB_H_
#define TESTLIB_H_
#include <stdint.h>
#include "top_ics55.h"

#define REG32(addr) (*(volatile uint32_t *)(uintptr_t)(addr))

void putc_(char c);
void puts_(const char *s);
void puthex(uint32_t v);
void check(int cond, const char *msg);   // records a failure, keeps going
void test_finish(void);                  // prints PASS/FAIL and parks
int main(void);
int test_irq(uint32_t mcause);      // optional interrupt hook (weak default)
#endif
