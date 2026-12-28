#!/usr/bin/env python3
"""Speelt de demo van vQuake in QEMU met vemu als PCI-kaart en bewaart beelden als PNG. Gebruik: vquake.py uitmap [aantal [seconden ertussen]]
Nodig: pc/qemu/bouw.sh, pc/dos/dos.img met Quake op D: en de eigen kopieën in pc/dos/vquake/uit en pc/dos/v2dosfix/uit (van derden, niet meeleveren)."""
import os, sys, time
from PIL import Image
import dos

D = os.path.join(dos.R, "pc", "dos")


def main():
    if len(sys.argv) < 2: raise SystemExit(__doc__)
    uit = os.path.abspath(sys.argv[1]); n = int(sys.argv[2]) if len(sys.argv) > 2 else 8; tussen = float(sys.argv[3]) if len(sys.argv) > 3 else 3
    os.makedirs(uit, exist_ok=True); schijf = os.path.join(uit, "schijf.img"); d = bytearray(open(os.path.join(D, "dos.img"), "rb").read())
    for f in ("vquake/uit/VQUAKE.EXE", "vquake/uit/SPD3D.UC", "v2dosfix/uit/V2DOSFIX.EXE"):
        dos.zet(d, "D:QUAKE/" + os.path.basename(f), open(os.path.join(D, f), "rb").read())
    open(schijf, "wb").write(d)
    pc = dos.Pc(schijf, verite=uit)
    try:
        if not pc.wacht(40): raise SystemExit("DOS start niet")
        for x in ("d:", "cd quake", "v2dosfix vquake.exe"):
            pc.typ(x + "\n"); time.sleep(1); pc.wacht(15)
        pc.typ("vquake -nodma -nosound -nocdaudio -nojoy -nonet\n")
        for k in range(n):
            time.sleep(tussen); p = os.path.join(uit, "beeld%02d" % k); pc.monitor("screendump %s.ppm verite" % p)
            i = Image.open(p + ".ppm"); i.load(); i.save(p + ".png"); os.remove(p + ".ppm"); print("%s.png %dx%d, %d kleuren" % ((p,) + i.size + (len(i.convert("RGB").getcolors(1 << 24)),)))
    finally: pc.stop()


if __name__ == "__main__": main()
