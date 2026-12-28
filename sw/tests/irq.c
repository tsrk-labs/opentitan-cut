// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
// Interrupt test: CLINT timer (MTI) and software (MSI) interrupts, PLIC
// external interrupts from the TRNG (ID 14) and OTBN done (ID 12; not in the
// FPGA build, ICS55_NO_OTBN).
#include "testlib.h"
#include "autogen/otbn_regs.h"
#include "autogen/rv_plic_regs.h"

#define CLINT(off) REG32(TOP_CLINT_BASE_ADDR + (off))
#define PLIC(off)  REG32(TOP_RV_PLIC_BASE_ADDR + (off))
#define OTBN(off)  REG32(TOP_OTBN_BASE_ADDR + (off))
#define MCAUSE_MSI 0x80000003u
#define MCAUSE_MTI 0x80000007u
#define MCAUSE_MEI 0x8000000Bu

static volatile uint32_t n_mti, n_msi, n_mei, last_id;

int test_irq(uint32_t mcause) {
  switch (mcause) {
    case MCAUSE_MTI:
      n_mti++;
      CLINT(CLINT_MTIMECMP_HI_REG_OFFSET) = 0xFFFFFFFFu;   // stop it
      return 1;
    case MCAUSE_MSI:
      n_msi++;
      CLINT(CLINT_MSIP_REG_OFFSET) = 0;
      return 1;
    case MCAUSE_MEI: {
      uint32_t id = PLIC(RV_PLIC_CC0_REG_OFFSET);          // claim
      last_id = id;
      n_mei++;
      if (id == TOP_IRQ_TRNG) {
        REG32(TOP_TRNG_BASE_ADDR + TRNG_CTRL_REG_OFFSET) = 0;   // source off
      } else if (id == TOP_IRQ_OTBN_DONE) {
        OTBN(OTBN_INTR_STATE_REG_OFFSET) = 1u << OTBN_INTR_STATE_DONE_BIT;  // W1C
      }
      PLIC(RV_PLIC_CC0_REG_OFFSET) = id;                    // complete
      return 1;
    }
    default:
      return 0;
  }
}

static int wait_for(volatile uint32_t *cnt, uint32_t target, uint32_t spins) {
  while (spins--) {
    if (*cnt >= target) return 1;
  }
  return 0;
}

int main(void) {
  puts_("irq test\r\n");
  // Enable machine timer, software and external interrupts globally.
  __asm__ volatile("csrs mie, %0" ::"r"((1u << 3) | (1u << 7) | (1u << 11)));
  __asm__ volatile("csrs mstatus, %0" ::"r"(1u << 3));

  // 1. CLINT timer: fire ~2000 cycles from now.
  uint32_t now = CLINT(CLINT_MTIME_LO_REG_OFFSET);
  CLINT(CLINT_MTIMECMP_HI_REG_OFFSET) = 0xFFFFFFFFu;
  CLINT(CLINT_MTIMECMP_LO_REG_OFFSET) = now + 2000;
  CLINT(CLINT_MTIMECMP_HI_REG_OFFSET) = CLINT(CLINT_MTIME_HI_REG_OFFSET);
  check(wait_for(&n_mti, 1, 100000), "timer interrupt");
  check(CLINT(CLINT_MTIME_LO_REG_OFFSET) - now >= 2000, "mtime advanced");

  // 2. CLINT software interrupt.
  CLINT(CLINT_MSIP_REG_OFFSET) = 1;
  check(wait_for(&n_msi, 1, 10000), "software interrupt");

  // 3. PLIC: TRNG data-available interrupt (level, ID 14).
  PLIC(RV_PLIC_PRIO_0_REG_OFFSET + 4 * TOP_IRQ_TRNG) = 1;
  PLIC(RV_PLIC_PRIO_0_REG_OFFSET + 4 * TOP_IRQ_OTBN_DONE) = 2;
  PLIC(RV_PLIC_THRESHOLD0_REG_OFFSET) = 0;
  PLIC(RV_PLIC_IE0_REG_OFFSET) = (1u << TOP_IRQ_TRNG) | (1u << TOP_IRQ_OTBN_DONE);
  REG32(TOP_TRNG_BASE_ADDR + TRNG_CTRL_REG_OFFSET) = 1;   // INTR_EN
  check(wait_for(&n_mei, 1, 200000), "trng external interrupt");
  check(last_id == TOP_IRQ_TRNG, "plic claim id = trng");

#ifndef ICS55_NO_OTBN
  // 4. PLIC: OTBN done (run a one-instruction program: ecall).
  while (OTBN(OTBN_STATUS_REG_OFFSET) != 0) {
  }
  OTBN(OTBN_IMEM_REG_OFFSET) = 0x00000073u;               // ecall
  OTBN(OTBN_INTR_ENABLE_REG_OFFSET) = 1u << OTBN_INTR_STATE_DONE_BIT;
  OTBN(OTBN_CMD_REG_OFFSET) = 0xd8u;                       // EXECUTE
  check(wait_for(&n_mei, 2, 200000), "otbn done interrupt");
  check(last_id == TOP_IRQ_OTBN_DONE, "plic claim id = otbn");
  check(OTBN(OTBN_ERR_BITS_REG_OFFSET) == 0, "otbn err_bits");
#endif

  puts_("mti=");
  puthex(n_mti);
  puts_(" msi=");
  puthex(n_msi);
  puts_(" mei=");
  puthex(n_mei);
  puts_("\r\n");
  return 0;
}
