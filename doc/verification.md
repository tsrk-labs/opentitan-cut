# Verification summary

How to run the tests: [`sim/README.md`](../sim/README.md).

## RTL simulation

Verilator and cocotb, with OpenTitan's assertions and TL-UL protocol checkers enabled. Both targets pass; `otbn_smoke` applies only to the SoC with OTBN.

| Test | Covers |
|---|---|
| `hello` | boot from SPI flash, copy to PSRAM, run from PSRAM; SRAM and PSRAM accesses |
| `otbn_smoke` | load and run an OTBN program, 256-bit addition, random numbers from the TRNG |
| `irq` (`irq_no_otbn` without OTBN) | timer and software interrupts, TRNG and OTBN interrupts through the PLIC |
| `cheriot_smoketest`, `cheriot_smoketest_epmp` | switching to CHERIoT mode, and staying in normal mode |
| `cheriot_tags` | capability tags in SRAM and PSRAM, revocation filter |
| `trng_dump` | reading a stream of random words |
| `jtag_debug` | ID code, halt and resume, bus read over JTAG |
| `uart_boot` | corrupted flash image is rejected; a good image is loaded over the UART |
| PSRAM bench (4 tests) | mode registers, words, bytes, 200 random accesses |
| TRNG bench | first random word, health test |

The SoC without OTBN has also run on an FPGA.

## Not verified

- **Gate-level simulation** of the whole SoC or of OTBN. 
- **Timing of the external interfaces**: the values in `constraints/` are placeholders.
- **PSRAM latency on a real device.** The PSRAM model is ours, written from the data sheet.
  Software can change the settings through the flash header.
- **TRNG entropy.** Simulation replaces the ring oscillators with a pseudo-random model, so
  it checks function only. Ring frequencies in silicon are not known.
- **Alert paths**, reset requested by the debugger, the hardware revoker, and a TRNG health
  failure have no test.
- **The memory macros in RTL simulation**: `sim/` uses generic memories, not the ECOS models.
- There is no scan chain or memory BIST in the RTL.
