#!/usr/bin/env python3
"""koppel_demo - de Vérité rekent, de Voodoo tekent: microcode/koppel.s in vemu, met een kamer en een draaiende knoop als proef.

  python3 tools/koppel_demo.py uit.png [--stand 0..1]     het beeld, uit de registerwaarden getekend door een klein rekenmodel van de Voodoo
  python3 tools/koppel_demo.py --meet                     RTL naast vemu, en cycli per hoekpunt en per driehoek
  python3 tools/koppel_demo.py --bus bus.txt              dezelfde registerstroom als busstroom voor pc/tb_voodoo.sv, met textuur
Vereist numpy en Pillow; geen driverbestanden.
"""
import argparse, os, re, struct, subprocess, sys, tempfile
import numpy as np
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
import vasm, voodoo_demo as V
B, H = 640, 480
STROOK, KLEUR, HERHAAL, KEER, LICHT, ANDERSOM, KORT = 1, 2, 4, 8, 16, 32, 64
fl = lambda *v: [struct.unpack("<I", struct.pack("<f", x))[0] for x in v]


def ram():
    w, _ = vasm.assemble(open(os.path.join(R, "microcode", "koppel.s")).read()); r = bytearray(0x5000)
    for a, x in w.items(): r[a:a + 4] = x.to_bytes(4, "big")
    return bytes(r)


# ---- de opdrachten
EXTRA = [0]                                                   # KORT: bij elke veelhoek
def veelhoek(punten, vlag=0):
    """punten: lijsten van x y z s t, met daarachter een kleur (heel getal) of nx ny nz"""
    o = [1 | len(punten) << 8 | (vlag | EXTRA[0]) << 24]
    for p in punten: o += fl(*p[:5]) + ([p[5]] if vlag & KLEUR else fl(*p[5:8]) if vlag & LICHT else [])
    return o
def bewaar(adres, veelhoeken):
    """veelhoeken (lijst van uitkomsten van veelhoek()) in het geheugen van de Vérité zetten"""
    return [6 | len(veelhoeken) << 8, adres] + [w for v in veelhoeken for w in v]
def speel(adres): return [7, adres]
def door(paren):
    """losse registers van de Voodoo, in volgorde met de driehoeken"""
    w = [x for r, d in paren for x in (r | 1 << 24, d & 0xFFFFFFFF)]; return [2 | len(w) << 8] + w
def matrix(m): return [3] + fl(m[0][0], m[1][0], m[0][1], m[1][1], m[0][2], m[1][2], m[0][3], m[1][3], m[2][0], m[2][1], m[2][2], m[2][3])
def venster(b=B, h=H): return [4, b * 8, -h * 8 & 0xFFFFFFFF, b * 8, h * 8]
def licht(l, om, st, kleur): return [5] + fl(*l, om, st) + [kleur]


def kijk(oog, draai, hoek=90, b=B, h=H):
    """3 x 4: x', y' en w. draai = (links, omhoog) in graden; zonder draaien kijkt hij langs +y, met z omhoog."""
    a, c = np.radians(draai); f = np.tan(np.radians(hoek / 2)); vooruit = np.array([-np.sin(a) * np.cos(c), np.cos(a) * np.cos(c), np.sin(c)])
    rechts = np.array([np.cos(a), np.sin(a), 0]); op = np.cross(rechts, vooruit); m = np.array([rechts / f, op / (f * h / b), vooruit])
    return np.hstack([m, (-m @ np.array(oog, float))[:, None]])


def vemu(stroom):
    with tempfile.TemporaryDirectory() as d:
        open(d + "/r", "wb").write(ram()); open(d + "/f", "w").write("\n".join("%08x" % w for w in stroom))
        r = subprocess.run([os.path.join(R, "vemu"), "--load", d + "/r@0", "--start", "0x100", "--fifo-file", d + "/f", "--uitvoer", d + "/u", "--strict", "--max", "500000000"], capture_output=True, text=True)
        if "wacht op invoer-FIFO" not in r.stdout: sys.exit(r.stdout + r.stderr)
        return [int(x, 16) for x in open(d + "/u").read().split()], int(re.search(r"na (\d+) instructies", r.stdout)[1])


