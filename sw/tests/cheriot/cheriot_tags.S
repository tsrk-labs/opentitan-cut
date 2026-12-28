// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// CHERIoT memory test for top_ics55 (cheriot_mem_sys + meta SRAM + TRVK):
//   A  capability stored to main SRAM is loaded back tagged
//   B  a plain (non-capability) store over it clears the tag
//   C  capability in PSRAM inside the tagged window keeps its tag
//   D  capability in PSRAM outside the tagged window loads untagged
//   E  revocation bit set for the capability's base: the load filter clears the tag
//   F  revocation bit cleared again: the same location loads tagged again
// Prints "TAGS PASS!" or "FAIL <letter>" (letter in a3: a0 is ca0, a capability). Needs the PSRAM initialised
// (mkimage --psram-init). Entered in RV32 mode; the mode switch is the
// upstream smoketest's sequence (encoding-compatible instructions only).

#include "ics55_asm.h"

#define SRAM_OBJ    0x10006000   /* the "object" the test capability points to */
#define SRAM_SLOT   0x10006100   /* where capabilities are stored              */
#define SRAM_SLOT2  0x10006200
#define PSRAM_TAGGED   0x10080000
#define PSRAM_UNTAGGED 0x10200000
#define REVBM_BASE  0x11000000
// Revocation bit for SRAM_OBJ: granule (SRAM_OBJ - 0x10000000) / 8 = 0xC00
// -> word 0xC00 / 32 = 0x60 (byte offset 0x180), bit 0.
#define REVBM_WORD  (REVBM_BASE + 0x180)

  .section .crt, "ax", @progbits
  .balign 4
  .globl _ottf_start
_ottf_start:
  .option push
  .option norvc
  .option norelax
  lui  t0, %hi(trap)
  addi t0, t0, %lo(trap)
  csrw mtvec, t0
  li   s1, TOP_RV_CORE_IBEX_CFG_BASE_ADDR
  addi t0, x0, MULTIBIT_ASM_BOOL4_TRUE
  csw  t0, RV_CORE_IBEX_CHERIOT_ENA_REG_OFFSET(s1)
  csw  t0, RV_CORE_IBEX_CHERIOT_LOCK_REG_OFFSET(s1)
  fence.i
  .option pop

  // CHERIoT mode from here. ca4 = memory root (mtdc).
  cspecialr     ca4, mtdc
  li            t2, TOP_UART0_BASE_ADDR
  csetaddr      cs0, ca4, t2
  csetboundsimm cs0, cs0, 0x40

  // Test capability: 64-byte object at SRAM_OBJ.
  li            t2, SRAM_OBJ
  csetaddr      ca5, ca4, t2
  csetboundsimm ca5, ca5, 64

  // A: store to SRAM, load back tagged.
  li            t2, SRAM_SLOT
  csetaddr      ca0, ca4, t2
  csc           ca5, 0(ca0)
  clc           ca1, 0(ca0)
  cgettag       t0, ca1
  li            a3, 'A'
  beqz          t0, fail

  // B: plain store to the upper word clears the tag.
  csw           zero, 4(ca0)
  clc           ca1, 0(ca0)
  cgettag       t0, ca1
  li            a3, 'B'
  bnez          t0, fail

  // C: PSRAM inside the tagged window.
  li            t2, PSRAM_TAGGED
  csetaddr      ca0, ca4, t2
  csc           ca5, 0(ca0)
  clc           ca1, 0(ca0)
  cgettag       t0, ca1
  li            a3, 'C'
  beqz          t0, fail

  // D: PSRAM outside the tagged window: no tag storage, loads untagged.
  li            t2, PSRAM_UNTAGGED
  csetaddr      ca0, ca4, t2
  csc           ca5, 0(ca0)
  clc           ca1, 0(ca0)
  cgettag       t0, ca1
  li            a3, 'D'
  bnez          t0, fail

  // E: revoke the object (revocation bit for SRAM_OBJ), load is untagged.
  li            t2, SRAM_SLOT2
  csetaddr      ca0, ca4, t2
  csc           ca5, 0(ca0)
  li            t2, REVBM_WORD
  csetaddr      ca2, ca4, t2
  csetboundsimm ca2, ca2, 4
  li            t1, 1
  csw           t1, 0(ca2)
  clw           t1, 0(ca2)
  li            a3, 'R'          // revocation bitmap word did not read back
  li            t2, 1
  bne           t1, t2, fail
  clc           ca1, 0(ca0)
  cgettag       t0, ca1
  li            a3, 'E'
  bnez          t0, fail

  // F: un-revoke: the stored capability still has its memory tag.
  csw           zero, 0(ca2)
  clc           ca1, 0(ca0)
  cgettag       t0, ca1
  li            a3, 'F'
  beqz          t0, fail

  cllc          ca2, pass_msg
