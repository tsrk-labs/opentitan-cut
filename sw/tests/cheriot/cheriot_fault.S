// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// CHERIoT fault demo for top_ics55: what the core reports when software
// touches memory its capability does not allow.
//
// Every case runs one access through a capability that forbids it. The access
// does not reach the bus: the core raises a CHERI exception with
//   mcause = 0x1c (28, CHERI fault)
//   mtval  = (capability register number << 5) | cause code
// cause codes (ibex_cheriot_pkg::cheriot_violation_cause, CHERIoT spec 1.0):
//   0x01 bounds   0x02 tag   0x03 seal   0x11 execute   0x12 load
//   0x13 store    0x15 store-capability  0x18 system-register access
// All faulting accesses below go through ca0 (x10), so mtval = 0x140 | cause.
//
// The trap handler records mcause/mtval in gp/tp and resumes at the
// capability in cs1 (set before every case), so the program walks through
// all cases and checks each against the expected mtval. Prints
// "CHERIoT FAULTS PASS!" or "FAIL". Entered in RV32 mode from the ROM; the
// mode switch is the upstream smoketest sequence.
//
// Registers (RV32E: x0..x15): cs0 UART capability, ca4 memory root, ca5 the
// 16-byte test object, cs1 resume point, gp/tp mcause/mtval from the handler,
// a2 expected mtval, sp failure count (no stack is used), t0..t2/ra scratch.

#include "ics55_asm.h"

#define OBJ_ADDR 0x10006000   /* 16-byte "object" in main SRAM */

// ---- printing (UART capability in cs0) ----------------------------------------------
.macro PUTC reg
.Lputc_wait\@:
  clw  t2, UART_STATUS_REG_OFFSET(cs0)
  andi t2, t2, (1 << UART_STATUS_TXFULL_BIT)
  bnez t2, .Lputc_wait\@
  csw  \reg, UART_WDATA_REG_OFFSET(cs0)
.endm

// The string capability is derived from the memory root at the absolute
// address, not with cllc: this toolchain encodes AUIPCC with imm << 12, the
// core (and the CHERIoT spec) use imm << 11, so cllc is only right within
// +-2 KiB (see the "cllc check" line this test prints).
.macro PUTS label
  lui  t0, %hi(\label)
  addi t0, t0, %lo(\label)
  csetaddr ct0, ca4, t0
.Lputs_loop\@:
  clbu t1, 0(ct0)
  beqz t1, .Lputs_done\@
  cincoffsetimm ct0, ct0, 1
  PUTC t1
  j    .Lputs_loop\@
.Lputs_done\@:
.endm

.macro PUTHEX reg
  mv   t0, \reg
  li   t1, 8
.Lhex_loop\@:
  srli ra, t0, 28
  slli t0, t0, 4
  addi ra, ra, '0'
  li   t2, '9' + 1
  blt  ra, t2, .Lhex_digit\@
  addi ra, ra, 'a' - '0' - 10
.Lhex_digit\@:
  PUTC ra
  addi t1, t1, -1
  bnez t1, .Lhex_loop\@
.endm

// Name of the cause code in tp[4:0].
.macro PUTCAUSE
  andi t0, tp, 0x1f
  li   t1, 0x01
  bne  t0, t1, 1f
  PUTS s_c_bounds
  j    9f
1: li   t1, 0x02
  bne  t0, t1, 2f
  PUTS s_c_tag
  j    9f
2: li   t1, 0x03
  bne  t0, t1, 3f
  PUTS s_c_seal
  j    9f
3: li   t1, 0x11
  bne  t0, t1, 4f
  PUTS s_c_ex
  j    9f
4: li   t1, 0x12
  bne  t0, t1, 5f
  PUTS s_c_ld
  j    9f
5: li   t1, 0x13
  bne  t0, t1, 6f
  PUTS s_c_sd
  j    9f
6: li   t1, 0x15
  bne  t0, t1, 7f
  PUTS s_c_sc
  j    9f
7: PUTS s_c_other
9:
.endm

