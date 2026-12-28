// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// Boot ROM start-up. Ibex resets to boot_addr + 0x80 with mtvec = boot_addr
// (vectored): 32 vector entries, then the reset entry.

  .section .vectors, "ax", @progbits
  .option push
  .option norvc
  .balign 256
  .globl _vectors
_vectors:
  .rept 32
  j _trap_entry
  .endr
  // 0x80: reset
  j _reset
  .option pop

  .section .text.start, "ax", @progbits
  .globl _reset
_reset:
  // Clear the integer registers (simulation X-safety).
  .irp r,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
  li x\r, 0
  .endr
  la sp, _stack_top
  la gp, __global_pointer$
  // .data from ROM to RAM, clear .bss.
  la t0, _data_start
  la t1, _data_end
  la t2, _data_load
1:
  bgeu t0, t1, 2f
  lw t3, 0(t2)
  sw t3, 0(t0)
  addi t0, t0, 4
  addi t2, t2, 4
  j 1b
2:
  la t0, _bss_start
  la t1, _bss_end
3:
  bgeu t0, t1, 4f
  sw zero, 0(t0)
  addi t0, t0, 4
  j 3b
4:
  call rom_main
5:
  wfi
  j 5b

_trap_entry:
  la sp, _stack_top
  call rom_trap
6:
  wfi
  j 6b
