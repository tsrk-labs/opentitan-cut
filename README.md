# opentitan-cut

## It is not the final version, changes are expected

A reduced version of OpenTitan for tape-out on ICsprout 55 nm. It contains a CHERIoT Ibex
core, the OTBN accelerator (second target only) and basic peripherals from both ECOS and OpenTitan, all
interconnected by TL-UL. Top module: `top_ics55`.

## Targets

This repo contains 2 targets: without OTBN (smaller one) and with OTBN. Firstly tests are made without OTBN for sake of verification of SoC in general and then with OTBN for full chip. Both use the same RTL and the same top module. The define `ICS55_NO_OTBN`, set in the file lists of target 1, leaves OTBN out.

## Contents

| Folder | What is in it |
|---|---|
| `rtl/` | all RTL and headers, in one flat folder |
| `filelists/` | for synthesis and simulation, two for each target |
| `constraints/` | timing constraints (SDC, draft) |
| `floorplan/` | SRAM placement that worked for OTBN |
| `sim/` | test benches, flash and PSRAM models, prebuilt program images |
| `sw/` | source code of the boot ROM and the test programs, and the ROM contents for the ROM macro |
| `doc/` | documentation, see below |

## Documentation

- [Chip overview](doc/chip_overview.md): blocks, memory map, boot, signals
- [Backend guide](doc/backend_guide.md): clock, memories, cells to keep, pads
- [Verification summary](doc/verification.md): what is tested and what is not
- [Running the simulations](sim/README.md)

## Reading the RTL

Packages have to be compiled first and `SYNTHESIS` has to be defined. The file lists do
both. Their paths are relative to the file, so read them with `-F`:

    <tool> -F filelists/synth_no_otbn.f      # target 1, without OTBN
    <tool> -F filelists/synth.f              # target 2, with OTBN

The ECOS SRAM and ROM macros and the ICsprout standard cells are not included. They are listed
in the backend guide.

## Quick test

    python3 sim/top/test_top.py --no-otbn hello

This boots the SoC from the flash model and runs a small program from PSRAM. It needs
Verilator and cocotb, see [sim/README.md](sim/README.md).

## Building the software

    make -C sw          # results in build/sw/
    make -C sw images   # also updates sim/images/ and sw/rom/boot_rom.romcode

The tools it needs are listed at the top of `sw/Makefile`. The prebuilt images in
`sim/images/` are enough for the simulations.