1:
  clbu          a4, 0(ca2)
  beqz          a4, park
  cincoffsetimm ca2, ca2, 1
2:
  clw           a5, UART_STATUS_REG_OFFSET(cs0)
  andi          a5, a5, (1 << UART_STATUS_TXFULL_BIT)
  bnez          a5, 2b
  csw           a4, UART_WDATA_REG_OFFSET(cs0)
  j             1b

fail:
  li            t2, 'F'
  csw           t2, UART_WDATA_REG_OFFSET(cs0)
  li            t2, 'A'
  csw           t2, UART_WDATA_REG_OFFSET(cs0)
  li            t2, 'I'
  csw           t2, UART_WDATA_REG_OFFSET(cs0)
  li            t2, 'L'
  csw           t2, UART_WDATA_REG_OFFSET(cs0)
  li            t2, ' '
  csw           t2, UART_WDATA_REG_OFFSET(cs0)
  csw           a3, UART_WDATA_REG_OFFSET(cs0)
  li            t2, '\r'
  csw           t2, UART_WDATA_REG_OFFSET(cs0)
  li            t2, '\n'
  csw           t2, UART_WDATA_REG_OFFSET(cs0)
park:
  wfi
  j             park

  // Trap handler (CHERIoT mode): "CTRAP <mcause low byte>" then park.
  .section .vectors, "ax", @progbits
  .balign 256
trap:
  cspecialr     ct1, mtdc
  li            t2, TOP_UART0_BASE_ADDR
  csetaddr      ct1, ct1, t2
  csetboundsimm ct1, ct1, 0x40
  li            t2, 'C'
  csw           t2, UART_WDATA_REG_OFFSET(ct1)
  li            t2, 'T'
  csw           t2, UART_WDATA_REG_OFFSET(ct1)
  li            t2, 'R'
  csw           t2, UART_WDATA_REG_OFFSET(ct1)
  li            t2, 'A'
  csw           t2, UART_WDATA_REG_OFFSET(ct1)
  li            t2, 'P'
  csw           t2, UART_WDATA_REG_OFFSET(ct1)
  li            t2, ' '
  csw           t2, UART_WDATA_REG_OFFSET(ct1)
  // mcause, mtval, mepc as 8 hex digits each
  csrr          a0, mcause
  cjal          puthex
  csrr          a0, mtval
  cjal          puthex
  cspecialr     ca0, mepcc        // mepc is not accessible in CHERIoT mode
  cgetaddr      a0, ca0
  cjal          puthex
  li            t2, '\n'
  csw           t2, UART_WDATA_REG_OFFSET(ct1)
3:
  wfi
  j             3b
// a0 = value, ct1 = UART capability; clobbers a1, a2, t2
puthex:
  li            a2, 8
4:
  srli          a1, a0, 28
  slli          a0, a0, 4
  li            t2, 10
  blt           a1, t2, 5f
  addi          a1, a1, ('a' - 10 - '0')
5:
  addi          a1, a1, '0'
7:
  clw           t2, UART_STATUS_REG_OFFSET(ct1)
  andi          t2, t2, (1 << UART_STATUS_TXFULL_BIT)
  bnez          t2, 7b
  csw           a1, UART_WDATA_REG_OFFSET(ct1)
  addi          a2, a2, -1
  bnez          a2, 4b
  li            t2, ' '
  csw           t2, UART_WDATA_REG_OFFSET(ct1)
  cret
6:

  .section .rodata, "a", @progbits
pass_msg:
  .asciz "TAGS PASS!\r\n"
