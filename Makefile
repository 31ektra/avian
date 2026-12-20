NASM ?= nasm
AR ?= ar

BUILD := build
INCLUDE := -Iinclude/
NASMFLAGS := -f elf64 -Wall -Werror -Wno-error=reloc-rel-dword $(INCLUDE)

CORE_OBJECTS := \
    $(BUILD)/linux_memory.o \
    $(BUILD)/arena.o \
    $(BUILD)/buffer.o

LEXER_OBJECTS := $(BUILD)/lexer.o
FOUNDATION_OBJECTS := $(CORE_OBJECTS) $(LEXER_OBJECTS)

.PHONY: all clean

all: $(BUILD)/libaven_foundation.a

$(BUILD):
	mkdir -p $(BUILD)

$(BUILD)/linux_memory.o: src/platform/linux/memory.asm include/platform/linux_x86_64.inc Makefile | $(BUILD)
	$(NASM) $(NASMFLAGS) -o $@ $<

$(BUILD)/arena.o: src/core/arena.asm include/core/arena.inc Makefile | $(BUILD)
	$(NASM) $(NASMFLAGS) -o $@ $<

$(BUILD)/buffer.o: src/core/buffer.asm include/core/buffer.inc include/core/arena.inc Makefile | $(BUILD)
	$(NASM) $(NASMFLAGS) -o $@ $<

$(BUILD)/lexer.o: src/frontend/lexer.asm include/lexer.inc Makefile | $(BUILD)
	$(NASM) $(NASMFLAGS) -o $@ $<

$(BUILD)/libaven_foundation.a: $(FOUNDATION_OBJECTS) Makefile
	rm -f $@
	$(AR) rcs $@ $(FOUNDATION_OBJECTS)

clean:
	rm -rf $(BUILD)
