VBCC ?= /Users/sah/6502/vbcc65816-mac
CC   := $(VBCC)/bin/vbcc65816
AS   := /Users/sah/6502/vasm-2.0f/vasm/vasm6502_oldstyle
LD   := /Users/sah/6502/vlink-src/vlink/vlink

# vbcc65816 V0.2 workarounds -- do not relax while the compiler is unpatched:
#   -O=2  loses register parameters (optimizer without register allocation)
#   -sc   emits jsl calls to functions that end with rts
# So -O* and -sc are stripped even from "make CFLAGS=..."; -O=0 always applies.
override CFLAGS := -iigs -const-in-data -unsigned-char -mask-opt \
                   $(filter-out -O% -sc,$(CFLAGS)) -O=0
AFLAGS  := -816 -Fvobj -vobj3 -quiet -nowarn=62 -opt-branch -ldots

BUILD := build
DIST  := dist
LDFLAGS := -b rawbin -T link.ld -e _start -vicelabels $(BUILD)/kernel.lbl
OBJS  := $(BUILD)/startup.o $(BUILD)/main.o $(BUILD)/console.o $(BUILD)/int.o \
         $(BUILD)/intentry.o $(BUILD)/context.o $(BUILD)/proc.o \
         $(BUILD)/clock.o $(BUILD)/tasks.o $(BUILD)/runtime.o

all: $(BUILD)/minixgs.po

$(BUILD):
	mkdir -p $@

$(OBJS) $(BUILD)/bootblock.bin: | $(BUILD)

$(BUILD)/%.s: kernel/%.c $(wildcard kernel/*.h) Makefile | $(BUILD)
	$(CC) $(CFLAGS) -Ikernel $< -o=$@

$(BUILD)/%.o: kernel/%.s
	$(AS) $(AFLAGS) $< -o $@

$(BUILD)/%.o: $(BUILD)/%.s
	$(AS) $(AFLAGS) $< -o $@

$(BUILD)/bootblock.bin: boot/bootblock.s
	$(AS) -816 -quiet -nowarn=62 -Fbin boot/bootblock.s -o $@

$(BUILD)/kernel.raw: $(OBJS)
	$(LD) $(LDFLAGS) $(OBJS) -o $@

$(BUILD)/minixgs.po: $(BUILD)/bootblock.bin $(BUILD)/kernel.raw
	python3 tools/mkdisk.py $^ $@

check: $(BUILD)/minixgs.po
	python3 tools/gs2regs.py $(BUILD)/minixgs.po

dist: $(BUILD)/minixgs.po
	@mkdir -p $(DIST)
	cp $(BUILD)/minixgs.po $(DIST)/minixgs.po
	@echo "dist: $(DIST)/minixgs.po"

clean:
	rm -rf $(BUILD)/*.s $(BUILD)/*.o $(BUILD)/*.bin $(BUILD)/*.raw $(BUILD)/*.po

distclean: clean
	rm -rf $(DIST)

.PHONY: all check clean dist distclean
