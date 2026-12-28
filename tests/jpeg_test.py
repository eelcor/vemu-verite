#!/usr/bin/env python3
"""Toetst de JPEG-encoder in RTL: een onafhankelijke decoder (libjpeg, via Pillow) moet het beeld lezen, en de kwaliteit moet gelijk zijn aan die van libjpeg."""
import io, math, os, random, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path[:0] = [os.path.join(R, "tools")]
import mjpeg


def beeld(soort, b, h, r):
    """Pixels als RGB565."""
    f = [r.uniform(.02, .3) for _ in range(6)]
    def p(x, y):
        if soort == "ruis": return r.getrandbits(16)
        if soort == "wit": return 0xFFFF
        if soort == "laatste":                               # per blok van 8x8 twee golven: een ergens op plaats 31 tot 46, en die van de allerlaatste plaats
            z = mjpeg.ZZ[31 + (x // 8 * 7 + y // 8 * 5) % 16]; g = lambda k: math.cos((2 * (x % 8) + 1) * (k % 8) * math.pi / 16) * math.cos((2 * (y % 8) + 1) * (k // 8) * math.pi / 16)
            v = round(32 + (4 + x // 8 % 7) * g(z) + (5 + y // 8 % 9) * g(63)); return v >> 1 << 11 | v << 5 | v >> 1
        c = [.5 + .5 * math.sin(f[k] * x + f[k + 3] * y) for k in range(3)]
        return int(c[0] * 31) << 11 | int(c[1] * 63) << 5 | int(c[2] * 31)
    return [[p(x, y) for x in range(b)] for y in range(h)]


def rgb(px):
    u = bytearray()
    for rij in px:
        for v in rij: a, g, c = v >> 11, v >> 5 & 63, v & 31; u += bytes((a << 3 | a >> 2, g << 2 | g >> 4, c << 3 | c >> 2))
    return Image.frombytes("RGB", (len(px[0]), len(px)), bytes(u))


def psnr(a, b):
    x, y = a.tobytes(), b.tobytes(); return 10 * math.log10(65025 / max(1e-9, sum((p - q) ** 2 for p, q in zip(x, y)) / len(x)))


def proef(sim, zaad, soort, b, h, kwaliteit, traag=0, marge=0, gam=0, hort=0):
    """hort: op het lastigste moment wacht het geheugen zoveel cycli. gam: 1 = door de kleurtabel (gamma 1,7; rood en blauw verschillend), 2 = tabel wel geladen maar niet gevraagd."""
    r = random.Random(zaad); px = beeld(soort, b, h, r); q = mjpeg.kwant(kwaliteit); stap = 2 * b + marge
    ram = b"".join(b"".join(v.to_bytes(2, "big") for v in rij) + r.randbytes(marge) for rij in px)
    with tempfile.TemporaryDirectory() as d:
        p = lambda x: os.path.join(d, x)
        open(p("r"), "w").write("\n".join(ram[k:k + 8].hex() for k in range(0, len(ram), 8)) + "\n")
        open(p("q"), "w").write("\n".join("%08x" % x for x in mjpeg.kwant_opdrachten(q, True)) + "\n")
        tab = [[round(255 * f ** (1 / g)) for f, g in ((i // 2 / 31, 1.7), (i / 63, 1.3), (i // 2 / 31, 2.2))] for i in range(64)]
        if gam: open(p("g"), "w").write("\n".join("%02x%02x%02x" % tuple(t) for t in tab) + "\n")
        uit = subprocess.run(["vvp", "-N", sim] + ["+gam=" + p("g")] * (gam > 0) + ["+gamuit"] * (gam == 2) + ["+hort=%d" % hort] + ["+ram=" + p("r"), "+n=%d" % (len(ram) // 8), "+q=" + p("q"), "+nx=%d" % (b // 16), "+ny=%d" % (h // 16), "+stap=%d" % stap, "+traag=%d" % traag, "+uit=" + p("u")], capture_output=True, text=True).stdout
        m = re.search(r"lengte (\d+) vol 0 cycli (\d+)", uit); naam = "jpeg %s %dx%d kwaliteit %d%s" % (soort, b, h, kwaliteit, ("", " met kleurtabel", " tabel uit")[gam] + (" haperend geheugen" if hort else ""))
        if not m: return False, naam + ": " + uit[:300]
        data = mjpeg.jpeg(bytes.fromhex(open(p("u")).read())[:int(m[1])], b, h, q)
    if os.environ.get("JPEG_UIT"): open(os.path.join(os.environ["JPEG_UIT"], "%s%d.jpg" % (soort, kwaliteit)), "wb").write(data)
    bron = rgb(px)
    if gam == 1: bron = Image.frombytes("RGB", (b, h), b"".join(bytes((tab[v >> 11 << 1][0], tab[v >> 5 & 63][1], tab[(v & 31) << 1][2])) for rij in px for v in rij))
    try: im = Image.open(io.BytesIO(data)); im.load()
    except Exception as e: return False, naam + ": decoder: %s" % e
    f = io.BytesIO(); bron.save(f, "JPEG", qtables=[[t[k] for k in range(64)] for t in q], subsampling="4:2:0"); los = Image.open(io.BytesIO(f.getvalue())); los.load()
    a, c = psnr(bron, im), psnr(bron, los)
    vlot = soort != "golf" or kwaliteit > 75 or traag or int(m[2]) * 256 < 520 * b * h       # de trappen moeten naast elkaar blijven werken
    return vlot and (a > c - .3 or a > 45) and len(data) < 1.05 * len(f.getvalue()) + 40, "%s: %.2f dB (libjpeg %.2f), %d bytes (%d), %d cycli per blok" % (naam, a, c, len(data), len(f.getvalue()), int(m[2]) * 256 // (b * h))


GEVALLEN = [(21, "laatste", 256, 128, 85, 0, 0, 0, 200), (22, "laatste", 256, 128, 95, 0, 0, 0, 200), (11, "golf", 64, 48, 85, 1, 0, 1), (12, "vlakken", 64, 48, 90, 0, 0, 1), (13, "golf", 64, 48, 85, 0, 0, 2), (1, "golf", 64, 48, 75), (2, "vlakken", 64, 32, 75, 3), (3, "ruis", 48, 32, 95, 5, 32), (4, "ruis", 32, 32, 100), (5, "wit", 32, 48, 50), (6, "golf", 48, 64, 10, 2, 16), (7, "vlakken", 32, 32, 100, 1), (8, "golf", 320, 240, 75)]


def bouw(doel):
    subprocess.run(["iverilog", "-g2012", "-s", "tb_jpeg", "-o", doel] + [os.path.join(R, "fpga1768", f) for f in ("jpeg_tab.sv", "jpeg_enc.sv", "tb_jpeg.sv")], check=True); return doel


if __name__ == "__main__":
    assert open(os.path.join(R, "fpga1768", "jpeg_tab.sv")).read() == mjpeg.tabel(), "jpeg_tab.sv is niet bijgewerkt"
    with tempfile.TemporaryDirectory() as d:
        sim = bouw(os.path.join(d, "s"))
        with ThreadPoolExecutor(6) as e: u = list(e.map(lambda g: proef(sim, *g), GEVALLEN))
    for g, t in u: print("OK   " if g else "FOUT ", t)
    sys.exit(not all(g for g, _ in u))
