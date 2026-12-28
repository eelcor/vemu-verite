#!/usr/bin/env python3
"""Maakt vQuake geschikt voor hoge beeldstanden met -nodma, in een eigen kopie van VQUAKE.EXE. Gebruik: vquake_groot.py bestand

Het bestand is VQUAKE.EXE zelf, of een schijf (.img) waar het op staat: er verandert geen byte van plaats.

Met -nodma maakt vQuake een overslagvoorraad van 128 KB in plaats van 1 MB. Een stand als 640x480 vraagt daaruit een blok van
307.200 bytes ineens en stopt dan met "v_malloc: pointer out of range". Dit zet ook zonder DMA 1 MB klaar; verder verandert er niets.
Het programma is van derden: alleen de lokale kopie aanpassen, niet meeleveren."""
import sys
# mov ebx,1024 ; cmp dword [..],0 ; jnz +5 ; mov ebx,128
VOOR, NA, OUD, NIEUW = b"\xbb\x00\x04\x00\x00\x83\x3d", b"\x00\x75\x05\xbb", b"\x80\x00\x00\x00", b"\x00\x04\x00\x00"


def ruim(exe):
    """Geeft (programma, aantal aangepaste plekken) terug."""
    d = bytearray(exe); n = 0; k = d.find(VOOR)
    while k >= 0:
        p = k + len(VOOR) + 4
        if d[p:p + 4] == NA and d[p + 4:p + 8] == OUD: d[p + 4:p + 8] = NIEUW; n += 1
        k = d.find(VOOR, k + 1)
    return bytes(d), n


if __name__ == "__main__":
    if len(sys.argv) < 2: raise SystemExit(__doc__)
    d, n = ruim(open(sys.argv[1], "rb").read())
    if n: open(sys.argv[1], "wb").write(d)
    print("%d plek(ken) aangepast in %s" % (n, sys.argv[1])); sys.exit(n == 0)
