#!/usr/bin/env python3
"""Laat vemu een bewaard beeld van GLQuake tekenen. Gebruik: speel.py map/gl00300 uit.png [--uc V2000GL.UC]
Leest .kop (breedte, hoogte, adres, aantal woorden), .mem (geheugen van de kaart vanaf 1 MB) en .fifo (opdrachten), alle drie zoals quake ze schreef."""
import os, re, struct, subprocess, sys, tempfile
from PIL import Image
H = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def speel(naam, uc=None, extra=()):
    b, h, adres, n = struct.unpack("<4I", open(naam + ".kop", "rb").read()); w = struct.unpack("<%dI" % n, open(naam + ".fifo", "rb").read()); uc = uc or next((p for p in (H + "/drv/V2000GL_snel.UC", H + "/drv/V2000GL.UC") if os.path.exists(p)), None)
    if not uc: raise SystemExit("geen microcode: geef --uc V2000GL.UC (uit je eigen driver)")
    with tempfile.TemporaryDirectory() as d:
        open(d + "/f", "w").write("\n".join("%08x" % x for x in w))
        uit = subprocess.run([H + "/vemu", "--mem", "16", "--elf", uc, "--load", naam + ".mem@0x100000", "--fifo-file", d + "/f", "--max", "400000000", "--memdump", "%s/b@%d,%d" % (d, adres, b * h * 2), *extra], capture_output=True, text=True).stdout
        raw = open(d + "/b", "rb").read()
    im = Image.frombytes("RGB", (b, h), b"".join(bytes(((v >> 11) * 255 // 31, (v >> 5 & 63) * 255 // 63, (v & 31) * 255 // 31)) for v in struct.unpack(">%dH" % (b * h), raw))); return im, uit


if __name__ == "__main__":
    a = sys.argv[1:]; uc = a[a.index("--uc") + 1] if "--uc" in a else None
    if len(a) < 2: raise SystemExit(__doc__)
    im, uit = speel(a[0], uc); im.save(a[1]); print(uit.strip()[-600:])
