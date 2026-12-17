CROSS ?= riscv64-unknown-elf-
CC := $(CROSS)gcc
NM := $(CROSS)nm
OBJCOPY := $(CROSS)objcopy
OBJDUMP := $(CROSS)objdump
SIZE := $(CROSS)size
QEMU ?= qemu-system-riscv64

BUILD_DIR := build
ELF := $(BUILD_DIR)/hello-bvs1.elf
MAP := $(BUILD_DIR)/hello-bvs1.map
TAPE := $(BUILD_DIR)/tape.img

# Checkpoint 3: your OS with a shell. Everything in C is yours: the CP2
# OS (kernel.c, scheduler.c, process.h), extended by the system calls
# write, getc, spawn and wait, the loader (loader.c) and the shell
# (shell.c, from Exercise 09). No library is linked.
#
#   TAPE_PROGRAMS=... the programs on the tape, from programs/NAME.c
#   PROGRAM=name      for make program-disasm
TAPE_PROGRAMS ?= hello count greet fault
PROGRAM ?= hello

# Reproducible timer interrupts (Lecture 6). Run without: make run ICOUNT=
ICOUNT ?= -icount shift=4,sleep=off

# zifencei: the loader executes fence.i after copying a program.
ARCH_FLAGS := -march=rv64imac_zicsr_zifencei -mabi=lp64 -mcmodel=medany

C_SOURCES := $(sort $(wildcard *.c))
ASM_SOURCES := start.S trap.S
HEADERS := $(sort $(wildcard *.h))
SOURCES := $(ASM_SOURCES) $(C_SOURCES)

COMMON_CFLAGS := \
	$(ARCH_FLAGS) \
	-msmall-data-limit=0 \
	-ffreestanding \
	-fno-builtin \
	-fno-stack-protector \
	-fno-pie \
	-fno-asynchronous-unwind-tables \
	-Wall \
	-Wextra \
	-Werror \
	-O2

CFLAGS := $(COMMON_CFLAGS)

LDFLAGS := \
	-nostdlib \
	-nostartfiles \
	-no-pie \
	-T linker.ld \
	-Wl,--build-id=none \
	-Wl,--no-warn-rwx-segments \
	-Wl,-Map,$(MAP)

# Tape programs: linked alone, for the load region (programs/program.ld).
PROGRAM_DIR := programs
PROGRAM_BUILD := $(BUILD_DIR)/programs
PROGRAM_CFLAGS := $(COMMON_CFLAGS) -I$(PROGRAM_DIR)
PROGRAM_LDFLAGS := \
	-nostdlib \
	-nostartfiles \
	-no-pie \
	-static \
	-T $(PROGRAM_DIR)/program.ld \
	-Wl,--build-id=none \
	-Wl,--no-warn-rwx-segments

QEMU_FLAGS = -machine virt -m 128M -smp 1 -nographic -bios none $(ICOUNT) \
	-device loader,file=$(TAPE),addr=0x84000000,force-raw=on

.PHONY: all check run tape hexdump program-disasm inspect clean FORCE
.SECONDARY:

all: check $(ELF) $(TAPE)
	@$(SIZE) $(ELF)

check:
	@echo "Checking BVS1 environment..."
	@for tool in $(CC) $(NM) $(OBJCOPY) $(OBJDUMP) $(SIZE) $(QEMU); do \
		command -v $$tool >/dev/null 2>&1 || { echo "Missing tool: $$tool"; exit 1; }; \
	done
	@$(QEMU) --machine help | grep -q "virt" || { echo "QEMU does not provide the RISC-V virt machine."; exit 1; }
	@echo "Environment OK."

$(BUILD_DIR) $(PROGRAM_BUILD):
	mkdir -p $@

$(ELF): $(SOURCES) $(HEADERS) linker.ld | $(BUILD_DIR)
	$(CC) $(CFLAGS) $(LDFLAGS) $(SOURCES) -o $@

