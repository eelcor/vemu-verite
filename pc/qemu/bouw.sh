#!/bin/sh
# Bouwt QEMU 11.0.0 met vemu en de Voodoo als PCI-kaart: pc/dos/qemu/bouw/qemu-system-i386. De broncode staat uitgepakt in pc/dos/qemu/qemu-11.0.0
# (download.qemu.org, sha256 c04ca360...). Een geinstalleerde QEMU blijft zoals hij is. De chip van de Voodoo zit er niet in, zie tools/voodoo_qemu.py.
set -e
H=$(cd "$(dirname "$0")/../.." && pwd); Q="$H/pc/dos/qemu/qemu-11.0.0"; B="$H/pc/dos/qemu/bouw"
cp "$H/pc/qemu/verite_pci.c" "$H/pc/qemu/voodoo_pci.c" "$H/src/verite.c" "$H/src/verite.h" "$Q/hw/misc/"
grep -q verite_pci "$Q/hw/misc/meson.build" || echo "system_ss.add(when: 'CONFIG_PCI', if_true: files('verite_pci.c', 'verite.c'))" >> "$Q/hw/misc/meson.build"
grep -q voodoo_pci "$Q/hw/misc/meson.build" || echo "system_ss.add(when: 'CONFIG_PCI', if_true: files('voodoo_pci.c'))" >> "$Q/hw/misc/meson.build"
mkdir -p "$B"; cd "$B"
[ -f build.ninja ] || "$Q/configure" --target-list=i386-softmmu --without-default-features --enable-tcg --enable-system --enable-pixman --disable-werror --disable-docs > configure.log 2>&1
ninja -j "${N:-6}" qemu-system-i386 | tail -${T:-15}
