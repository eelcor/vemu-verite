CC ?= gcc
CFLAGS ?= -O2 -Wall

all: vemu

vemu: src/main.c src/verite.c src/verite.h
	$(CC) $(CFLAGS) -o vemu src/main.c src/verite.c -lm

tests/test_host: tests/test_host.c src/verite.c src/verite.h
	$(CC) $(CFLAGS) -Isrc -o $@ tests/test_host.c src/verite.c -lm

tests/test_kabel: tests/test_kabel.c fpga1768/host/linux/kabel.h
	$(CC) -std=gnu99 -O1 -g -fsanitize=address,undefined -Wall -Wno-unused-function -o $@ tests/test_kabel.c

test: vemu tests/test_host tests/test_kabel
	python3 tests/run_tests.py
	tests/test_host tests/fib.ram.bin
	tests/test_kabel
	! tests/test_kabel idcode 2> /dev/null
	! tests/test_kabel naam 2> /dev/null

# RTL van de RISC-kern tegen de emulator (vereist Icarus Verilog)
rtl-test: vemu
	python3 tests/rtl_tests.py

# Bordontwerp voor de Catapult 1768 en de JPEG-encoder (vereist ook Pillow)
bord-test: vemu
	python3 tests/jpeg_test.py
	python3 tests/ddr4_test.py
	python3 tests/bord1768_test.py
	python3 tests/bord1768_test.py ddr4

# x86-programma dat de Vérité aanstuurt (vereist yasm en qemu-system-i386, en Icarus)
pc-test:
	python3 tests/pc_test.py

dos-test: vga-test vrtbios-test voodoo-test geluid-test
	python3 tests/dos_test.py

# De ROM van de Vérité-kaart, in QEMU met vemu als PCI-kaart (bouwen met pc/qemu/bouw.sh)
vrtbios-test:
	python3 tests/vrtbios_test.py

# De PCI-kant van een Voodoo ernaast (Icarus); met zSST en Verilator erbij: python3 tests/voodoo_test.py --zsst <map>
voodoo-test:
	python3 tests/voodoo_test.py
	python3 tests/voodoo2_test.py

# De Sound Blaster: testprogramma en pagina; met z86_pc en Verilator erbij: python3 tests/geluid_test.py --kaart <map>
geluid-test:
	python3 tests/geluid_test.py

# Quake op RISC-V: C-bibliotheek en tekenlaag (LLVM en qemu-system-riscv32; Quake zelf is niet nodig)
riscv-test: vemu
	python3 tests/riscv_test.py
	python3 tests/rv_test.py

# De Vérité rekent, de Voodoo tekent: microcode/koppel.s in vemu naast een eigen berekening (vereist numpy)
koppel-test: vemu
	python3 tests/koppel_test.py

# Eigen OpenGL-laag voor GLQuake op de Voodoo 2, met en zonder de Vérité als rekenaar (vereist numpy)
v2gl-test: vemu
	python3 tests/v2gl_test.py

glqv-test:
	python3 tests/glqv_test.py

vga-test:
	python3 tests/vga_test.py

clean:
	rm -f vemu tests/test_host tests/test_kabel tests/*.bin tests/*.log rtl/*.vvp