// ---- one case ------------------------------------------------------------------------
// FAULT_CASE label, expected_mtval, setup, access
// setup builds ca0 from the test object; access is the forbidden instruction.
.macro FAULT_CASE label, mtval, setup, access
  PUTS \label
  li   gp, 0
  li   tp, 0
  li   a2, \mtval
  cmove ca0, ca5
  \setup
  cllc cs1, .Lresume\@
  \access
.Lresume\@:
  beqz gp, .Lnotrap\@
  PUTS s_mcause
  PUTHEX gp
  PUTS s_mtval
  PUTHEX tp
  PUTCAUSE
  li   t0, 0x1c
  bne  gp, t0, .Lbad\@
  bne  tp, a2, .Lbad\@
  PUTS s_ok
  j    .Ldone\@
.Lnotrap\@:
  PUTS s_notrap
.Lbad\@:
  addi sp, sp, 1
  PUTS s_bad
  PUTHEX a2
.Ldone\@:
  PUTS s_crlf
.endm

// An access the capability allows: must not trap, and must read the data.
.macro ALLOWED_CASE label, setup, access
  PUTS \label
  li   gp, 0
  cmove ca0, ca5
  \setup
  cllc cs1, .Lresume\@
  \access
.Lresume\@:
  bnez gp, .Lbad\@
  PUTS s_allowed
  j    .Ldone\@
.Lbad\@:
  addi sp, sp, 1
  PUTS s_mcause
  PUTHEX gp
  PUTS s_unexp
.Ldone\@:
  PUTS s_crlf
.endm

// ---- start-up and mode switch --------------------------------------------------------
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

  // CHERIoT mode from here: every load/store needs a capability.
  cspecialr     ca4, mtdc               // memory root (whole address space, RW)
  li            t0, TOP_UART0_BASE_ADDR
  csetaddr      cs0, ca4, t0
  csetboundsimm cs0, cs0, 0x40          // UART0 registers only
  li            t0, OBJ_ADDR
  csetaddr      ca5, ca4, t0
  csetboundsimm ca5, ca5, 16            // the 16-byte object
  li            t0, 0x11223344
  csw           t0, 12(ca5)             // last word of the object
  li            sp, 0

  PUTS s_intro

  // cllc check (informational): where a PCC-relative reference to a symbol
  // far away (> 2 KiB) lands, against its link address.
  PUTS s_cllc
  cllc ca1, s_pass
  cgetaddr a3, ca1
  PUTHEX a3
  PUTS s_cllc_link
  lui  a3, %hi(s_pass)
  addi a3, a3, %lo(s_pass)
  PUTHEX a3
  cgetaddr t0, ca1
  beq  t0, a3, 3f
  PUTS s_cllc_bad
  j    4f
3: PUTS s_cllc_ok
4:


  ALLOWED_CASE s_ok_load, "nop", "clw a1, 12(ca0)"
  ALLOWED_CASE s_ok_uart, "cmove ca0, cs0", "clw a1, 0x14(ca0)"

  FAULT_CASE s_past_end,  0x141, "nop", "clw a1, 16(ca0)"
  FAULT_CASE s_below,     0x141, "nop", "clw a1, -4(ca0)"
  FAULT_CASE s_st_past,   0x141, "nop", "csw a1, 16(ca0)"
  FAULT_CASE s_uart_next, 0x141, "cmove ca0, cs0", "clw a1, 0x40(ca0)"
  FAULT_CASE s_far,       0x142, "li t0, 0x40000000; csetaddr ca0, ca0, t0", "clw a1, 0(ca0)"
  FAULT_CASE s_integer,   0x142, "li a0, 0x10006000", "clw a1, 0(ca0)"
  FAULT_CASE s_cleared,   0x142, "ccleartag ca0, ca0", "clw a1, 0(ca0)"
  FAULT_CASE s_ro_store,  0x153, "li t0, 0x20; candperm ca0, ca0, t0", "csw a1, 0(ca0)"
  FAULT_CASE s_wo_load,   0x152, "li t0, 0x04; candperm ca0, ca0, t0", "clw a1, 0(ca0)"
  FAULT_CASE s_sealed,    0x143, "cspecialr ca1, mscratchc; li t0, 9; csetaddr ca1, ca1, t0; cseal ca0, ca0, ca1", "clw a1, 0(ca0)"
  FAULT_CASE s_exec,      0x151, "nop", "cjalr cra, ca0"
  FAULT_CASE s_store_cap, 0x155, "li t0, 0x24; candperm ca0, ca0, t0", "csc ca5, 0(ca0)"

  // Capability metadata of the test object, for the log.
  PUTS s_meta
  cgetbase t0, ca5
  mv   a3, t0
  PUTHEX a3
  PUTS s_len
  cgetlen t0, ca5
  mv   a3, t0
  PUTHEX a3
  PUTS s_perm
  cgetperm t0, ca5
  mv   a3, t0
  PUTHEX a3
  PUTS s_crlf

  bnez sp, fail
  PUTS s_pass
  j    park
