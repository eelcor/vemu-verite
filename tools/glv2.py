#!/usr/bin/env python3
"""GLQuake voor DOS op de Voodoo 2 met onze eigen OpenGL-laag (pc/quake/gl_voodoo2.c): schijf maken, en spelen in QEMU met de RTL van de Voodoo 2 als PCI-kaart.

  python3 tools/glv2.py schijf bron.img doel.img GL2S.EXE                 kopie van een schijf met QUAKE\\ID1\\PAK0.PAK op D:, met het programma en GL2.BAT erbij
  python3 tools/glv2.py speel schijf.img uitmap voodoo.lib [--verite] [--opties "+map start"] [--beelden 6] [--tussen 10] [--geluid]

Het programma: pc/quake/bouw.py v2. De bibliotheek: tools/voodoo_qemu.py. Met --verite zit vemu als tweede kaart in de pc en krijgt Quake de optie -verite.
Quake en DOS zijn van derden: niet meeleveren."""
import argparse, os, shutil, sys, time
import dos
BAT = b"@ECHO OFF\r\nREM GLQuake op de Voodoo 2, eigen laag: GL2, of GL2 -verite, GL2 -los\r\nIF .%BLASTER%==. SET BLASTER=A220 I5 D1 H5 T6\r\nD:\r\nCD \\QUAKE\r\nGL2.EXE -mem 32 -nocdaudio -nojoy -nonet %1 %2 %3 %4 %5 %6 %7 %8 %9\r\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter); sp = ap.add_subparsers(dest="wat", required=True)
    a = sp.add_parser("schijf"); [a.add_argument(x) for x in ("bron", "doel", "exe")]
    a = sp.add_parser("speel"); [a.add_argument(x) for x in ("schijf", "uit", "lib")]; a.add_argument("--opties", default="+map start"); a.add_argument("--beelden", type=int, default=6); a.add_argument("--tussen", type=float, default=10); a.add_argument("--geluid", action="store_true"); a.add_argument("--verite", action="store_true")
    a = ap.parse_args()
    if a.wat == "schijf":
        if os.path.abspath(a.bron) == os.path.abspath(a.doel): raise SystemExit("bron en doel zijn hetzelfde bestand")
        d = bytearray(open(a.bron, "rb").read()); dos.zet(d, "D:QUAKE/GL2.EXE", open(a.exe, "rb").read()); dos.zet(d, "GL2.BAT", BAT); open(a.doel, "wb").write(d); return
    from PIL import Image
    uit = os.path.abspath(a.uit); os.makedirs(uit, exist_ok=True); s = uit + "/schijf.img"; shutil.copy(a.schijf, s)
    pc = dos.Pc(s, verite=uit if a.verite else None, mb=64, geluid=uit + "/geluid.wav" if a.geluid else None, voodoo=(os.path.abspath(a.lib), uit + "/toegang.txt"))
    try:
        if not pc.wacht(60): raise SystemExit("DOS start niet")
        pc.typ("gl2 " + ("-verite " if a.verite else "") + ("" if a.geluid else "-nosound ") + a.opties + "\n")
        for k in range(a.beelden):
            time.sleep(a.tussen); p = os.path.join(uit, "beeld%02d" % k)
            pc.monitor("screendump %s.ppm voodoo" % p); i = Image.open(p + ".ppm"); i.load(); i.save(p + ".png"); os.remove(p + ".ppm"); print("%s.png" % p, i.size, len(i.convert("RGB").getcolors(1 << 24)), "kleuren", flush=True)
        print("tekstscherm:", *[x.rstrip() for x in pc.scherm() if x.strip()][-12:], sep="\n")
    finally: pc.stop()


if __name__ == "__main__": main()
