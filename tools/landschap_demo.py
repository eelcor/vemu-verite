#!/usr/bin/env python3
"""landschap_demo - vlucht over bergen en een spiegelend meer, met eigen microcode (microcode/landschap.s) in vemu.

Gebruik: python3 tools/landschap_demo.py uit.png|uit.gif [--beelden n] [--beeld k] [--meet]
  Het landschap (64 x 64 punten, textuur 1024 x 1024) staat in het kaartgeheugen en herhaalt zich naar alle kanten.
  Per beeld gaan 600 tot 950 woorden naar de kaart: de camera, de stand van de zon, de lucht, het wateroppervlak en de ballonnen.
  --meet: draait één beeld in de RTL (Icarus Verilog), vergelijkt het met vemu en geeft de cycli.
Alles wordt hier berekend; er is geen driverbestand nodig. Vereist Pillow en numpy.
"""
import argparse, functools, math, os, re, sys
import numpy as np
from PIL import Image, ImageDraw
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
import tnl_demo, vasm
B, H, N, TEX = 320, 240, 64, 1024
RIMPEL, BALLON, HOOGTE, PUNTEN, Z, WOLKEN, KADERS, GROND = 0x4000, 0x6000, 0x8000, 0x10000, 0x28000, 0x50000, 0x100000, 0x200000
STERREN, GLOED, SCHIJF, MAAN, LICHT, NORMAAL = 0x90000, 0xB0000, 0xB2000, 0xB4000, 0xD0000, 0xD8000
KADER, STROOM = 0x40000, 0x180000                            # op de kaart: twee kaders, dan twee stukken voor de JPEG-stroom
MAX_PUNT = (Z - PUNTEN) // 40
BRAND, VER, MIST0 = 200.0, 27.0, 7.0                         # brandpunt; hier is de mist dicht; hier begint hij
DAG = 96.0                                                   # seconden voor een dag en een nacht
f16 = lambda v: int(math.floor(v * 65536 + .5)) & 0xFFFFFFFF
glad = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def ruis(n, zaad, macht, laag=1, hoog=None):
    """Naadloos herhalende ruis: willekeurige golven met sterkte 1/frequentie^macht; gemiddeld 0, spreiding 1."""
    r = np.random.default_rng(zaad); f = np.hypot(*np.meshgrid(np.fft.fftfreq(n) * n, np.fft.fftfreq(n) * n)); f[0, 0] = 1
    s = np.fft.fft2(r.standard_normal((n, n))) * f ** -macht * (f >= laag) * (f <= (hoog or n)); s[0, 0] = 0; q = np.fft.ifft2(s).real
    return q / q.std()


def vergroot(a, m):
    """m keer zo groot met Catmull-Rom, naadloos; de oude punten blijven staan."""
    for as_ in (0, 1):
        t = np.arange(m) / m; p = [np.roll(a, -k, as_) for k in (-1, 0, 1, 2)]
        g = [(-t + 2 * t**2 - t**3) / 2, (2 - 5 * t**2 + 3 * t**3) / 2, (t + 4 * t**2 - 3 * t**3) / 2, (-t**2 + t**3) / 2]
        a = sum(np.multiply.outer(q, w) if as_ else np.moveaxis(np.multiply.outer(q, w), 2, 1) for q, w in zip(p, g))
        a = a.reshape((a.shape[0] * a.shape[1], a.shape[2]) if as_ == 0 else (a.shape[0], a.shape[1] * a.shape[2]))
    return a


@functools.lru_cache(None)
def hoogtes():
    """64 x 64 hoogtes [rij z][kolom x]; 0 = water."""
    basis = ruis(N, 11, 1.5, 1.5, 6); kam = 1 - np.abs(ruis(N, 23, 1.7, 2, 14)); fijn = ruis(N, 5, 1.2, 6, 28)
    h = basis * 1.05 + .55; berg = glad(.5, 2.1, h)
    h = np.where(h > 0, h * .75, h) + berg * (np.clip(kam, 0, 1) ** 1.3 * 3.0 + .9) + fijn * (.06 + .16 * berg)
    return np.where(h < .12, 0, h - .06)


