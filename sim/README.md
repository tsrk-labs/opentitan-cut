# Simulation

Needs Verilator 5.054, Python 3 with cocotb 2.0.1, a C++ compiler and make. Run from the
repository root; results go to `build/sim/`. The exit code is 0 only if every test passes.

| Command | Test bench |
|---|---|
| `python3 sim/top/test_top.py` | whole SoC: boot from flash, OTBN, interrupts, CHERIoT, JTAG, UART loader (9 tests) |
| `python3 sim/top/test_top.py --no-otbn` | the same without OTBN, the first tape-out target (8 tests) |
| `python3 sim/top/test_top.py hello` | one test; works with `--no-otbn` too |
| `python3 sim/psram/test_psram.py` | PSRAM controller against a PSRAM model |
| `python3 sim/trng/test_trng.py` | TRNG block with a simulation noise model |

- `filelists/sim.f` replaces 8 files of `rtl/` with those in `sim/rtl_sim/`: generic
  memories and cells instead of the ICS55 ones, and assertions that Verilator supports.
- `sim/images/` holds the prebuilt boot ROM (`rom.vmem`) and flash images. Source code: `sw/`.
- `filelists/synth.f` and `synth_no_otbn.f` are the synthesis lists, with and without OTBN (top
  `top_ics55`; OTBN alone: `otbn_macro`). Read all lists with `-F`: paths are relative to the list.