fail:
  PUTS s_fail
park:
  wfi
  j    park

// ---- trap handler: record mcause/mtval, resume at cs1 --------------------------------
  .section .vectors, "ax", @progbits
  .balign 256
trap:
  csrr gp, mcause
  csrr tp, mtval
  cspecialw mepcc, cs1
  mret

// ---- strings -------------------------------------------------------------------------
  .section .rodata, "a", @progbits
s_intro:     .asciz "\r\ncheriot_fault: CHERIoT mode on; object = [0x10006000, +16), UART cap = [0x40000000, +0x40)\r\n"
s_ok_load:   .asciz "load  obj+12 (inside bounds)            "
s_ok_uart:   .asciz "load  UART status via UART cap          "
s_past_end:  .asciz "load  obj+16 (one word past the end)    "
s_below:     .asciz "load  obj-4  (below the base)           "
s_st_past:   .asciz "store obj+16 (past the end)             "
s_uart_next: .asciz "load  0x40000040 via the UART cap       "
s_far:       .asciz "move obj pointer to 0x40000000, load    "
s_integer:   .asciz "load via plain integer 0x10006000       "
s_cleared:   .asciz "load via obj cap with tag cleared       "
s_ro_store:  .asciz "store via read-only obj cap             "
s_wo_load:   .asciz "load  via write-only obj cap            "
s_sealed:    .asciz "load  via sealed obj cap                "
s_exec:      .asciz "jump to obj (data cap, no execute)      "
s_store_cap: .asciz "store a capability via data-only cap    "
s_allowed:   .asciz "allowed, no trap  ok"
s_unexp:     .asciz "  UNEXPECTED TRAP"
s_notrap:    .asciz "no trap  "
s_mcause:    .asciz "mcause="
s_mtval:     .asciz " mtval="
s_ok:        .asciz "  ok"
s_bad:       .asciz "  MISMATCH, expected mtval="
s_crlf:      .asciz "\r\n"
s_c_bounds:  .asciz " (bounds)        "
s_c_tag:     .asciz " (tag)           "
s_c_seal:    .asciz " (seal)          "
s_c_ex:      .asciz " (execute perm)  "
s_c_ld:      .asciz " (load perm)     "
s_c_sd:      .asciz " (store perm)    "
s_c_sc:      .asciz " (store-cap perm)"
s_c_other:   .asciz " (other)         "
s_cllc:      .asciz "cllc check: far symbol via PCC -> "
s_cllc_link: .asciz ", link address "
s_cllc_ok:   .asciz "  same\r\n"
s_cllc_bad:  .asciz "  DIFFERENT (toolchain AUIPCC imm<<12 vs core imm<<11)\r\n"
s_meta:      .asciz "object cap: base="
s_len:       .asciz " length="
s_perm:      .asciz " perms="
s_pass:      .asciz "CHERIoT FAULTS PASS!\r\n"
s_fail:      .asciz "FAIL\r\n"
