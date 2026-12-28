# top_ics55 software: boot ROM and bare-metal tests.
#   make            ROM + all tests -> ../build/sw/
#   make images     the same, then update ../sim/images/ and rom/boot_rom.romcode
# Needs: riscv32 GCC (CROSS), lowRISC CHERIoT LLVM (CHERIOT_BIN), an OpenTitan
# checkout for the OTBN assembler (OPENTITAN), Python 3 with pyelftools.
CROSS   ?= riscv32-none-elf-
CC      := $(CROSS)gcc
OBJCOPY := $(CROSS)objcopy
OBJDUMP := $(CROSS)objdump
ARCH    := -march=rv32imc_zicsr_zifencei -mabi=ilp32
CFLAGS  := $(ARCH) -Os -g -ffreestanding -fno-builtin -nostdlib -nostartfiles \
           -Wall -Wextra -Werror -ffunction-sections -fdata-sections -Iinclude
LDFLAGS := -Wl,--gc-sections -Wl,--no-warn-rwx-segments

TESTS := hello otbn_smoke irq mini trng_dump stress
HOSTCC ?= cc

OUT     := ../build/sw
CHERIOT_TESTS := cheriot_smoketest cheriot_smoketest_epmp cheriot_tags cheriot_fault

# CHERIoT LLVM toolchain (lowRISC), flags as OpenTitan's
# //toolchain:cheriot_toolchain (no bitmanip: Ibex is built with RV32B=None).
CHERIOT_BIN ?= ../build/cheriot-toolchain/bin
CHERIOT_CC := $(CHERIOT_BIN)/clang
CHERIOT_FLAGS := --target=riscv32-unknown-unknown -march=rv32emc_zcb_xcheriot \
                 -mabi=cheriot-baremetal -mcmodel=medany -nostdlib -fuse-ld=lld \
                 -Wl,--no-relax -Itests/cheriot

.PHONY: all rom tests images clean
.SECONDARY:
all: rom tests

