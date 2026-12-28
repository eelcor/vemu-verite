#!/usr/bin/env python3
"""Vergelijkt wat de VGA van de DOS-pc tekende met wat er na de JPEG-encoder op het bord van over is: dos_beeld.py q > q.hex (kwantisatie) of dos_beeld.py uitvoer [beeld.png].

De uitvoer komt van +vuit in fpga1768/tb_1768dos.sv."""
import io, math, os, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
import mjpeg
from PIL import Image, ImageChops, ImageStat
q = mjpeg.kwant(80)
if sys.argv[1] == "q": print("\n".join("%08x" % x for x in mjpeg.kwant_opdrachten(q))); sys.exit()
d = open(sys.argv[1], "rb").read(); kop, d = d.split(b"\n", 1); b, h, n = map(int, kop.split()); assert len(d) == 2 * b * h + n
p = [d[k] << 8 | d[k + 1] for k in range(0, 2 * b * h, 2)]
wat = Image.new("RGB", (b, h)); wat.putdata([((v >> 11) * 255 // 31, (v >> 5 & 63) * 255 // 63, (v & 31) * 255 // 31) for v in p])
na = Image.open(io.BytesIO(mjpeg.jpeg(d[2 * b * h:], b, h, q))); na.load(); na = na.convert("RGB")
if len(sys.argv) > 2: na.save(sys.argv[2])
f = sum(x * x for x in ImageStat.Stat(ImageChops.difference(wat, na)).rms) / 3; db = 99 if f == 0 else 10 * math.log10(65025 / f); kleuren = len(set(p))
ok = db > 24 and kleuren > 100
print("%s VGA-beeld %dx%d, %d kleuren, %d bytes, %.1f dB" % ("OK  " if ok else "FOUT", b, h, kleuren, n, db)); sys.exit(not ok)
