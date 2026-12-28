#!/usr/bin/env python3
"""GLQuake voor DOS op de Vérité (pc/quake): schijf maken, en spelen in QEMU met vemu als PCI-kaart.

  python3 tools/glqv.py schijf bron.img doel.img GLQV.EXE V2000GL.UC     kopie van een schijf met QUAKE\\ID1\\PAK0.PAK op D:, met het programma en GLV.BAT erbij
  python3 tools/glqv.py speel schijf.img uitmap [--opties "-width 320 +timedemo demo1"] [--beelden 6] [--tussen 5]

De microcode, Quake en DOS zijn van derden: niet meeleveren."""
import argparse, os, sys, time
from PIL import Image
import dos

BAT = b"@ECHO OFF\r\nREM GLQuake op de Verite: GLV, of GLV -width 320, GLV -width 512\r\nIF .%BLASTER%==. SET BLASTER=A220 I5 D1 H5 T6\r\nD:\r\nCD \\QUAKE\r\nGLQV.EXE -mem 32 %1 %2 %3 %4 %5 %6 %7 %8 %9\r\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter); sp = ap.add_subparsers(dest="wat", required=True)
    a = sp.add_parser("schijf"); [a.add_argument(x) for x in ("bron", "doel", "exe", "uc")]
    a = sp.add_parser("speel"); a.add_argument("schijf"); a.add_argument("uit"); a.add_argument("--opties", default="+timedemo demo1"); a.add_argument("--beelden", type=int, default=6); a.add_argument("--tussen", type=float, default=5); a.add_argument("--geluid", action="store_true", help="met een Sound Blaster 16; het geluid komt in uitmap/geluid.wav")
    a = ap.parse_args()
    if a.wat == "schijf":
        d = bytearray(open(a.bron, "rb").read())
        for n, f in (("D:QUAKE/GLQV.EXE", a.exe), ("D:QUAKE/V2000GL.UC", a.uc)): dos.zet(d, n, open(f, "rb").read())
        dos.zet(d, "GLV.BAT", BAT); open(a.doel, "wb").write(d); return
    uit = os.path.abspath(a.uit); os.makedirs(uit, exist_ok=True); pc = dos.Pc(os.path.abspath(a.schijf), verite=uit, mb=128, geluid=os.path.join(uit, "geluid.wav") if a.geluid else None)
    try:
        if not pc.wacht(40): raise SystemExit("DOS start niet")
        pc.typ("glv " + a.opties + "\n")
        for k in range(a.beelden):
            time.sleep(a.tussen); p = os.path.join(uit, "beeld%02d" % k); pc.monitor("screendump %s.ppm verite" % p); i = Image.open(p + ".ppm"); i.load(); i.save(p + ".png"); os.remove(p + ".ppm")
            print("%s.png %dx%d, %d kleuren" % ((p,) + i.size + (len(i.convert("RGB").getcolors(1 << 24)),)), flush=True)
        print("\n".join(x.rstrip() for x in pc.scherm() if x.strip()) if not isinstance(pc.scherm(), str) else pc.scherm())
    finally: pc.stop()


if __name__ == "__main__": main()