rom: $(OUT)/rom/rom.vmem
$(OUT)/rom/rom.elf: rom/crt0.S rom/rom.c rom/rom.ld include/*.h
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) $(LDFLAGS) -T rom/rom.ld -o $@ rom/crt0.S rom/rom.c
	$(OBJDUMP) -d -S $@ > $(OUT)/rom/rom.dis
	@$(CROSS)size $@
$(OUT)/rom/rom.vmem: $(OUT)/rom/rom.elf
	$(OBJCOPY) -O binary $< $(OUT)/rom/rom.bin
	python3 tools/bin2vmem.py $(OUT)/rom/rom.bin $@ 2048

tests: $(foreach t,$(TESTS) irq_no_otbn $(CHERIOT_TESTS),$(OUT)/tests/$(t).bin)

$(OUT)/tests/cheriot_smoketest.elf: tests/cheriot/cheriot_smoketest.S tests/cheriot/*.h tests/cheriot/cheriot.ld
	@mkdir -p $(dir $@)
	$(CHERIOT_CC) $(CHERIOT_FLAGS) -DCHERIOT_MODE=1 -T tests/cheriot/cheriot.ld -o $@ $<
	$(CHERIOT_BIN)/llvm-objdump -d $@ > $(@:.elf=.dis)
$(OUT)/tests/cheriot_smoketest_epmp.elf: tests/cheriot/cheriot_smoketest.S tests/cheriot/*.h tests/cheriot/cheriot.ld
	@mkdir -p $(dir $@)
	$(CHERIOT_CC) $(CHERIOT_FLAGS) -DCHERIOT_MODE=0 -T tests/cheriot/cheriot.ld -o $@ $<
	$(CHERIOT_BIN)/llvm-objdump -d $@ > $(@:.elf=.dis)
$(OUT)/tests/cheriot_tags.elf: tests/cheriot/cheriot_tags.S tests/cheriot/*.h tests/cheriot/cheriot.ld
	@mkdir -p $(dir $@)
	$(CHERIOT_CC) $(CHERIOT_FLAGS) -T tests/cheriot/cheriot.ld -o $@ $<
	$(CHERIOT_BIN)/llvm-objdump -d $@ > $(@:.elf=.dis)
$(OUT)/tests/cheriot_fault.elf: tests/cheriot/cheriot_fault.S tests/cheriot/*.h tests/cheriot/cheriot.ld
	@mkdir -p $(dir $@)
	$(CHERIOT_CC) $(CHERIOT_FLAGS) -T tests/cheriot/cheriot.ld -o $@ $<
	$(CHERIOT_BIN)/llvm-objdump -d $@ > $(@:.elf=.dis)
# Images that need the PSRAM although they load into SRAM.
$(OUT)/tests/cheriot_tags.bin: MKIMAGE_FLAGS := --psram-init
$(OUT)/tests/%.elf: tests/%.c tests/common/*.S tests/common/*.c tests/common/*.h tests/common/*.ld include/*.h
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -Itests/common $(LDFLAGS) -T tests/common/$(if $(findstring _sram,$*),sram,psram).ld \
	  -o $@ tests/common/crt0.S tests/common/testlib.c $< $(EXTRA_SRCS)
	$(OBJDUMP) -d -S $@ > $(@:.elf=.dis)
# stress: kernels shared with a host build that generates the golden results.
STRESS_SRC := tests/stress/kernels.c tests/stress/kernels.h tests/stress/gen_expected.c
$(OUT)/gen/stress_expected.h: $(STRESS_SRC)
	@mkdir -p $(dir $@)
	$(HOSTCC) -O2 -fno-strict-aliasing -Wall -Wextra -Werror -Itests/stress -o $(OUT)/gen/stress_gen \
	  tests/stress/gen_expected.c tests/stress/kernels.c
	$(OUT)/gen/stress_gen > $@
$(OUT)/tests/stress.elf: $(OUT)/gen/stress_expected.h $(STRESS_SRC)
$(OUT)/tests/stress.elf: EXTRA_SRCS := tests/stress/kernels.c
$(OUT)/tests/stress.elf: CFLAGS += -O2 -fno-strict-aliasing -Itests/stress -I$(OUT)/gen
# irq for the SoC without OTBN (the others do not use it, except otbn_smoke).
$(OUT)/tests/irq_no_otbn.elf: tests/irq.c tests/common/*.S tests/common/*.c tests/common/*.h tests/common/*.ld include/*.h
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -DICS55_NO_OTBN -Itests/common $(LDFLAGS) -T tests/common/psram.ld -o $@ \
	  tests/common/crt0.S tests/common/testlib.c $<
	$(OBJDUMP) -d -S $@ > $(@:.elf=.dis)
$(OUT)/tests/%.bin: $(OUT)/tests/%.elf
	python3 tools/mkimage.py $< -o $@ --hex $(@:.bin=.hex) $(MKIMAGE_FLAGS)

# OTBN programs: tests/otbn/<name>.s -> $(OUT)/otbn/<name>.h (embedded IMEM/DMEM).
OPENTITAN ?= $(HOME)/opentitan
OTBN_UTIL ?= $(OPENTITAN)/hw/ip/otbn/util
OTBN_ENV  := RV32_TOOL_AS=$$(command -v $(CROSS)as) RV32_TOOL_LD=$$(command -v $(CROSS)ld) \
             RV32_TOOL_OBJCOPY=$$(command -v $(CROSS)objcopy)
$(OUT)/otbn/%.h: tests/otbn/%.s tools/otbn_embed.py
	@mkdir -p $(dir $@)
	$(OTBN_ENV) python3 $(OTBN_UTIL)/otbn_as.py -o $(@:.h=.o) $<
	$(OTBN_ENV) python3 $(OTBN_UTIL)/otbn_ld.py -o $(@:.h=.elf) $(@:.h=.o)
	python3 tools/otbn_embed.py $(@:.h=.elf) $@ $*
$(OUT)/tests/otbn_smoke.elf: $(OUT)/otbn/otbn_smoke.h
$(OUT)/tests/otbn_smoke.elf: CFLAGS += -I$(OUT)/otbn

# Images used by the test benches, and the ROM contents for the ROM macro.
IMAGES := hello otbn_smoke irq irq_no_otbn cheriot_tags cheriot_smoketest cheriot_smoketest_epmp trng_dump mini
images: all
	cp $(OUT)/rom/rom.vmem $(foreach t,$(IMAGES),$(OUT)/tests/$(t).hex) $(OUT)/tests/mini.bin ../sim/images/
	python3 tools/corrupt_image.py ../sim/images/mini.hex ../sim/images/mini_corrupt.hex
	python3 tools/vmem2romcode.py $(OUT)/rom/rom.vmem rom/boot_rom.romcode

clean:
	rm -rf $(OUT)