@functools.lru_cache(None)
def grond():
    """Textuur 1024 x 1024: alleen de kleur naar hoogte en helling; zonlicht en slagschaduw rekent de chip uit."""
    m = TEX // N; h = vergroot(hoogtes(), m); r1, r2, r3 = ruis(TEX, 1, 1.1, 8), ruis(TEX, 2, .6, 40), ruis(TEX, 3, 1.6, 3)
    d = h + r1 * .022 * glad(.1, 1.2, h) + ruis(TEX, 4, 1.4, 24) * .05 * glad(.6, 2.2, h)
    gx, gz = (np.roll(d, -1, 1) - np.roll(d, 1, 1)) * m / 2, (np.roll(d, -1, 0) - np.roll(d, 1, 0)) * m / 2
    n = np.stack([-gx, np.ones_like(d), -gz], -1); n /= np.linalg.norm(n, axis=-1)[..., None]
    helling = 1 - n[..., 1]; kl = lambda *c: np.array(c, float)
    def meng(a, b, t): return a + (b - a) * t[..., None]
    gras = meng(kl(92, 122, 48), kl(138, 146, 64), glad(-1.2, 1.2, r3)); bos = kl(52, 86, 42)
    c = meng(gras, bos, glad(.0, 1.1, r2 * .22 + r1 * .3 + r3 * .75) * glad(.25, .5, h) * (1 - glad(1.7, 2.3, h)))
    c = meng(np.broadcast_to(kl(214, 190, 138), c.shape), c, glad(.10, .26, h + r1 * .02))
    rots = meng(kl(120, 98, 84), kl(164, 140, 120), glad(-1.3, 1.3, r1)); c = meng(c, rots, np.maximum(glad(.2, .34, helling + r1 * .025), glad(2.1, 2.8, h + r1 * .15)))
    c = meng(c, np.broadcast_to(kl(250, 250, 255), c.shape), glad(3.0, 3.45, h + r1 * .16) * (1 - glad(.42, .56, helling)))
    laag = np.fft.ifft2(np.fft.fft2(d) * np.exp(-(np.hypot(*np.meshgrid(np.fft.fftfreq(TEX), np.fft.fftfreq(TEX))) * 40) ** 2)).real
    return np.clip(c * 1.4 * (1 + np.clip((d - laag) * 3.5, -.3, .22) + .025 * r2)[..., None], 0, 255)      # kuilen donkerder, richels lichter


def b565(a, zaad=0):
    """565 met wat ruis tegen strepen."""
    r = np.random.default_rng(zaad).random(a.shape[:2]) - .5
    return tnl_demo.b565(np.clip(a + (r[..., None] * np.array([8, 4, 8])), 0, 255))


def b4444(c, a, zaad=0):
    """Kleur 0-255 en dekking 0-1, met wat ruis tegen strepen."""
    r = np.random.default_rng(zaad).random(a.shape) - .5; q = lambda v: np.clip(v * 15 + .5 + r * .9 * (v > .035), 0, 15.99).astype(int); c = np.broadcast_to(c, a.shape + (3,))
    return (q(a) << 12 | (c[..., 0] / 17 + .5).astype(int) << 8 | (c[..., 1] / 17 + .5).astype(int) << 4 | (c[..., 2] / 17 + .5).astype(int)).astype(">u2").tobytes()


def wolken():
    """1024 x 128: een hele ronde, van de horizon (onderste rij) omhoog; de kleur komt van het tijdstip."""
    el = ((127.5 - np.arange(128)) / 163)[:, None]; w = ruis(TEX, 31, 1.7, 3, 90)[:512:4, :] + .4 * ruis(TEX, 32, 1.1, 10, 200)[:512:4, :]
    a = glad(.1, 1.7, w) * glad(.08, .30, el) * .9; return b4444((255 - 70 * glad(.9, 2.4, w))[..., None], a, 1)


def sterren():
    r = np.random.default_rng(12); a, c = np.zeros((256, 256)), np.full((256, 256, 3), 255.)
    for _ in range(420): y, x = r.integers(0, 256, 2); a[y, x] = r.random() ** 2.2 * .85 + .15; c[y, x] = ((255, 255, 255), (190, 210, 255), (255, 226, 190))[r.integers(0, 3)]
    for _ in range(22): y, x = r.integers(1, 255, 2); a[y, x] = 1; a[y, x - 1] = a[y, x + 1] = a[y - 1, x] = a[y + 1, x] = .3
    return b4444(c, a, 2)


def rond():
    """Drie texturen van 64 x 64: de gloed om de zon, de zonneschijf en de maan."""
    y, x = (np.mgrid[0:64, 0:64] - 31.5) / 31.5; r = np.hypot(x, y); vlek = ruis(64, 6, 1.6, 2, 12); wit = np.full((64, 64, 3), 255.)
    return b4444(wit, (np.exp(-r * 2.6) - math.exp(-2.6)) / (1 - math.exp(-2.6)) * (r < 1), 3), b4444(wit, glad(1, .86, r), 4), b4444((255 - 75 * glad(.1, 1.2, vlek))[..., None], glad(1, .9, r), 5)


