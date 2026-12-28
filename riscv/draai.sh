#!/bin/sh
# Draait Quake voor RISC-V in QEMU en telt de instructies. Gebruik: draai.sh <map met quake.elf en pak0.pak> [opties van Quake]
# De klok loopt op instructies: met "-mips 100" is het genoemde aantal beelden per seconde dat van een processor die er 100 miljoen per seconde doet.
D=$1; shift; cd "$D" || exit 1
exec qemu-system-riscv32 ${PLUGIN:+-plugin "$PLUGIN"} -M virt -m 256M -cpu rv32,d=on,f=on -bios none -display none -serial none -monitor none -icount shift=0,sleep=off \
    -semihosting-config enable=on,target=native,arg="quake $*" -kernel "${ELF:-quake.elf}" -device loader,file=pak0.pak,addr=0x86000000,force-raw=on
