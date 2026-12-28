// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
// OTBN smoke test: load tests/otbn/otbn_smoke.s, run it, check the 256-bit add
// result, that RND/URND delivered non-trivial data (TRNG -> EDN path), that
// OTBN reports no errors, and that the TRNG register port works too.
#include "testlib.h"
#include "autogen/otbn_regs.h"
#include "otbn_smoke.h"

#define OTBN(off) REG32(TOP_OTBN_BASE_ADDR + (off))
#define OTBN_CMD_EXECUTE 0xd8u
#define OTBN_STATUS_IDLE 0x00u

static int wait_idle(uint32_t limit) {
  for (uint32_t i = 0; i < limit; i++) {
    if (OTBN(OTBN_STATUS_REG_OFFSET) == OTBN_STATUS_IDLE) return 0;
  }
  return -1;
}

int main(void) {
  puts_("otbn smoke\r\n");
  // After reset OTBN securely wipes its memories (OTP key from sysctrl).
  check(wait_idle(100000) == 0, "otbn idle after reset");

  for (uint32_t i = 0; i < OTBN_SMOKE_IMEM_WORDS; i++) {
    OTBN(OTBN_IMEM_REG_OFFSET + 4 * i) = otbn_smoke_imem[i];
  }
  for (uint32_t i = 0; i < OTBN_SMOKE_DMEM_WORDS; i++) {
    OTBN(OTBN_DMEM_REG_OFFSET + 4 * i) = otbn_smoke_dmem[i];
  }
  OTBN(OTBN_CMD_REG_OFFSET) = OTBN_CMD_EXECUTE;
  check(wait_idle(200000) == 0, "otbn finished");
  uint32_t err = OTBN(OTBN_ERR_BITS_REG_OFFSET);
  puts_("err_bits=");
  puthex(err);
  puts_(" insn_cnt=");
  puthex(OTBN(OTBN_INSN_CNT_REG_OFFSET));
  puts_("\r\n");
  check(err == 0, "otbn err_bits");

  // 256-bit add, little-endian words.
  uint32_t carry = 0;
  for (uint32_t i = 0; i < 8; i++) {
    uint32_t a = otbn_smoke_dmem[OTBN_SMOKE_SYM_OP_A / 4 + i];
    uint32_t b = otbn_smoke_dmem[OTBN_SMOKE_SYM_OP_B / 4 + i];
    uint32_t s = a + b + carry;
    carry = (s < a) || (carry && s == a);
    check(OTBN(OTBN_DMEM_REG_OFFSET + OTBN_SMOKE_SYM_SUM + 4 * i) == s, "otbn sum");
  }

  uint32_t rnd_or = 0, urnd_or = 0, same = 1;
  for (uint32_t i = 0; i < 8; i++) {
    uint32_t r = OTBN(OTBN_DMEM_REG_OFFSET + OTBN_SMOKE_SYM_RND + 4 * i);
    uint32_t u = OTBN(OTBN_DMEM_REG_OFFSET + OTBN_SMOKE_SYM_URND + 4 * i);
    rnd_or |= r;
    urnd_or |= u;
    same &= (r == u);
  }
  puts_("rnd[0]=");
  puthex(OTBN(OTBN_DMEM_REG_OFFSET + OTBN_SMOKE_SYM_RND));
  puts_("\r\n");
  check(rnd_or != 0, "rnd nonzero");
  check(urnd_or != 0, "urnd nonzero");
  check(!same, "rnd != urnd");

  // TRNG register port.
  for (uint32_t i = 0; i < 100000 &&
       !(REG32(TOP_TRNG_BASE_ADDR + TRNG_STATUS_REG_OFFSET) & (1u << TRNG_STATUS_DATA_VALID_BIT));
       i++) {
  }
  uint32_t st = REG32(TOP_TRNG_BASE_ADDR + TRNG_STATUS_REG_OFFSET);
  check(st & (1u << TRNG_STATUS_DATA_VALID_BIT), "trng data valid");
  check(!(st & (1u << TRNG_STATUS_HEALTH_FAIL_BIT)), "trng health");
  uint32_t w0 = REG32(TOP_TRNG_BASE_ADDR + TRNG_DATA_REG_OFFSET);
  uint32_t w1 = REG32(TOP_TRNG_BASE_ADDR + TRNG_DATA_REG_OFFSET);
  check(w0 != w1, "trng words differ");
  return 0;
}
