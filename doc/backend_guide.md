# Backend guide

Scope: synthesis, place and route, pad ring and final GDS of the whole chip.

Verification on our side started without OTBN, as it is more than half of the SoC and can be verified separately. Same can be started here, OTBN can be done as a macros separately. The define `ICS55_NO_OTBN` in the file lists of target 1 removes OTBN and its six SRAMs; top module, pins, constraints and boot ROM stay the same.

## Inputs

| Item | Where |
|---|---|
| RTL, in compile order | `filelists/synth_no_otbn.f` (target 1) or `filelists/synth.f` (target 2); read with `-F`, they set the defines |
| Top module | `top_ics55` (core). The chip top with pads is to be written. |
| Constraints | `constraints/top_ics55.sdc` (draft, core pins) |
| Boot ROM contents | `sw/rom/boot_rom.romcode` |
| OTBN memory placement (target 2) | `floorplan/otbn_sram_placement.txt` |

Use the 9-track cells of PDK v2. The RTL instantiates four of them by name:
`NAND2X1_9TSVT`, `INVX1_9TSVT`, `DEL2X0P5_9TSVT` and `CKGTX1_9TSVT`. Do not define
`ICS55_PDK_V1`, `ICS55_XILINX` or `VERILATOR`. Leave the parameters of `top_ics55` at their
defaults.

## Clock and reset

- One clock, `clk_i`, 50 MHz (20 ns), from a pad. There is no PLL.
- `rst_ni` is active low and asynchronous. `sysctrl` synchronises its release and makes two
  resets: `rst_por_n` (system control, debug) and `rst_sys_n` (everything else, also reset by
  the debugger). Both need buffer trees and recovery/removal checks.
- `clk_i` also makes the SPI and PSRAM clocks through dividers. They only leave the chip; no
  flop inside runs on them.
- PSRAM DQS is sampled by `clk_i` like data. It needs no clock tree.

## Memory macros

| Macro | Target 1 | Target 2 | Use | Size, um |
|---|---|---|---|---|
| `ics55_ecos_sram_8192x32_m16` | 2 | 2 | main SRAM, meta SRAM | 572.215 x 278.555 |
| `ics55_ecos_sram_1024x80_m4_vt2` | - | 4 | OTBN data memory | 370.615 x 155.535 |
| `ics55_ecos_sram_2048x39_m4_ww` | - | 2 | OTBN instruction memory | 198.415 x 285.535 |
| `ics55_ecos_sram_256x64_m4` | 2 | 2 | instruction cache data | 298.830 x 58.535 |
| `ics55_ecos_sram_256x28_m4_ww` | 2 | 2 | instruction cache tags | 147.630 x 58.535 |
| `ics55_ecos_rom_2048x32_m8_b1` | 1 | 1 | boot ROM | 162.680 x 84.265 |

Together 0.39 mm² in target 1 and 0.73 mm² in target 2. They are instantiated in `rtl/prim_ram_1p.sv` and `rtl/prim_rom.sv`.

**ROM contents.** The ROM is programmed in the mask, so the macro must be built with our
`boot_rom.romcode` (2048 lines of 32 binary digits, MSB first). **Its contents are not final.**

## Cells that must not be changed

- **TRNG rings:** `u_trng.u_core.ent_bank.u_ro.g_ring[0..6]`, 45 cells. These are intentional
  combinational loops of 3, 3, 3, 5, 7, 11 and 13 stages. Do not remove, resize, buffer or
  merge them, and place the cells of each ring close together. The constraints cut the loops
  for timing. Equivalence checkers may still
  report them.
- **Synchroniser delay cells:** `DEL2X0P5_9TSVT` in `prim_flop_2sync`. They fix hold between
  the two flops. Keep the two flops of each synchroniser close together.
- **CPU clock gate:** `CKGTX1_9TSVT` in `prim_clock_gating`.

The RTL marks the ring and delay cells with `(* keep *)`; please check that your tools
honour it.

## Timing

- `constraints/top_ics55.sdc` has the clock, the asynchronous inputs and the ring loops.
- **The SPI and PSRAM delays in it are placeholders**, to be replaced once the pads, the
  parts and the board are fixed. Keep the PSRAM outputs (`psram_clk_o`, `psram_dq_*`,
  `psram_dqs_*`) close to each other in delay.
- The boot ROM runs SPI at `clk`/8 (6.25 MHz) and the PSRAM at `clk`/8. Software can raise the
  PSRAM to `clk`/4.
- JTAG is sampled by `clk_i`, so TCK must be at most `clk`/8.

## Pads

Pad library: PDK v2 `IP/IO` (3.3 V IO, 1.2 V core). Cells are 30 x 119.5 um, corners
119.5 x 119.5 um. The pad choice below is a proposal.

| Signal | Pads | Cell | Notes |
|---|---|---|---|
| `clk_i` | 1 | `PDISDU` | 50 MHz external clock |
| `rst_ni` | 1 | `PDISDU` | Schmitt trigger, pull-up |
| `boot_mode_i` | 1 | `PDISDU` | pull-down (default: boot from flash) |
| `uart_rx_i` | 1 | `PDISDU` | pull-up |
| `uart_tx_o` | 1 | `PDBSDU` | always driven |
| `spi_flash_sck_o`, `spi_flash_csb_o` | 2 | `PDBSDU` | always driven |
| `spi_flash_sd_*[3:0]` | 4 | `PDBSDU` | bidirectional, pull-up |
| `psram_clk_o`, `psram_ce_no` | 2 | `PDBSDU` | always driven |
| `psram_dq_*[7:0]`, `psram_dqs_*` | 9 | `PDBSDU` | bidirectional; keep the PSRAM pads together |
| `jtag_tck_i`, `jtag_tms_i`, `jtag_tdi_i` | 3 | `PDISDU` | pull-down on TCK, pull-up on TMS and TDI |
| `jtag_trst_ni` | 1 | `PDISDU` | pull-down (debug port held in reset when open) |
| `jtag_tdo_o` | 1 | `PDBSDU` | tri-state with `jtag_tdo_oe_o` |

27 signal pads. `*_oe_o` = 1 means drive; check it against the polarity of the pad's `OE`.
Power, ground, power-on control and ESD clamp pads come on top: please propose the number and
the order. We have no power figure for the whole chip yet.