def registers(uit):
    """de stroom van de Vérité als (register, waarde)"""
    o, i = [], 0
    while i < len(uit):
        n, r = uit[i] >> 24, uit[i] & 0xFFFFFF; assert n and i + n < len(uit), "kapotte stroom bij %d" % i
        o += [(r + 4 * k, uit[i + 1 + k]) for k in range(n)]; i += 1 + n
    return o


# ---- de proef
def textuur(t, s, soort):
    """256 x 256 in 565: tegels, stenen of schubben"""
    r = ((s * 73 ^ t * 151) * 2654435761 >> 13 & 15)
    if soort == 0: k = 110 + 60 * ((s >> 6 ^ t >> 6) & 1) + r - 40 * (((s & 63) < 3) | ((t & 63) < 3)); return k, k - 10, k - 25
    if soort == 1: q = s + 32 * (t >> 5 & 1) & 63; k = np.where((q < 4) | ((t & 31) < 3), 60, 150 + r - (t & 31)); return k, k * 6 // 10, k // 2
    k = 235 - 2 * r - 90 * ((s >> 4 ^ t >> 4) & 1); return k, k, k
def rgb565(c): r, g, b = (max(0, min(255, int(x))) for x in c); return r >> 3 << 11 | g >> 2 << 5 | b >> 3
TEX = 3


def knoop(nu=96, nv=10, maat=26, dik=8):
    k = lambda t: np.stack([(2 + np.cos(3 * t)) * np.cos(2 * t), (2 + np.cos(3 * t)) * np.sin(2 * t), 1.25 * np.sin(3 * t)], -1)
    t = np.arange(nu + 1) / nu * 2 * np.pi; c = k(t); d = k(t + 1e-3) - k(t - 1e-3); d /= np.linalg.norm(d, axis=1)[:, None]
    n = k(t + 1e-3) + k(t - 1e-3) - 2 * c; n -= d * (n * d).sum(1)[:, None]; n /= np.linalg.norm(n, axis=1)[:, None]; b = np.cross(d, n); a = np.arange(nv + 1) / nv * 2 * np.pi
    nm = n[:, None] * np.cos(a)[None, :, None] + b[:, None] * np.sin(a)[None, :, None]; p = c[:, None] * maat + dik * nm
    return [[(*p[i + e, j], (i + e) / 8, j / nv, *nm[i + e, j]) for j in range(nv + 1) for e in (1, 0)] for i in range(nu)]


def kamer(x=256, z=160, vak=128):
    """vloer, plafond en vier muren in vakken; (textuur, punten), van binnen gezien tegen de klok in"""
    o = []
    for i in range(-x, x, vak):
        for j in range(-x, x, vak):
            q = [(i, j), (i + vak, j), (i + vak, j + vak), (i, j + vak)]
            o += [(0, [(a, b, 0, a / 128, b / 128) for a, b in q]), (0, [(a, b, z, a / 128, b / 128) for a, b in q[::-1]])]
        l = lambda a: [(a, 0), (a + vak, 0), (a + vak, z), (a, z)]
        o += [(1, [(a, x, c, a / 128, -c / 128) for a, c in l(i)]), (1, [(-a, -x, c, a / 128, -c / 128) for a, c in l(i)])]
        o += [(1, [(-x, a, c, a / 128, -c / 128) for a, c in l(i)]), (1, [(x, -a, c, a / 128, -c / 128) for a, c in l(i)])]
    return o


