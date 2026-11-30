XLEN ?= 64
CROSSCOMPILE ?= riscv-none-elf-

ifeq ($(BOARD), nexys_video)
DRAM_SIZE_64 ?= 0x20000000 #512MB
DRAM_SIZE_64_UP ?= 0x0
DRAM_SIZE_32 ?= 0x08000000 #128MB
CLOCK_FREQUENCY ?= 25000000 #25MHz
HALF_CLOCK_FREQUENCY ?= 12500000 #12.5MHz
UART_BITRATE ?= 57600
HAS_ETHERNET ?= 0
else ifeq ($(PLATFORM), PLAT_AGILEX)
DRAM_SIZE_64 ?= 0x40000000 #1GB
DRAM_SIZE_64_UP ?= 0x0
DRAM_SIZE_32 ?= 0x08000000 #128MB
CLOCK_FREQUENCY ?= 100000000 #100MHz
HALF_CLOCK_FREQUENCY ?= 50000000 #50MHz
UART_BITRATE ?= 115200
HAS_ETHERNET ?= 1
else ifeq ($(BOARD), zcu104)
DRAM_SIZE_64 ?= 0x0 #8GB
DRAM_SIZE_64_UP ?= 0x2 # 8GB
DRAM_SIZE_32 ?= 0x08000000 #128MB
CLOCK_FREQUENCY ?= 75000000 #75MHz
HALF_CLOCK_FREQUENCY ?= 37500000 #37.5MHz
UART_BITRATE ?= 115200
HAS_ETHERNET ?= 0
_RISCV_EXT ?= zicbom
else ifeq ($(BOARD), pynq_z2)
DRAM_SIZE_64 ?= 0x10000000 #256MB
DRAM_SIZE_64_UP ?= 0x0
DRAM_SIZE_32 ?= 0x08000000 #128MB
CLOCK_FREQUENCY ?= 25000000 #25MHz
HALF_CLOCK_FREQUENCY ?= 12500000 #12.5MHz
UART_BITRATE ?= 115200
HAS_ETHERNET ?= 0
else ifeq ($(BOARD), kr260)
DRAM_SIZE_64 ?= 0x40000000 #1GB
DRAM_SIZE_64_UP ?= 0x0
DRAM_SIZE_32 ?= 0x08000000 #128MB
CLOCK_FREQUENCY ?= 60000000 #60MHz
HALF_CLOCK_FREQUENCY ?= 30000000 #30MHz
UART_BITRATE ?= 115200
HAS_ETHERNET ?= 0 #old OpenHW-Group Eth interface
else
DRAM_SIZE_64 ?= 0x40000000 #1GB
DRAM_SIZE_64_UP ?= 0x0
DRAM_SIZE_32 ?= 0x08000000 #128MB
CLOCK_FREQUENCY ?= 50000000 #50MHz
HALF_CLOCK_FREQUENCY ?= 25000000 #25MHz
UART_BITRATE ?= 115200
HAS_ETHERNET ?= 1
endif

ifeq ($(CC),cc)
  CC = $(RISCV)/bin/${CROSSCOMPILE}gcc
  OBJCOPY = $(RISCV)/bin/$(CROSSCOMPILE)objcopy
endif
SED = sed
PLATFORM_DEFINES = -DCLOCK_FREQUENCY=$(CLOCK_FREQUENCY) -DUART_BITRATE=$(UART_BITRATE) -D$(PLATFORM)  -DXLEN=$(XLEN)

ifeq ($(XLEN), 64)
CFLAGS = $(PLATFORM_DEFINES) -Os -ggdb -march=rv64im_zicsr -mabi=lp64 -Wall -mcmodel=medany -mexplicit-relocs -ffreestanding
else
CFLAGS = $(PLATFORM_DEFINES) -O2 -ggdb  -march=rv32im_zicsr -mabi=ilp32 -W -Wall -mcmodel=medany -mexplicit-relocs -fno-builtin -ffreestanding
endif

