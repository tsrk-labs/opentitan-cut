// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
// First boot test: runs from PSRAM, checks sysctrl, main SRAM and PSRAM data.
#include "testlib.h"

int main(void) {
  puts_("hello from PSRAM\r\n");
  check(REG32(TOP_SYSCTRL_BASE_ADDR + SYSCTRL_CHIP_ID_REG_OFFSET) == SYSCTRL_CHIP_ID_VALUE,
        "chip id");
  REG32(TOP_SYSCTRL_BASE_ADDR + SYSCTRL_SCRATCH_REG_OFFSET) = 0xC0FFEE55u;
  check(REG32(TOP_SYSCTRL_BASE_ADDR + SYSCTRL_SCRATCH_REG_OFFSET) == 0xC0FFEE55u, "scratch");
  volatile uint32_t *sram = (volatile uint32_t *)TOP_SRAM_MAIN_BASE_ADDR;
  volatile uint32_t *psram = (volatile uint32_t *)0x10040000u;
  for (uint32_t i = 0; i < 16; i++) {
    sram[i] = 0x5A000000u + i;
    psram[i] = 0xA5000000u ^ (i * 0x01010101u);
  }
  for (uint32_t i = 0; i < 16; i++) {
    check(sram[i] == 0x5A000000u + i, "sram");
    check(psram[i] == (0xA5000000u ^ (i * 0x01010101u)), "psram");
  }
  volatile uint8_t *pb = (volatile uint8_t *)0x10040100u;
  pb[0] = 0x11; pb[1] = 0x22; pb[2] = 0x33; pb[3] = 0x44;
  check(*(volatile uint32_t *)pb == 0x44332211u, "psram bytes");
  return 0;
}