def scene(p=.1):
    """de woorden van een beeld; p loopt van 0 tot 1 rond"""
    a = 2 * np.pi * p; oog = (170 * np.sin(a), -170 * np.cos(a), 70 + 25 * np.sin(2 * a)); m = kijk(oog, (np.degrees(a) + 25 * np.sin(3 * a), -6))
    o = venster() + matrix(m); vorig = None
    for t, q in sorted(kamer(), key=lambda q: q[0]):
        if t != vorig: o += door(tex(t) + [(0x104, V.PAD_T | 1 << 26)]); vorig = t
        o += veelhoek(q, HERHAAL | KEER)
    s, c = np.sin(3 * a), np.cos(3 * a); r = np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]]) @ np.array([[1, 0, 0], [0, 0, -1], [0, 1, 0]]); mm = np.hstack([m[:, :3] @ r, (m[:, :3] @ np.array([0, 0, 80]) + m[:, 3])[:, None]])
    l = np.array([.5, -.4, .75]); l = r.T @ (l / np.linalg.norm(l))
    o += matrix(mm) + licht(l, .3, .7, 0xFFFFB040) + door(tex(2) + [(0x104, KLEURTEX)])                      # textuur maal kleur
    for q in knoop(): o += veelhoek(q, STROOK | LICHT | HERHAAL | KEER)
    return o


KLEURTEX = 1 | 1 << 2 | 1 << 10 | 1 << 13 | 1 << 26 | 1 << 27  # textuur maal kleur
MODUS = 1 | 3 << 1 | 10 << 8 | 1 << 12 | 1 << 18 | 1 << 21 | 1 << 27     # perspectief, bilineair, herhalen, 565
WBUF = V.ACHTER | 8                                          # dieptetoets op 1/w
TEXSTAP = 0x6000                                             # 192 KB per textuur: 256 x 256 met al zijn kleinere niveaus
def tex(k): return [(0x30C, k * TEXSTAP)]


def begin():
    """eenmalig, door de processor zelf: maat, plaats van de beelden, textuurinstelling"""
    return [(r, w) for r, w in V.init() if r not in (0x304, 0x30C, 0x124)] + [(0x300, MODUS), (0x304, 32 << 6), (0x30C, 0)]
def texturen():
    s, t = np.meshgrid(np.arange(256), np.arange(256))
    for k in range(TEX):
        c = [np.clip(x, 0, 255).astype(int) for x in textuur(t, s, k)]; c = c[0] >> 3 << 11 | c[1] >> 2 << 5 | c[2] >> 3; BEELDEN[k] = c
        yield (0x30C, k * TEXSTAP)
        for n in range(9):                                   # elk niveau half zo groot: het gemiddelde van vier punten
            m = 256 >> n; yield from ((0x800000 | n << 17 | y << 9 | x << 1, int(c[y, min(x + 1, m - 1)]) << 16 | int(c[y, x])) for y in range(m) for x in range(0, m, 2))
            if m > 1: v = [sum(f(c[a::2, b::2]) for a in (0, 1) for b in (0, 1)) >> 2 for f in (lambda q: q >> 11, lambda q: q >> 5 & 63, lambda q: q & 31)]; c = v[0] << 11 | v[1] << 5 | v[2]
BEELDEN = {}
def beeld(p=.1): return door([(0x110, WBUF), (0x148, 0x102040), (0x130, 0xFFFF), (0x124, 0)]) + scene(p) + door([(0x128, 1)])


