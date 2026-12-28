# Chip overview

A small RISC-V system on chip derived from OpenTitan: a CHERIoT-capable Ibex CPU, the OTBN
big-number accelerator, a true random number generator, on-chip SRAM, external PSRAM and SPI
flash. RTL top: `top_ics55` (core only; the pad ring is not in the RTL). Target: ICsprout
55 nm, 9-track cells (PDK v2), 50 MHz, one clock domain.

**There are two targets.** The first target is the SoC **without OTBN**. OTBN is
included in target 2. Everything else is the same in both: pins, memory map,
boot ROM and software.

## Blocks

| Block | RTL | Function |
|---|---|---|
| CPU | `rv_core_ibex` | Ibex RV32IMC with CHERIoT, 4 KiB 2-way instruction cache, hardware debug |
| CHERIoT memory system | `cheriot_mem_sys` | capability tags, revocation bitmap and revoker |
| OTBN (target 2 only) | `otbn_macro` | 256-bit big-number accelerator, 16 KiB instruction and 32 KiB data memory (plus integrity bits) |
| Main SRAM | `ram_tlul` | 32 KiB |
| Meta SRAM | `ram_tlul` | 32 KiB for tags and the revocation bitmap; cleared by hardware after reset |
| Boot ROM | `rom_tlul` | 8 KiB mask ROM |
| PSRAM controller | `psram_tlul` | octal DDR PSRAM (APS6408L class, 8 MiB), memory-mapped; ECOS `axi4_psram` inside |
| SPI host | `spi_host` | boot flash |
| UART | `uart` | console and fallback loader, 115200 baud |
| TRNG | `trng_edn` | 7 ring oscillators, health test; feeds the CPU and OTBN |
| Debug | `rv_dm`, `jtag_dtm_sync` | RISC-V debug over JTAG |
| Interrupts, timer | `rv_plic`, `clint_tlul` | |
| System control | `sysctrl` | resets, chip ID, alert status, boot-mode pin |
| Interconnect | `xbar_main` | TL-UL crossbar, 4 hosts and 16 devices |

## Memory map

| Base | Size | Device |
|---|---|---|
| `0x0001_0000` | 4 KiB | debug memory |
| `0x0004_0000` | 8 KiB | boot ROM (reset vector `0x0004_0080`) |
| `0x1000_0000` | 32 KiB | main SRAM |
| `0x1000_8000` | up to `0x1080_0000` | PSRAM |
| `0x1100_0000` | 16 320 B | revocation bitmap |
| `0x4000_0000` | 4 KiB | UART |
| `0x4030_0000` | 4 KiB | SPI host |
| `0x4046_0000` | 4 KiB | system control |
| `0x4047_0000` | 4 KiB | PSRAM controller registers |
| `0x4048_0000` | 4 KiB | TRNG |
| `0x4113_0000` | 64 KiB | OTBN; without it, accesses return a bus error |
| `0x411B_0000` | 4 KiB | CHERIoT memory system registers |
| `0x411F_0000` | 4 KiB | CPU configuration (CHERIoT mode switch) |
| `0x4120_0000` | 16 B | debug module registers |
| `0x4200_0000` | 64 KiB | timer (CLINT) |
| `0x4800_0000` | 128 MiB | interrupt controller (PLIC) |

Capability tags are kept for `0x1000_0000` to `0x100F_F000`. Register definitions are in
`sw/include/`.

## Boot

1. The CPU starts in the boot ROM and prints a banner on the UART.
2. `boot_mode_i` = 0: the ROM reads an image header from SPI flash offset 0, checks it,
   initialises the PSRAM, copies the image, checks its CRC-32 and jumps to it.
3. `boot_mode_i` = 1, or any failure in step 2: the ROM waits for an image on the UART.
4. The image switches the CPU to CHERIoT mode if it needs it.

ROM source: `sw/rom/`. Image format: `sw/include/boot_image.h`.

## Signals

27 signal pads. In the RTL, a bidirectional signal is three core pins: `*_o`, `*_oe_o`
(1 = drive) and `*_i`.

| Pads | Core pins | Direction |
|---|---|---|
| clock, reset (active low) | `clk_i`, `rst_ni` | in |
| boot mode | `boot_mode_i` | in |
| UART (2) | `uart_rx_i`, `uart_tx_o` | in, out |
| SPI flash (6) | `spi_flash_sck_o`, `spi_flash_csb_o`, `spi_flash_sd_*[3:0]` | out, out, bidirectional |
| PSRAM (11) | `psram_clk_o`, `psram_ce_no`, `psram_dq_*[7:0]`, `psram_dqs_*` | out, out, bidirectional |
| JTAG (5) | `jtag_tck_i`, `jtag_tms_i`, `jtag_tdi_i`, `jtag_trst_ni`, `jtag_tdo_o` + `jtag_tdo_oe_o` | in; TDO out, tri-state |
