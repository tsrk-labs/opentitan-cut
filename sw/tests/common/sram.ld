/* Copyright ot-ics55 contributors. SPDX-License-Identifier: Apache-2.0 */
/* Bare-metal test image in SRAM: code, data and stack below 0x10007000. */
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { ram (rwx) : ORIGIN = 0x10000000, LENGTH = 0x10007000 - 0x10000000 }
SECTIONS {
  .text : { *(.text.start) *(.text .text.*) } > ram
  .rodata : { *(.rodata .rodata.* .srodata .srodata.*) } > ram
  .data : { __global_pointer$ = . + 0x800; *(.data .data.* .sdata .sdata.*) . = ALIGN(4); } > ram
  .bss (NOLOAD) : { _bss_start = .; *(.bss .bss.* .sbss .sbss.* COMMON) . = ALIGN(4); _bss_end = .; } > ram
  _stack_top = ORIGIN(ram) + LENGTH(ram);
  /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.note*) }
}