def teken(d):
    """Een klein model van de Voodoo (zonder filter): kleur uit de textuur, zo nodig maal de kleur uit de hoeken, en diepte op 1/w."""
    list(texturen()); k = np.zeros((H, B, 3)) + (16, 32, 64); z = np.zeros((H, B)); s = lambda x, n: ((x & (1 << n) - 1) ^ 1 << n - 1) - (1 << n - 1); n = np.zeros((H, B), int)
    for r in d:
        ax, ay, bx, by, cx, cy = (s(r[8 + 4 * i], 16) / 16 for i in range(6))
        y0, y1, x0, x1 = max(0, int(ay)), min(H, int(cy) + 1), max(0, int(min(ax, bx, cx))), min(B, int(max(ax, bx, cx)) + 1)
        if y0 >= y1 or x0 >= x1: continue
        y, x = np.mgrid[y0:y1, x0:x1] + .5; op = lambda px, py, qx, qy: px + (qx - px) * (y - py) / ((qy - py) or 1); l = op(ax, ay, cx, cy); m = np.where(y < by, op(ax, ay, bx, by), op(bx, by, cx, cy))
        q = [(s(r[0x20 + 4 * i], 32) + s(r[0x40 + 4 * i], 32) * (x - ax) + s(r[0x60 + 4 * i], 32) * (y - ay)) if 0x20 + 4 * i in r else 0 for i in range(8)]
        v = slice(y0, y1), slice(x0, x1); w = q[7] / 2 ** 30; aan = (np.minimum(l, m) <= x) & (x < np.maximum(l, m)) & (y >= ay) & (y < cy); n[v] += aan; aan &= w > z[v]; w = np.where(aan, w, 1)
        S, T = (np.floor(q[i] / 2 ** 18 / w).astype(int) & 255 for i in (5, 6)); c = BEELDEN[r[0x30C] // TEXSTAP][T, S]; c = np.stack([(c >> 11) * 255 / 31, (c >> 5 & 63) * 255 / 63, (c & 31) * 255 / 31], -1)
        if r[0x104] == KLEURTEX: c = c * np.clip(np.stack(q[:3], -1) / 2 ** 12 / 255, 0, 1)
        k[v] = np.where(aan[..., None], c, k[v]); z[v] = np.where(aan, w, z[v])
    return k.astype(np.uint8), n


def driehoeken(regs):
    """de getekende driehoeken: alle registers op het moment van triangleCMD"""
    st, o = {}, []
    for r, w in regs:
        st[r] = w
        if r == 0x80: o.append(dict(st))
    return o


def bus(p=.1, beelden=1):
    """busstroom voor pc/tb_voodoo.sv: de registers zoals de Vérité ze aflevert"""
    u, _ = vemu([w for k in range(beelden) for w in beeld(p + .02 * k)])
    return V.pci() + ["W M %x f %x" % (V.VEN + r, w) for r, w in begin() + list(texturen()) + registers(u)] + ["S M %x 70000380 0" % V.VEN, "Z M 0 0 %x" % beelden]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("uit", nargs="?"); ap.add_argument("--stand", type=float, default=.1); ap.add_argument("--bus"); ap.add_argument("--meet", action="store_true"); ap.add_argument("--geheugen", type=int, default=1); ap.add_argument("--kort", action="store_true", help="alleen hoekpunten terug")
    a = ap.parse_args(); EXTRA[0] = KORT * a.kort; w = beeld(a.stand); u, n = vemu(w)
    if a.kort: import koppel_dos; d = driehoeken(koppel_dos.kort(u))
    else: d = driehoeken(registers(u))
    print("%d woorden naar de Vérité, %d naar de Voodoo, %d driehoeken, %d instructies" % (len(w), len(u), len(d), n))
    if a.uit:
        from PIL import Image
        k, _ = teken(d); Image.fromarray(k).save(a.uit)
    if a.bus: open(a.bus, "w").write("\n".join(bus(a.stand)) + "\n")
    if a.meet:
        import rtl_cmp
        rtl_cmp.bouw(); goed, x = rtl_cmp.vergelijk(ram(), start=0x100, fifo=w, geheugen=a.geheugen, leeg=True); c = int(re.search(r"(\d+) cycli", x)[1])
        print("RTL %s aan vemu: %s\n%d cycli per beeld, %.0f per getekende driehoek" % ("gelijk" if goed else "NIET gelijk", x, c, c / len(d))); sys.exit(not goed)


if __name__ == "__main__": main()
