/* Copyright ot-ics55 contributors. SPDX-License-Identifier: Apache-2.0 */
/* top_ics55 boot ROM: code in the 8 KiB ROM, data/stack in the last 2 KiB of
 * the main SRAM (images may use the rest of SRAM and all of PSRAM). */
OUTPUT_ARCH(riscv)
ENTRY(_reset)

MEMORY {
  rom (rx)  : ORIGIN = 0x00040000, LENGTH = 8K
  ram (rwx) : ORIGIN = 0x10007800, LENGTH = 2K
}

SECTIONS {
  .vectors : { KEEP(*(.vectors)) } > rom
  .text : {
    *(.text.start)
    *(.text .text.*)
    *(.rodata .rodata.* .srodata .srodata.*)
    . = ALIGN(4);
  } > rom
  .data : {
    _data_start = .;
    __global_pointer$ = . + 0x800;
    *(.data .data.* .sdata .sdata.*)
    . = ALIGN(4);
    _data_end = .;
  } > ram AT > rom
  _data_load = LOADADDR(.data);
  .bss (NOLOAD) : {
    _bss_start = .;
    *(.bss .bss.* .sbss .sbss.* COMMON)
    . = ALIGN(4);
    _bss_end = .;
  } > ram
  _stack_top = ORIGIN(ram) + LENGTH(ram);
  /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.note*) }
}
