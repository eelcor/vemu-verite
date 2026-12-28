#!/usr/bin/env python3
"""water_demo - spiegelend water met een berekening per pixel, door eigen microcode (microcode/water.s) in vemu.

Gebruik: python3 tools/water_demo.py uit.png|uit.gif [--beelden n] [--blok 0|1|2] [--bilineair] [--meet]
  uit.png: één beeld; uit.gif: een lus van n beelden (standaard 48). --blok: één berekening per 1, 2 of 4 pixels.
  --meet: draait één beeld in de RTL (Icarus Verilog), vergelijkt die met vemu en geeft de cycli.
Alle beelden en golven worden hier berekend; er is geen driverbestand nodig. Vereist Pillow en numpy.
"""
import argparse, os, re, struct, subprocess, sys, tempfile
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(R, "tools"))
import vasm
B, H, LUCHT = 320, 240, 120                                 # beeld; de horizon ligt op rij 120
KADERS, KADER = 0x40000, B * H * 2


def b565(im):
    a = np.asarray(im.convert("RGB")).astype(np.uint16)
    return ((a[..., 0] >> 3) << 11 | (a[..., 1] >> 2) << 5 | a[..., 2] >> 3).astype(">u2").tobytes()


def lucht():
    """Zonsondergang met bergen, sterren en een zon vlak boven de horizon."""
    s = 4; r = np.random.default_rng(7)
    y = np.linspace(0, 1, LUCHT * s)[:, None]; x = np.linspace(0, 1, B * s)[None, :]
    punten = [(0, (18, 16, 58)), (.35, (74, 36, 108)), (.62, (196, 74, 104)), (.82, (250, 142, 78)), (1, (255, 214, 130))]
    a = np.stack([np.interp(y, [p[0] for p in punten], [p[1][k] for p in punten]) * np.ones_like(x) for k in range(3)], -1)
    d = np.hypot((x - .66) * B, (y - .80) * LUCHT)
    a += (np.exp(-d / 26) * 120)[..., None] * np.array([1, .72, .35])
    a = np.where((d < 11)[..., None], np.array([255, 246, 205]), a)
    im = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)); t = ImageDraw.Draw(im)
    for _ in range(70):
        px, py = r.integers(0, B * s), int(r.integers(0, LUCHT * s * 45 // 100)); g = int(r.integers(120, 255)); m = int(r.integers(1, 4))
        t.ellipse([px, py, px + m, py + m], fill=(g, g, min(255, g + 20)))
    xs = np.arange(0, B * s + 1)
    for hoogte, kleur, zaad in ((34, (104, 48, 100), 1), (22, (58, 30, 76), 5), (10, (24, 18, 46), 9)):
        q = np.random.default_rng(zaad); h = np.zeros(len(xs))
        for k in range(1, 7):
            h += np.abs(np.sin(xs / (B * s) * np.pi * (k * 2.1 + q.random()) + q.random() * 7)) / k ** 1.25
        h = h / h.max() * hoogte * s
        t.polygon([(0, LUCHT * s)] + [(int(i), int(LUCHT * s - 2 * s - v)) for i, v in zip(xs, h)] + [(B * s, LUCHT * s)], fill=kleur)
    return im.resize((B, LUCHT), Image.LANCZOS)


def ballon():
    s = 4; im = Image.new("RGBA", (64 * s, 48 * s), (0, 0, 0, 0)); t = ImageDraw.Draw(im)
    kleuren = [(236, 72, 60), (252, 206, 76), (46, 168, 176)]
    cx, cy, rad = 32 * s, 17 * s, 16 * s
    for i in range(9):                                      # banen van buiten naar binnen
        b = rad * np.cos(i / 9 * np.pi / 2)
        t.ellipse([cx - b, cy - rad, cx + b, cy + rad], fill=kleuren[i % 3])
    t.polygon([(cx - 11 * s, cy + 11.5 * s), (cx + 11 * s, cy + 11.5 * s), (cx + 3 * s, cy + 22 * s), (cx - 3 * s, cy + 22 * s)], fill=(196, 52, 48))
    t.line([(cx - 3 * s, cy + 22 * s), (cx - 2.5 * s, cy + 25 * s)], fill=(40, 24, 30), width=s // 2)
    t.line([(cx + 3 * s, cy + 22 * s), (cx + 2.5 * s, cy + 25 * s)], fill=(40, 24, 30), width=s // 2)
    t.rectangle([cx - 3 * s, cy + 25 * s, cx + 3 * s, cy + 29 * s], fill=(92, 54, 34))
    a = np.asarray(im.resize((64, 48), Image.LANCZOS)).copy()
    a[a[..., 3] < 128] = (255, 0, 255, 0)                    # F81F = doorzichtig
    return Image.fromarray(a[..., :3])


def golven():
    """Hellingen van een golfpatroon dat naadloos herhaalt. Eén kaart blijft onder 16383, dus twee passen in 16 bits met teken."""
    r = np.random.default_rng(3); n = 128
    z, x = np.meshgrid(np.arange(n), np.arange(n), indexing="ij"); hx = np.zeros((n, n)); hz = np.zeros((n, n))
    for _ in range(26):
        kx, kz = int(r.integers(-6, 7)), int(r.integers(1, 12)); f = 2 * np.pi * r.random(); k = np.hypot(kx, kz)
        c = np.cos(2 * np.pi * (kx * x + kz * z) / n + f) / k ** .55
        hx += c * kx / k; hz += c * kz / k
    m = max(np.abs(hx).max(), np.abs(hz).max()) / 16000
    hx, hz = np.round(hx / m).astype(int), np.round(hz / m).astype(int)
    return ((hx & 0xFFFF) << 16 | hz & 0xFFFF).astype(">u4").tobytes()


def rijtabel():
    f = lambda v: int(round(v * 65536)) & 0xFFFFFFFF
    t = b""
    for k in range(H - LUCHT):
        d = 900.0 / (k + 6)                                 # afstand in punten van de golfkaart
        dx = d / 150
        sterkte = min(1.0, (k + 4) / 60)
        t += struct.pack(">8I", f(-160 * dx), f(dx), f(sterkte * 14 / 32768), f((2 + sterkte * 34) / 32768), f(d * 1.6), f(LUCHT - 1 - k * .97), f(236 - k * .62), 0)
    return t


def geheugen(bilineair=False):
    bron = open(os.path.join(R, "microcode", "water.s")).read()
    if bilineair:
        bron = bron.replace("li   %177, #0x8014 ", "li   %177, #0x8094 ")
    woorden, _ = vasm.assemble(bron)
    ram = bytearray(KADERS)
    for a, w in woorden.items():
        ram[a:a + 4] = w.to_bytes(4, "big")
    for a, b in ((0x1000, rijtabel()), (0x10000, golven()), (0x20000, b565(lucht())), (0x34000, b565(ballon()))):
        ram[a:a + len(b)] = b
    return bytes(ram)


def opdracht(k, n, blok, plek=0):
    h = 2 * np.pi * k / n
    x, y = 72 + 40 * np.sin(h), 34 + 10 * np.sin(2 * h + 1)
    return [KADERS + plek * KADER, int(128 * 65536 * k / n), int(x) << 16 | int(y), blok]


def teken(ram, lijst, blok):
    """Tekent de beelden k/n uit lijst; hoogstens 16 tegelijk in het geheugen."""
    uit = []
    with tempfile.TemporaryDirectory() as d:
        p = lambda q: os.path.join(d, q)
        open(p("ram.bin"), "wb").write(ram)
        for i in range(0, len(lijst), 16):
            deel = lijst[i:i + 16]
            open(p("f.hex"), "w").write("\n".join("%08x" % w for j, (k, n) in enumerate(deel) for w in opdracht(k, n, blok, j)))
            r = subprocess.run([os.path.join(R, "vemu"), "--load", p("ram.bin") + "@0", "--start", "0x100", "--fifo-file", p("f.hex"), "--strict", "--max", "100000000",
                                "--memdump", "%s@0x%x,%d" % (p("m.bin"), KADERS, len(deel) * KADER)], capture_output=True, text=True)
            if "wacht op invoer-FIFO" not in r.stdout:
                sys.exit(r.stdout + r.stderr)
            a = np.frombuffer(open(p("m.bin"), "rb").read(), ">u2").reshape(len(deel), H, B).astype(np.uint32)
            rgb = np.stack([(a >> 11) * 255 // 31, (a >> 5 & 63) * 255 // 63, (a & 31) * 255 // 31], -1).astype(np.uint8)
            uit += [Image.fromarray(q) for q in rgb]
    return uit, r.stdout


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("uit", nargs="?"); ap.add_argument("--beelden", type=int, default=48); ap.add_argument("--blok", type=int, default=0, choices=(0, 1, 2))
    ap.add_argument("--bilineair", action="store_true"); ap.add_argument("--meet", action="store_true"); ap.add_argument("--traag", type=int, default=0)
    ap.add_argument("--geheugen", type=int, default=1, help="voor --meet: 0 = zonder wachttijd, 1 = blok-RAM, 2 = SDRAM")
    a = ap.parse_args(); ram = geheugen(a.bilineair)
    if a.uit:
        lus = a.uit.endswith(".gif")
        beelden, tekst = teken(ram, [(k, a.beelden) for k in range(a.beelden)] if lus else [(9, 48)], a.blok)
        beelden = [b.resize((2 * B, 2 * H), Image.NEAREST) for b in beelden]
        if lus:
            beelden[0].save(a.uit, save_all=True, append_images=beelden[1:], duration=50, loop=0)
        else:
            beelden[0].save(a.uit)
        print(re.search(r"draws=.*", tekst).group(0)); print("%d beeld(en) -> %s" % (len(beelden), a.uit))
    if a.meet:
        import rtl_cmp
        goed, t = rtl_cmp.vergelijk(ram, start=0x100, fifo=opdracht(9, 48, a.blok), traag=a.traag, geheugen=a.geheugen)
        c = int(re.search(r"(\d+) cycli", t).group(1))
        print("RTL %s aan vemu: %s\n%d cycli per beeld = %.1f beelden per seconde bij 60 MHz" % ("gelijk" if goed else "NIET gelijk", t, c, 60e6 / c))
        sys.exit(not goed)


if __name__ == "__main__":
    main()
