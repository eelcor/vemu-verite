#!/usr/bin/env python3
"""Toetst onze ROM (pc/vrtbios.asm) op vemu als PCI-kaart in QEMU, met een eigen opstartsector. Vereist yasm en de QEMU uit pc/qemu/bouw.sh."""
import os, subprocess, sys, tempfile

R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path.insert(0, os.path.join(R, "tools"))
import vrtbios

Q = os.path.join(R, "pc", "dos", "qemu", "bouw", "qemu-system-i386")
GOED = {"pci": 0x20494350, "zoek": 0, "stand": 0x4F, "breed": 39, "prog": 0x800, "hou": 0x15, "start": 0x15, "kleur": 0x445566}

with tempfile.TemporaryDirectory() as t:
    rom, boot, uit = (os.path.join(t, n) for n in ("rom", "boot", "uit"))
    d = vrtbios.maak(rom)
    fout = (sum(d) & 255) != 0
    print("%s  controlegetal van de ROM" % ("FOUT" if fout else "OK  "))
    if not os.path.exists(Q):
        print("OVERGESLAGEN: geen QEMU met de Vérité-kaart; eerst pc/qemu/bouw.sh draaien")
        sys.exit(fout)
    subprocess.run(["yasm", "-f", "bin", "-o", boot, os.path.join(R, "tests", "vrtbios_boot.asm")], check=True)
    # rommel=0: de proef start het kleurentabelprogramma los, zonder de eerste kleur in %128 te zetten; dat doet de microcode anders
    try:
        subprocess.run([Q, "-machine", "pc", "-vga", "std", "-display", "none", "-serial", "file:" + uit, "-device", "verite,rommel=0", "-option-rom", rom,
                        "-device", "isa-debug-exit,iobase=0xf4,iosize=1", "-drive", "file=%s,format=raw,if=floppy" % boot, "-boot", "a"], timeout=15)
    except subprocess.TimeoutExpired:
        print("FOUT  QEMU stopte niet binnen 15 s")
        fout = 1
    w = dict(r.split("=") for r in open(uit).read().split() if "=" in r)
    for n, g in GOED.items():
        ok = int(w.get(n, "-1"), 16) == g
        fout |= not ok
        print("%s  %s = %s%s" % ("OK  " if ok else "FOUT", n, w.get(n), "" if ok else " (moet %X zijn)" % g))
sys.exit(fout)
