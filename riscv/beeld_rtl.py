#!/usr/bin/env python3
"""Laat de RTL van de Verite een bewaard beeld van GLQuake tekenen, vergelijkt dat met vemu en telt de cycli.
Gebruik: beeld_rtl.py map/gl00400 --uc V2000GL.UC [--geheugen 0|1|2]
De testbank heeft 4 MB; daarom schuift dit eerst de gebruikte texturen bij elkaar. De uitslag in cycli is de tijd van de chip zelf, met de FIFO altijd vol."""
import argparse, os, struct, sys
H = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, H + "/tools")

PUNT = {1: 2, 2: 5, 19: 6, 20: 9, 21: 10}                                      # woorden per hoekpunt van de gebruikte formaten
STAP = lambda c: (0, 256, 512, 1024, 4, 768, 576, 1152)[c & 7] + (0, 16, 32, 64, 128, 1024, 2048, 4096)[c >> 4 & 7]


def ontleed(w):
    """Geeft (plaats, soort, aantal woorden, hoekpuntformaat) per opdracht; stopt met een fout bij iets onbekends."""
    i, vorm = 0, 0
    while i < len(w):
        x = w[i]
        if x >> 12 == 4 and x < 0x10000: r = ("textuur", 6)
        elif x >> 12 == 1 and x < 0x10000: r = ("register", 2)
        elif x == 13: r = ("wis", 6)
        elif x & 0xFFFF in (24, 27): vorm = x >> 16; r = ("driehoek" if x & 0xFFFF == 24 else "waaier", 1 + 3 * PUNT[vorm])
        elif x == 49: r = ("vervolg", 1 + PUNT[vorm])
        else: raise ValueError("woord %d: onbekende opdracht %08x" % (i, x))
        yield i, r[0], r[1], vorm; i += r[1]
    if i != len(w): raise ValueError("laatste opdracht is afgekapt")


def klein(naam):
    """(4 MB geheugen, opdrachten, kop): alleen de texturen die het beeld gebruikt, achter de beelden en de Z-buffer."""
    b, h, adres, n = struct.unpack("<4I", open(naam + ".kop", "rb").read()); w = list(struct.unpack("<%dI" % n, open(naam + ".fifo", "rb").read())); m = open(naam + ".mem", "rb").read()
    vrij = 0x100000 + 3 * ((b * h * 2 + 4095) & ~4095); uit = bytearray(4 << 20); plek = {}
    for i, soort, _, _ in ontleed(w):
        if soort != "textuur": continue
        a, s, maat = w[i + 1], STAP(w[i + 2]), w[i + 3]; lang = s * ((maat >> 16) + 1)
        if a not in plek:
            if vrij + lang > len(uit): raise SystemExit("texturen passen niet in 4 MB")
            uit[vrij:vrij + lang] = m[a - 0x100000:a - 0x100000 + lang]; plek[a] = vrij; vrij = (vrij + lang + 15) & ~15
        w[i + 1] = plek[a]
    return uit, w, (b, h, adres), vrij


if __name__ == "__main__":
    import rtl_cmp
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter); ap.add_argument("naam"); ap.add_argument("--uc", required=True); ap.add_argument("--geheugen", type=int, default=0); a = ap.parse_args()
    m, w, kop, vrij = klein(a.naam); st, _ = rtl_cmp.elf(a.uc)
    for va, d in st.items(): m[va:va + len(d)] = d
    print("%d opdrachtwoorden, %.2f MB gebruikt" % (len(w), vrij / 1048576), flush=True)
    goed, t = rtl_cmp.vergelijk(bytes(m), uc=a.uc, fifo=w, maxi=400000000, geheugen=a.geheugen, icache=True, eerlijk=True, tijd=3600); print(("GELIJK " if goed else "VERSCHIL ") + t); sys.exit(not goed)
