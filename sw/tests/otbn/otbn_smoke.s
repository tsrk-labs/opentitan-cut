/* Copyright ot-ics55 contributors. SPDX-License-Identifier: Apache-2.0 */
/* OTBN smoke program for top_ics55: 256-bit add (checked by Ibex) and RND/URND
 * reads (exercise the TRNG -> EDN path). Result buffers in DMEM. */
.section .text.start
.globl start
start:
  la      x2, op_a
  li      x3, 1
  bn.lid  x3, 0(x2)          /* w1 = op_a */
  la      x2, op_b
  li      x3, 2
  bn.lid  x3, 0(x2)          /* w2 = op_b */
  bn.add  w3, w1, w2         /* w3 = op_a + op_b mod 2^256 */
  la      x2, sum
  li      x3, 3
  bn.sid  x3, 0(x2)
  bn.wsrr w4, RND            /* fresh 256 bits from the TRNG (EDN RND port) */
  la      x2, rnd
  li      x3, 4
  bn.sid  x3, 0(x2)
  bn.wsrr w5, URND           /* URND PRNG, reseeded from the EDN at start */
  la      x2, urnd
  li      x3, 5
  bn.sid  x3, 0(x2)
  ecall

.data
.balign 32
.globl op_a
op_a:
  .word 0xffffffff, 0x00000001, 0x89abcdef, 0x01234567
  .word 0xdeadbeef, 0xcafef00d, 0x55555555, 0x7fffffff
.globl op_b
op_b:
  .word 0x00000001, 0xffffffff, 0x76543210, 0xfedcba98
  .word 0x21524110, 0x35010ff2, 0xaaaaaaaa, 0x00000001
.globl sum
sum:
  .zero 32
.globl rnd
rnd:
  .zero 32
.globl urnd
urnd:
  .zero 32