# ------------------------------------------------------------------
# Tape builder: program -> ELF -> .bin + header -> tape entry -> tape
# ------------------------------------------------------------------

$(PROGRAM_BUILD)/%.elf: $(PROGRAM_DIR)/crt0.S $(PROGRAM_DIR)/%.c $(PROGRAM_DIR)/bvs1.h $(PROGRAM_DIR)/program.ld | $(PROGRAM_BUILD)
	$(CC) $(PROGRAM_CFLAGS) $(PROGRAM_LDFLAGS) $(PROGRAM_DIR)/crt0.S $(PROGRAM_DIR)/$*.c -o $@

# Only the bytes that must be in memory at the start (.text, .rodata,
# .data). The .bss is not in the file.
$(PROGRAM_BUILD)/%.bin: $(PROGRAM_BUILD)/%.elf
	$(OBJCOPY) -O binary $< $@

# Header values from the ELF symbols and the size of the .bin file.
$(PROGRAM_BUILD)/%.entry: $(PROGRAM_BUILD)/%.elf $(PROGRAM_BUILD)/%.bin $(PROGRAM_DIR)/header.S
	@set -e; \
	sym() { $(NM) $< | awk -v s="$$1" '$$3 == s { print "0x" $$1 }'; }; \
	load=$$(sym __load_start); start=$$(sym _start); end=$$(sym __load_end); \
	size=$$(wc -c < $(PROGRAM_BUILD)/$*.bin | tr -d ' '); \
	echo "tape builder: $* load $$load entry +$$(( start - load )) file $$size bss $$(( end - load - size ))"; \
	$(CC) $(ARCH_FLAGS) -c -DNAME='"$*"' -DLOAD_ADDR=$$load \
		-DENTRY_OFFSET="($$start-$$load)" -DFILE_SIZE=$$size \
		-DBSS_SIZE="($$end-$$load-$$size)" $(PROGRAM_DIR)/header.S -o $@.o; \
	$(OBJCOPY) -O binary -j .data $@.o $@.hdr; \
	cat $@.hdr $(PROGRAM_BUILD)/$*.bin > $@; \
	rm -f $@.o $@.hdr

# Rebuild the tape when TAPE_PROGRAMS changes.
$(BUILD_DIR)/tape-programs: FORCE | $(BUILD_DIR)
	@echo "$(TAPE_PROGRAMS)" | cmp -s - $@ || echo "$(TAPE_PROGRAMS)" > $@

# The entries in order, then a header of 56 zero bytes as the end mark.
$(TAPE): $(foreach p,$(TAPE_PROGRAMS),$(PROGRAM_BUILD)/$(p).entry) $(BUILD_DIR)/tape-programs
	cat $(foreach p,$(TAPE_PROGRAMS),$(PROGRAM_BUILD)/$(p).entry) > $@
	head -c 56 /dev/zero >> $@
	@size=$$(wc -c < $@ | tr -d ' '); if [ "$$size" -gt 1048576 ]; then \
		rm -f $@; echo "tape builder: the tape has $$size bytes; the tape driver reads at most 1 MiB (TAPE_SIZE in tape.h)"; exit 1; fi

tape: $(TAPE)

hexdump: $(TAPE)
	@command -v xxd >/dev/null 2>&1 || { echo "Missing tool: xxd (sudo apt install xxd)"; exit 1; }
	xxd $(TAPE)

# Disassembly of one tape program: make program-disasm PROGRAM=count
program-disasm: $(PROGRAM_BUILD)/$(PROGRAM).elf
	$(OBJDUMP) -d $<

run: all
	@echo "Starting bare RV64 machine: tape: $(TAPE_PROGRAMS). Exit QEMU with Ctrl-a, then x."
	$(QEMU) $(QEMU_FLAGS) -kernel $(ELF)

inspect: all
	@echo "ELF:"
	@file $(ELF)
	@echo
	@echo "Sections:"
	@$(OBJDUMP) -h $(ELF)

clean:
	rm -rf $(BUILD_DIR)