def rimpel():
    """64 x 64, 4444: lichte en donkere golfjes; de alfa zegt hoe sterk."""
    r = np.random.default_rng(8); z, x = np.mgrid[0:64, 0:64] / 64 * 2 * math.pi; q = np.zeros((64, 64))
    for _ in range(22):
        kx, kz = int(r.integers(-4, 5)), int(r.integers(2, 11)); q += np.cos(kx * x + kz * z + r.random() * 7) / math.hypot(kx, kz) ** .7
    q /= np.abs(q).max(); a = np.clip((np.abs(q) - .12) * 1.5, 0, .9)
    c = np.where((q > 0)[..., None], np.array([255, 246, 232]), np.array([16, 52, 84]))
    c = (c / 17 + .5).astype(int); return ((a * 15 + .5).astype(int) << 12 | c[..., 0] << 8 | c[..., 1] << 4 | c[..., 2]).astype(">u2").tobytes()


def ballon():
    """64 x 64, 1555: bit 15 = zichtbaar."""
    s = 4; im = Image.new("RGBA", (64 * s, 64 * s)); t = ImageDraw.Draw(im); cx, cy, rad = 32 * s, 24 * s, 23 * s
    t.polygon([(cx - 17 * s, cy + 15 * s), (cx + 17 * s, cy + 15 * s), (cx + 4 * s, cy + 30 * s), (cx - 4 * s, cy + 30 * s)], fill=(200, 58, 46, 255))
    for i in range(9):
        b = rad * math.cos(i / 9 * math.pi / 2); t.ellipse([cx - b, cy - rad, cx + b, cy + rad], fill=((226, 62, 50, 255), (250, 204, 84, 255), (246, 240, 226, 255))[i % 3])
    for d in (-4, 4): t.line([(cx + d * s, cy + 30 * s), (cx + d * s * .8, cy + 35 * s)], fill=(50, 34, 30, 255), width=s // 2)
    t.rectangle([cx - 4 * s, cy + 35 * s, cx + 4 * s, cy + 39 * s], fill=(104, 64, 38, 255)); a = np.asarray(im.resize((64, 64), Image.LANCZOS)).astype(float)
    a[..., :3] *= (1.12 - .5 * np.arange(64) / 64)[None, :, None]; c = np.clip(a, 0, 255).astype(np.uint16)
    return ((c[..., 3] > 127) * 0x8000 | c[..., 0] >> 3 << 10 | c[..., 1] >> 3 << 5 | c[..., 2] >> 3).astype(">u2").tobytes()


def geheugen(met_grond=True):
    woorden, _ = vasm.assemble(open(os.path.join(R, "microcode", "landschap.s")).read()); ram = bytearray(0x400000 if met_grond else KADERS)
    for a, w in woorden.items(): ram[a:a + 4] = w.to_bytes(4, "big")
    assert max(woorden) < RIMPEL; h = np.round(np.hstack([hoogtes()] * 2) * 65536).astype(">u4").tobytes()
    a = hoogtes(); gx, gz = (np.roll(a, -1, 1) - np.roll(a, 1, 1)) / 2, (np.roll(a, -1, 0) - np.roll(a, 1, 0)) / 2; n = np.stack([-gx, np.ones_like(a), -gz]) / np.sqrt(1 + gx**2 + gz**2)
    vast = lambda *q: (np.round(np.hstack(q) * 65536).astype(np.int64) & 0xFFFFFFFF).astype(">u4").tobytes()
    stukken = [(RIMPEL, rimpel()), (BALLON, ballon()), (HOOGTE, h), (NORMAAL, vast(a, n[0]) + vast(n[1], n[2]))]
    if met_grond: stukken += [(WOLKEN, wolken()), (STERREN, sterren()), (GROND, b565(grond(), 2))] + list(zip((GLOED, SCHIJF, MAAN), rond()))
    for a, b in stukken: ram[a:a + len(b)] = b
    return bytes(ram)


def belicht(ram, tijd):
    """Geeft het geheugen terug met het licht voor dit tijdstip er al in, zoals het na een tijdje draaien is."""
    m = tnl_demo.vemu(ram, licht(tijd, 0, 128) + [0], 1, ((LICHT, 0x10000),))[0]; return ram[:LICHT] + m + ram[LICHT + 0x10000:]


# ---------------------------------------------------------------- tijd van de dag
def zon(tijd):
    """Richting naar de zon (x, y, z). Rond zonsopkomst en zonsondergang loopt de klok langzamer, want dan is er het meest te zien."""
    a = 2 * math.pi * (tijd / DAG + .06); f = a - .3 * math.sin(2 * a); return math.cos(f), .80 * math.sin(f), -.60 * math.sin(f)


#        hoogte van de zon: horizon, midden, hoog in de lucht, omgevingslicht, zonlicht; de laatste drie regels vervangen bij de ochtend
LUCHT = ((-.25, (30, 38, 66), (16, 22, 48), (6, 9, 26), (50, 62, 108), (0, 0, 0)), (-.12, (92, 66, 92), (44, 46, 88), (16, 22, 56), (72, 72, 112), (0, 0, 0)),
         (-.02, (226, 130, 96), (140, 104, 130), (44, 60, 116), (102, 92, 118), (60, 24, 8)), (.08, (246, 180, 124), (196, 168, 160), (76, 112, 176), (104, 104, 130), (151, 100, 50)),
         (.30, (214, 206, 200), (150, 180, 214), (80, 130, 204), (106, 120, 152), (149, 134, 102)), (.60, (196, 214, 226), (120, 168, 220), (56, 110, 196), (106, 122, 154), (149, 133, 101)))
OCHTEND = {-.12: ((96, 78, 116), (48, 54, 100), (18, 26, 64)), -.02: ((234, 152, 144), (152, 126, 164), (56, 78, 136)), .08: ((246, 200, 178), (192, 180, 196), (86, 128, 194))}


def lucht(tijd):
    """(horizon, midden, hoog, omgevingslicht, licht van zon of maan, richting van dat licht) op dit tijdstip; kleuren 0-255."""
    x, y, z = zon(tijd); rij = [(q[0],) + (OCHTEND[q[0]] + q[4:] if x > 0 and q[0] in OCHTEND else q[1:]) for q in LUCHT]; h = max(rij[0][0], min(rij[-1][0], y))
    a, b = next((a, b) for a, b in zip(rij, rij[1:]) if h <= b[0]); t = (h - a[0]) / (b[0] - a[0]); k = [np.array(p) + (np.array(q) - np.array(p)) * t for p, q in zip(a[1:], b[1:])]
    if y > 0: k[4] = k[4] * float(glad(0, .05, y)); return (*k, (x, y, z))
    return (*k[:4], np.array([44, 54, 84.]) * float(glad(.03, .2, -y)), (-x, -y, -z))      # de volle maan staat recht tegenover de zon


def licht(tijd, regel, aantal):
    """Opdracht 5: werk 'aantal' lijnen van het licht bij; 'regel' telt door over de beelden."""
    x, y, z = lucht(tijd)[5]; langs_x = abs(x) > abs(z); groot, klein = (x, z) if langs_x else (z, x); stap = 1 if groot > 0 else -1; v = klein / abs(groot); n = math.sqrt(x * x + z * z + (y + .15) ** 2)
    return [5, -stap * regel & 63, stap & 0xFFFFFFFF, aantal, 2 if langs_x else 9, 9 if langs_x else 2, math.floor(v) & 0xFFFFFFFF, f16(v - math.floor(v)) & 0xFFFF, f16(max(y, .01) / abs(groot)), f16(x / n), f16((y + .15) / n), f16(z / n)]


def hoogte_op(x, z):
    h = hoogtes(); i, j = math.floor(x), math.floor(z); u, v = x - i, z - j; q = lambda a, b: float(h[(j + b) % N, (i + a) % N])
    return (q(0, 0) * (1 - u) + q(1, 0) * u) * (1 - v) + (q(0, 1) * (1 - u) + q(1, 1) * u) * v


def bodem(x, z, straal=3):
    """Hoogste punt in de buurt; daar moet de camera ruim boven blijven, want er is geen afsnijden aan de voorkant."""
    h = hoogtes(); i, j = round(x), round(z)
    return max(float(h[(j + b) % N, (i + a) % N]) for a in range(-straal, straal + 1) for b in range(-straal, straal + 1) if a * a + b * b <= straal * straal + 1)


VRIJ = 1.75                                                  # zoveel moet de camera boven alles in de buurt blijven


class Camera:
    """x, z in cellen; y hoogte; koers 0 = naar +z; rol < 0 in een bocht naar rechts (de horizon loopt dan rechts omhoog); horizon = schermrij van de horizon."""
    def __init__(self, x, y, z, koers, rol=0.0, horizon=92.0): self.x, self.y, self.z, self.koers, self.rol, self.horizon = x, y, z, koers, rol, horizon


RONDE = 1800                                                 # beelden per rondvlucht


def _pad(t):
    a = 2 * math.pi * t; return 64 * t + 9 * math.sin(a) + 5 * math.sin(3 * a + 1), 64 * t + 11 * math.sin(2 * a + .6) + 4 * math.sin(5 * a)


@functools.lru_cache(None)
def _vluchthoogte():
    n = 360; h = np.array([bodem(*_pad(k / n)) for k in range(n)]) + VRIJ
    for _ in range(3): h = np.maximum.reduce([np.roll(h, k) for k in range(-5, 6)])
    k = np.hanning(33); k /= k.sum(); return np.convolve(np.concatenate([h[-16:], h, h[:16]]), k, "valid")


def rondvlucht(k):
    """De automatische vlucht: een gesloten route over het hele landschap."""
    t = k / RONDE % 1; e = 1 / 720; (x0, z0), (x, z), (x1, z1) = _pad(t - e), _pad(t), _pad(t + e); koers = math.atan2(x1 - x0, z1 - z0)
    draai = (math.atan2(x1 - x, z1 - z) - math.atan2(x - x0, z - z0) + math.pi) % (2 * math.pi) - math.pi; h = _vluchthoogte(); q = t * len(h); i = int(q)
    y = h[i % len(h)] * (1 - q + i) + h[(i + 1) % len(h)] * (q - i)
    return Camera(x, y, z, koers, max(-.42, min(.42, -draai * 7)))


class Piloot:
    """Vliegt in echte tijd. Zonder toetsen volgt hij de route van de rondvlucht; met toetsen stuurt de gebruiker, en na RUST seconden zonder
    toetsen neemt hij het weer over. Hij blijft altijd boven het land."""
    RUST = 8.0

    def __init__(self, t=0.0):
        x, z = _pad(t); x1, z1 = _pad(t + .002); self.t, self.v, self.hoger, self.bocht, self.tijd, self.stil = t, 3.0, .3, 0.0, 0.0, 99.0
        self.c = Camera(x, bodem(x, z) + VRIJ + .3, z, math.atan2(x1 - x, z1 - z))

    def stap(self, dt, toetsen=()):
        """toetsen: deelverzameling van links, rechts, op, neer, sneller, trager, tijd (de dag gaat twaalf keer zo snel; de vlucht blijft gelijk)."""
        c = self.c; dt = min(dt, .1); self.tijd += dt * (12 if "tijd" in toetsen else 1); toetsen = [q for q in toetsen if q != "tijd"]; self.stil = 0.0 if toetsen else self.stil + dt; k = lambda a, b: (a in toetsen) - (b in toetsen)
        if self.stil < self.RUST:
            stuur = k("rechts", "links"); self.hoger = max(0, min(6, self.hoger + 2.2 * dt * k("op", "neer"))); self.v = max(.8, min(8, self.v + 3 * dt * k("sneller", "trager")))
        else:                                                # naar een punt verderop op de route; de wereld herhaalt zich na N cellen
            weg = lambda t: [(a - b + N / 2) % N - N / 2 for a, b in zip(_pad(t), (c.x, c.z))]
            if self.stil - dt < self.RUST: self.t = min((i / 720 for i in range(720)), key=lambda t: math.hypot(*weg(t)))
            while math.hypot(*weg(self.t)) < 5: self.t += .0005
            dx, dz = weg(self.t); fout = (math.atan2(dx, dz) - c.koers + math.pi) % (2 * math.pi) - math.pi; stuur = max(-1, min(1, fout * 1.6))
            self.hoger += (.3 - self.hoger) * dt * .5; self.v += (3.0 - self.v) * dt * .5
        self.bocht += (stuur * .8 - self.bocht) * min(1, 2.5 * dt); c.koers += self.bocht * dt; c.rol = -.55 * self.bocht
        s, q = math.sin(c.koers), math.cos(c.koers); c.x += s * self.v * dt; c.z += q * self.v * dt
        doel = max(bodem(c.x + s * a, c.z + q * a) for a in (0, .8 * self.v, 1.6 * self.v)) + VRIJ + self.hoger
        c.y = max(c.y + max(-1.6, min(4, (doel - c.y) * 1.5)) * dt, bodem(c.x, c.z, 2) + VRIJ - .25); return c


BALLONNEN = ((20, 20, 1.0), (39, 31, 1.5), (8, 50, 1.2), (52, 8, .8), (47, 54, 1.1))


def _argb(c, a=255): return int(a) << 24 | int(c[0]) << 16 | int(c[1]) << 8 | int(c[2])


def _licht(bij, basis):
    """Zes woorden voor kleur = basis + bij x licht, in de volgorde van de microcode."""
    return [f16(float(v)) for v in (bij[0], basis[0], bij[1], bij[2], basis[1], basis[2])]


def _vlak(bron, sm, mask, stride, dm, kleur, hoeken, mist=0, dc=0x2FB, verloop=None):
    """hoeken A B C D als (X, Y, w, F, U, V). verloop: (kleur onder, kleur boven); die loopt dan van A B naar C D."""
    uit = [bron, sm, mask, stride, dm, kleur, mist, dc] + (_licht(verloop[1] - verloop[0], verloop[0]) if verloop else _licht((0, 0, 0), (kleur >> 16 & 255, kleur >> 8 & 255, kleur & 255)))
    for i, (x, y, w, f, u, v) in enumerate(hoeken):
        q = int(2**24 / w) & ~0x7F
        uit += [f16(round(x * 16) / 16), f16(round(y * 16) / 16), q, f16(f) & ~0xFF & 0xFFFFFFFF, int(math.floor(u * 65536 * q / 2**24)) & 0xFFFFFFFF, int(math.floor(v * 65536 * q / 2**24)) & 0xFFFFFFFF, (i > 1) << 16]
    return uit


REGELS = 8                                                   # zoveel lijnen licht per beeld; in 8 beelden is het hele land bij


def opdracht(c, tijd=0.0, doel=KADERS, eind=True, regel=0, regels=REGELS):
    """Alle woorden van één beeld. tijd (seconden) laat het water en de ballonnen bewegen en bepaalt de stand van de zon."""
    s, k, sr, kr = math.sin(c.koers), math.cos(c.koers), math.sin(c.rol), math.cos(c.rol); my = c.horizon - H / 2
    # het scherm draait om zijn midden; de horizon ligt my pixels hoger dan het midden
    def scherm(xp, yp): return B / 2 + xp * kr - (yp + my) * sr, H / 2 + xp * sr + (yp + my) * kr
    def punt(x, y, z):                                       # wereld -> X, Y, w
        dx, dz = x - c.x, z - c.z; w = dx * s + dz * k; return (*scherm(BRAND * (dx * k - dz * s) / w, BRAND * (c.y - y) / w), w)
    horizon, midden, hoog, omgeving, zonlicht, _ = lucht(tijd); zx, zy, zz = zon(tijd); dith = 1 << 20; nevel = _argb(horizon); meng = 0xC | 1 << 19 | 2 << 4 | 3 << 8      # zonder dither: waar de dekking 0 is, blijft het beeld zo gelijk
    helder = np.clip((omgeving + .75 * zonlicht) / 215, 0, 1); lijst = []
    # hemel: 200 pixels per radiaal, dus alles staat recht evenredig op het scherm en draait mee met de horizon
    def stuk(x0, x1, onder, boven, u0=0, u1=0, v0=0, v1=0, f=255): return [(*scherm(x, y), 1.0, f, u, v) for y, v in ((onder, v0), (boven, v1)) for x, u in ((x0, u0), (x1, u1))]
    def banden(b): lijst.extend(_vlak(0, 4, 0, 0x4260, 0xC | dith, 0xFFFFFFFF, stuk(-265, 265, y0, y1), 0, 0x1FB, (np.asarray(k0, float), np.asarray(k1, float))) for y0, k0, y1, k1 in b)
    def bol(bron, x, y, straal, kleur, dekking, water=False, rek=1.0):
        """Rond plaatje aan de hemel, afgesneden bij de horizon; water = het spiegelbeeld eronder."""
        if dekking < 4 or abs(x) > 230 + straal: return
        o, b = min(0, y + straal), y - straal                # y is negatief boven de horizon
        if b >= -.5 or o < -175: return
        v = lambda q: (q - y + straal) / straal * 31.5 + .25; m = -rek if water else 1
        lijst.append(_vlak(bron, 0x35, 63 << 16 | 63, 0x424240, meng, _argb(kleur), [stuk(x - straal, x + straal, o * m, b * m, .25, 63.25, v(o), v(b), dekking), stuk(x - straal, x + straal, b * m, o * m, .25, 63.25, v(b), v(o), dekking)][water]))
    def plek(x, y, z): return ((math.atan2(x, z) - c.koers + math.pi) % (2 * math.pi) - math.pi) * 200, -math.asin(y) * 200
    zon_, maan_ = plek(zx, zy, zz), plek(-zx, -zy, -zz); laag_ = float(1 - glad(.05, .5, abs(zy))); nacht = float(glad(.02, .22, -zy)); ks = np.array([255, 244, 214]) * (1 - laag_) + np.array([255, 150, 70]) * laag_
    diep = lambda k: k * .62 + np.array([10, 34, 50]) * helder.mean() ** 2
    banden(((0, horizon, -35, horizon * .45 + midden * .55), (-35, horizon * .45 + midden * .55, -85, midden * .5 + hoog * .5), (-85, midden * .5 + hoog * .5, -165, hoog)))
    banden(((25, horizon, 0, horizon), (100, diep(midden), 25, horizon), (220, diep(hoog), 100, diep(midden))))
    if nacht > .02:
        u = c.koers % (2 * math.pi) * 1024 / 2 / math.pi; lijst.append(_vlak(STERREN, 0x35, 255 << 16 | 255, 0x424220, meng, 0xFFFFFFFF, stuk(-265, 265, -12, -175, u - 216, u + 216, 246, 113, 255 * nacht)))
    for water in (0, 1):
        t = .55 if water else 1; bol(GLOED, *zon_, 60 + 80 * laag_, ks, 235 * t * float(glad(-.16, .02, zy)) * (.45 + .55 * laag_), water, 1.5); bol(SCHIJF, *zon_, 11 + 5 * laag_, ks * .35 + 165, 255 * t, water)
        bol(GLOED, *maan_, 44, (150, 170, 220), 120 * nacht * t, water, 1.6); bol(MAAN, *maan_, 11, (236, 238, 246), 255 * t * nacht, water)
    kw = np.clip(horizon * .45 + helder * 150, 0, 255); u = c.koers % (2 * math.pi) * TEX / 2 / math.pi; d = 255 * (.35 + .65 * helder.mean())
    lijst.append(_vlak(WOLKEN, 0x35, 127 << 16 | 1023, 0x4260, meng, _argb(kw), stuk(-265, 265, 0, -155, u - 216, u + 216, 127.4, 1.1, d)))
    lijst.append(_vlak(WOLKEN, 0x35, 127 << 16 | 1023, 0x4260, meng, _argb(kw * .8), stuk(-265, 265, 155, 0, u - 216, u + 216, 1.1, 127.4, d * .5)))
    # nevel boven het verre water, even dicht als over het land; in stukken, want alfa loopt recht op het scherm en de mist niet
    def strook(w):
        q = []
        for a in (-1, 1): a *= 1.35 * w + .8; X, Y, _ = punt(c.x + s * w + a * k, 0, c.z + k * w - a * s); q.append((X, Y, w, max(0, min(255, 255 * (w - MIST0) / (VER - MIST0))), 0, 0))
        return q
    for w1, w2 in ((MIST0, 13), (13, VER), (VER, 500)): lijst.append(_vlak(0, 4, 0, 0x4260, meng | dith, nevel, strook(w1) + strook(w2)))
    uit = licht(tijd, regel, regels) + [1, doel, 2, len(lijst)] + [w for q in lijst for w in q]
    # terrein: het rechthoekige stuk van het raster waar het beeld in past
    br = 1.02 * VER; ps = [(c.x - s * 1.5 + a * k, c.z - k * 1.5 - a * s) for a in (-1.5, 1.5)] + [(c.x + s * VER + a * k, c.z + k * VER - a * s) for a in (-br, br)]
    i0, i1 = math.floor(min(p[0] for p in ps)), math.ceil(max(p[0] for p in ps)); j0, j1 = math.floor(min(p[1] for p in ps)), math.ceil(max(p[1] for p in ps))
    ni, nj = i1 - i0 + 1, j1 - j0 + 1; assert ni <= 64 and nj <= 64 and ni * nj <= MAX_PUNT, (ni, nj)
    ox, oz = (math.floor(v / N) * N for v in (c.x, c.z)); dx, dz = i0 - c.x, j0 - c.z; f = BRAND; mk = 255 / (VER - MIST0)
    # A = w * X zonder het midden: f * xr * kr - (f * (hoogteverschil) + my * w) * sr;  B net zo
    A = lambda xr, y, w: f * xr * kr - (f * y + my * w) * sr
    Bv = lambda xr, y, w: f * xr * sr + (f * y + my * w) * kr
    paar = lambda xr, y, w: [f16(A(xr, y, w)), f16(Bv(xr, y, w))]
    uit += [3, HOOGTE + (j0 % N) * 512 + (i0 % N) * 4, ni, nj] + paar(dx * k - dz * s, c.y, dx * s + dz * k) + paar(k, 0, s) + paar(-s, 0, k)
    w0 = dx * s + dz * k; uit += [f16(w0), f16((VER - w0) * mk), f16(s), f16(-s * mk), f16(k), f16(-k * mk)]
    m = TEX // N; uit += [f16((i0 - ox) * m), f16((j0 - oz) * m), f16(m), 0, 0, f16(m)] + [f16(f * sr), f16(-f * kr)]
    grond_ = [GROND, 0x34, 1023 << 16 | 1023, 0x424260]; zm = 4 << 12 | 1 << 16 | 1 << 21 | 0xC | dith
    uit += [4, 0] + grond_ + [zm, nevel] + _licht(zonlicht, omgeving); t = np.array([.66, .75, .82]); uit += [4, 1] + grond_ + [zm, nevel] + _licht(zonlicht * t, omgeving * t)
    # ballonnen, hun spiegelbeeld, en daartussen het water
    bal, spiegel = [], []
    for n, (x, z, g) in enumerate(BALLONNEN):
        x += 1.2 * math.sin(tijd * .21 + n); y = hoogte_op(x, z) + 1.9 + .8 * n % 1.3 + .25 * math.sin(tijd * .5 + 2 * n); x, z = (c.x + (v - c.x + N / 2) % N - N / 2 if q else c.z + (v - c.z + N / 2) % N - N / 2 for v, q in ((x, 1), (z, 0)))
        _, _, w = punt(x, 0, z)
        if not 1.2 < w < VER - 2 or abs((x - c.x) * k - (z - c.z) * s) > w + g: continue
        mf = (VER - w) * mk; vuur = nacht * (.8 + .2 * math.sin(tijd * 9 + 3 * n) * math.sin(tijd * 5.3 + n)); kb = helder * 255 * (1 - vuur) + np.array([255, 196, 120]) * vuur      # 's nachts brandt de vlam
        for lijst, t in ((bal, 1), (spiegel, -1)):
            hk = [(*punt(x + a * g * k / 2, t * (y + b * g), z - a * g * s / 2)[:2], w, max(0, min(255, mf)), u, v) for a, b, u, v in ((-1, 0, 0, 64), (1, 0, 64, 64), (-1, 1, 0, 0), (1, 1, 64, 0))]
            if t < 0: hk = [hk[2], hk[3], hk[0], hk[1]]
            lijst.append((w, _vlak(BALLON, 0x18000 | 6 | 3 << 4, 63 << 16 | 63, 0x424240, 4 << 12 | (t > 0) << 16 | 1 << 25 | 1 << 21 | 0xC | dith, _argb(kb if t > 0 else kb * np.array([.7, .78, .85])), hk, nevel, 0x8FB), mf))
    dichtbij, ver = min(1.2, c.y * .5), VER; wk = []
    for a, w in ((-1, dichtbij), (1, dichtbij), (-1, ver), (1, ver)):
        a *= 1.35 * w + .8; x, z = c.x + s * w + a * k, c.z + k * w - a * s; X, Y, _ = punt(x, 0, z)
        wk.append((X, Y, w, min(255, 235 * (1 - w / ver) * 1.25), (x - ox) * 24 + tijd * 5, (z - oz) * 24 + tijd * 13))
    water = _vlak(RIMPEL, 0x35, 63 << 16 | 63, 0x424240, 4 << 12 | 0xC | dith | 1 << 19 | 2 << 4 | 3 << 8, _argb(helder * helder.mean() * 255), wk)
    lijst = [q[1] for q in sorted(spiegel, key=lambda q: -q[0])] + [water] + [q[1] for q in sorted(bal, key=lambda q: -q[0])]
    uit += [2, len(lijst)] + [w for q in lijst for w in q]
    return uit + ([0] if eind else [])


def teken(ram, lijst):
    """lijst van (camera, tijd) -> beelden."""
    uit = []
    for i in range(0, len(lijst), 6):
        deel = lijst[i:i + 6]; m, tekst = tnl_demo.vemu(ram, [w for j, (c, t) in enumerate(deel) for w in opdracht(c, t, KADERS + j * B * H * 2, regels=128)], len(deel), ((KADERS, B * H * 2),))
        q = np.frombuffer(m, ">u2").reshape(-1, H, B).astype(np.uint32)
        uit += [Image.fromarray(z) for z in np.stack([(q >> 11) * 255 // 31, (q >> 5 & 63) * 255 // 63, (q & 31) * 255 // 31], -1).astype(np.uint8)]
    return uit, tekst


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("uit", nargs="?"); ap.add_argument("--beelden", type=int, default=60); ap.add_argument("--beeld", type=int, default=100)
    ap.add_argument("--tijd", type=float, help="seconden na het begin van de dag (een etmaal duurt %d s)" % DAG); ap.add_argument("--meet", action="store_true"); ap.add_argument("--geheugen", type=int, default=1, help="voor --meet: 0 = zonder wachttijd, 1 = blok-RAM, 2 = SDRAM"); a = ap.parse_args(); ram = geheugen()
    if a.uit:
        ks = [round(k * RONDE / a.beelden) for k in range(a.beelden)] if a.uit.endswith(".gif") else [a.beeld]
        beelden, tekst = teken(ram, [(rondvlucht(k), k / RONDE * DAG if len(ks) > 1 else (k / 30 if a.tijd is None else a.tijd)) for k in ks]); beelden = [q.resize((2 * B, 2 * H), Image.NEAREST) for q in beelden]
        beelden[0].save(a.uit, **(dict(save_all=True, append_images=beelden[1:], duration=60, loop=0) if len(beelden) > 1 else {}))
        print(re.search(r"status.*", tekst).group(0)); print(re.search(r"draws=.*", tekst).group(0)); print("%d beeld(en) -> %s" % (len(beelden), a.uit))
    if a.meet:
        import rtl_cmp
        rtl_cmp.bouw(); goed, t = rtl_cmp.vergelijk(belicht(ram, a.beeld / 30), start=0x100, fifo=opdracht(rondvlucht(a.beeld), a.beeld / 30), geheugen=a.geheugen, maxi=60000000); c = int(re.search(r"(\d+) cycli", t).group(1))
        print("RTL %s aan vemu: %s\n%d cycli per beeld = %.1f beelden per seconde bij 50 MHz, %.1f bij 100 MHz" % ("gelijk" if goed else "NIET gelijk", t, c, 50e6 / c, 100e6 / c)); sys.exit(not goed)


if __name__ == "__main__":
    main()