CCASFLAGS = -mcmodel=medany -mexplicit-relocs
LDFLAGS = -nostdlib -nodefaultlibs -nostartfiles

INCLUDES = -I./ -I./src

SRCS_C = src/main.c src/uart.c src/spi.c src/sd.c src/gpt.c src/dw_mmc.c src/bouncebuf.c
SRCS_ASM = startup.S
OBJS_C = $(SRCS_C:.c=.o)
OBJS_S = $(SRCS_ASM:.S=.o)

MAIN = bootrom_$(XLEN).elf
MAIN_BIN = $(MAIN:.elf=.bin)
MAIN_IMG = $(MAIN:.elf=.img)
MAIN_SV = $(MAIN:.elf=.sv)

ifeq ($(PLATFORM), PLAT_AGILEX)
DTB = cv$(XLEN)a6_agilex.dtb
else
DTB = cv$(XLEN)a6.dtb
endif

ifeq ($(HAS_ETHERNET), 1)
SED_DELETE_OPT = -e "/DELETE_ETH/d"
else
SED_DELETE_OPT =
endif

ifeq ($(BOARD), zcu104)
SED_DELETE_OPT += -e "/DELETE_DUALCORE/d"
endif

#.PHONY: clean

$(MAIN): $(DTB) $(OBJS_C) $(OBJS_S) linker.lds
	$(CC) $(CFLAGS) $(LDFLAGS) $(INCLUDES) -Tlinker.lds $(OBJS_S) $(OBJS_C) -o $(MAIN)
	@echo "LD    >= $(MAIN)"
	@echo "BOOTROM PLATFORM IS : $(PLATFORM)"

%.img: %.bin
	dd if=$< of=$@ bs=128

%.bin: %.elf
	$(OBJCOPY) -O binary $< $@

%.o: %.c
	@echo "CC    <= $<"
	@$(CC) $(CFLAGS) $(INCLUDES) -c $<  -o $@

%.o: %.S
	@echo "CC    <= $<"
	@$(CC) $(CFLAGS) $(CCASFLAGS) $(INCLUDES) -c $<  -o $@

# The ISA string of the device tree is the base of the template with the
# extensions of _RISCV_EXT appended to it, if the board asks for any.  The
# underscore which separates them belongs to the placeholder rather than to the
# value, so that the substitution of an empty _RISCV_EXT removes it as well: a
# board which advertises nothing is left with `rv64imafdch`, not with the
# dangling `rv64imafdch_` an empty replacement would otherwise write.
%.dts: %.dts.in
	$(SED) -e "s/DRAM_SIZE_64_UP/$(DRAM_SIZE_64_UP)/g" \
	       -e "s/DRAM_SIZE_64/$(DRAM_SIZE_64)/g" \
	       -e "s/DRAM_SIZE_32/$(DRAM_SIZE_32)/g" \
	       -e "s/HALF_CLOCK_FREQUENCY/$(HALF_CLOCK_FREQUENCY)/g" \
	       -e "s/CLOCK_FREQUENCY/$(CLOCK_FREQUENCY)/g" \
	       -e "s/UART_BITRATE/$(UART_BITRATE)/g" \
	       -e "s/_RISCV_EXT/$(if $(_RISCV_EXT),_$(_RISCV_EXT))/g" \
	       $(SED_DELETE_OPT) $< > $@
	cat $@

%.dtb: %.dts
	dtc -I dts $< -O dtb -o cv$(XLEN)a6.dtb

%.sv: %.img
	@echo "PYTHON >= $(MAIN_SV)"
	./gen_rom.py $<

clean:
	$(RM) $(OBJS_C) $(OBJS_S) $(MAIN) $(MAIN_BIN) $(MAIN_IMG) *.dtb *.dts *.sv
	rm -f ./bootrom_32.h ./bootrom_64.h

all: $(MAIN) $(MAIN_BIN) $(MAIN_IMG) $(MAIN_SV)
	@echo "zero stage bootloader has been compiled!"

# DO NOT DELETE THIS LINE -- make depend needs it
