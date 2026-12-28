/* Copyright ot-ics55 contributors. SPDX-License-Identifier: Apache-2.0 */
/* Assembly CHERIoT tests in main SRAM (inside the tagged window). Entry =
 * _ottf_start (the name the upstream smoketest uses). */
OUTPUT_ARCH(riscv)
ENTRY(_ottf_start)
MEMORY { ram (rwx) : ORIGIN = 0x10000000, LENGTH = 0x7000 }
SECTIONS {
  .crt : { *(.crt) } > ram
  .vectors : { . = ALIGN(256); *(.vectors) } > ram
  .text : { *(.text .text.*) } > ram
  .rodata : { *(.rodata .rodata.*) } > ram
  /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.note*) }
}
