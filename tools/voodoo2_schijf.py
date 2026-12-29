#!/usr/bin/env python3
"""Maakt van de schijf met QDOS (voor de Voodoo 1) er een voor de Voodoo 2.

  python3 tools/voodoo2_schijf.py pc/dos/qdos.img <map van QDOS>/voodoo/cvg/glide3x.dxe pc/dos/qdos_v2.img

- zet de Glide voor de Voodoo 2 (cvg) erop, met een herstel: door een vergissing in Glide krijgt vakje 32 van de gammatabel altijd 0 in plaats van FF.
  Wit slaat dan om naar donker: de kern van een vlam werd groen. Zie ronde 57 in SPEC_NOTES.md.
- zet een eigen GLQ.BAT neer met een andere -gamma. Op de Voodoo 1 blijft de tabel op 1,7 staan en maakt -gamma 1.31 dat 1,3; op de Voodoo 2 zet Quake de tabel zelf op 1,0 en is het dus 0.77.
QDOS en Glide zijn van derden en worden niet meegeleverd; de bronschijf blijft zoals hij is."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
# cmpl $1,R[255]; sbb eax,eax; and eax,00FF0000; add eax,20000000: vakje 32 van de tabel
OUD, NIEUW = bytes.fromhex("19c0 2500 00ff 0005 0000 0020".replace(" ", "")), bytes.fromhex("19c0 2500 00ff 0005 ffff ff20".replace(" ", ""))
BAT = b"SET BLASTER=A220 I5 D1 H5 T6\r\nSET FX_GLIDE_NO_SPLASH=1\r\nSET MESA_FX_INFO=r\r\nqdosfx -nocdaudio -nojoy -nonet -gamma 0.77 %1 %2 %3 %4 %5 %6 %7 %8 %9\r\n"


def dxe(d):
    if d.count(OUD) != 1: raise SystemExit("dit is niet de verwachte glide3x.dxe voor de Voodoo 2 (%d plekken gevonden)" % d.count(OUD))
    return d.replace(OUD, NIEUW)


if __name__ == "__main__":
    import dos
    if len(sys.argv) != 4 or os.path.abspath(sys.argv[1]) == os.path.abspath(sys.argv[3]): raise SystemExit(__doc__)
    b, g, u = sys.argv[1:]; d = bytearray(open(b, "rb").read())
    dos.zet(d, "D:QUAKE/GLIDE3X.DXE", dxe(open(g, "rb").read())); dos.zet(d, "D:QUAKE/GLQ.BAT", BAT)
    open(u, "wb").write(d); print("klaar:", u)
