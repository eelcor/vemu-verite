#!/usr/bin/env python3
"""Proefbeeld voor de Voodoo: een driehoek met textuur in perspectief, waar een gekleurde driehoek half achter zit.

  python3 tools/voodoo_demo.py model.png              het beeld dat er moet komen, uitgerekend in Python
  python3 tools/voodoo_demo.py --bus bus.txt          dezelfde opdrachten als busstroom voor pc/tb_voodoo.sv
  python3 tools/voodoo_demo.py --tabel voodoo.inc     en als tabel voor pc/voodoo_demo.asm

Een opdracht is (register, waarde); registers en getalformaten staan in REGISTER_MAP.md van zSST (SST-1-specificatie, hoofdstuk 5) [B].
"""
import struct, sys
B, H, VEN, TEGELS = 640, 480, 0xE2000000, 10
MAAT = 150                                                   # een beeld in stukken van 4 KB: 640 x 480 x 2
N = 64                                                       # de textuur is 64 x 64 (LOD 2)
VELDEN = "R G B Z A S T W".split()


def textuur(s, t):
    """565: een schaakbord met verloop en een lichte rand, zodat spiegelen of draaien opvalt."""
    if s in (0, N - 1) or t in (0, N - 1): return 0xFFFF
    return (s // 2 << 11 | 8 << 5 | t // 2) if (s // 8 + t // 8) & 1 else (t // 2 << 11 | s << 5 | 4)


def init():
    return [(0x210, 1), (0x214, TEGELS << 4), (0x218, MAAT << 11), (0x20C, H << 16 | B - 1),      # VGA los, regels van 640 punten, plaats van beeld 2, maat
            (0x118, B), (0x11C, H), (0x10C, 0), (0x108, 0), (0x110, 1 | 7 << 5 | 1 << 9 | 1 << 10 | 1 << 14),   # knippen, geen menging of mist, naar het achterste beeld
            (0x148, 0x00102040), (0x130, 0xFFFF), (0x124, 0),                                     # wissen
            (0x304, 8 | 8 << 6), (0x30C, 0)]                                                      # alleen LOD 2, vanaf 0


def driehoek(p):
    """p: drie hoeken (x, y, {R G B Z A in heel getal, S T W}), van boven naar onder. Geeft de registers plus de vlakken (start, per x, per y)."""
    (ax, ay, a), (bx, by, b), (cx, cy, c) = p
    opp = (ax - bx) * (by - cy) - (bx - cx) * (ay - by)
    schaal = {**dict.fromkeys("RGBZA", 1 << 12), "S": 1 << 18, "T": 1 << 18, "W": 1 << 30}
    r = [(0x08 + 4 * i, int(v * 16) & 0xFFFF) for i, v in enumerate((ax, ay, bx, by, cx, cy))]; vlak = {}
    for i, k in enumerate(VELDEN):
        A, Bk, C = a[k], b[k], c[k]
        dx = ((A - Bk) * (by - cy) - (Bk - C) * (ay - by)) / opp
        dy = ((ax - bx) * (Bk - C) - (bx - cx) * (A - Bk)) / opp
        v = [round(q * schaal[k]) for q in (A, dx, dy)]; vlak[k] = v
        r += [(o + 4 * i, q & 0xFFFFFFFF) for o, q in zip((0x20, 0x40, 0x60), v)]
    return r + [(0x80, 0x80000000 if opp < 0 else 0)], vlak


def hoek(x, y, kleur=(0, 0, 0), z=0, w=1.0, st=(0, 0)):
    return x, y, dict(R=kleur[0], G=kleur[1], B=kleur[2], A=255, Z=z, W=1 / w, S=st[0] / w, T=st[1] / w)


# rechtsboven dichtbij, linksonder veraf: in perspectief lopen de vakken samen
MET = [hoek(420, 40, z=20000, w=1.0, st=(255, 0)), hoek(60, 200, z=20000, w=3.0, st=(0, 0)), hoek(500, 440, z=20000, w=1.6, st=(255, 255))]
KLEUR = [hoek(180, 30, (250, 20, 20), 10000), hoek(600, 180, (20, 250, 20), 30000), hoek(130, 420, (20, 20, 250), 30000)]
ACHTER = 1 | 1 << 4 | 1 << 5 | 1 << 9 | 1 << 10 | 1 << 14    # dieptetoets kleiner
PAD_T, PAD_K = 1 | 1 << 2 | 1 << 27, 0                       # kleur uit de textuur, kleur uit de hoeken
MODUS = 1 | 1 << 6 | 1 << 7 | 10 << 8 | 1 << 12 | 1 << 18 | 1 << 21 | 1 << 27   # perspectief, vastzetten aan de rand, 565, ongefilterd


def scene():
    """Alle opdrachten; ('tex', regels) staat waar de textuur geladen moet worden."""
    o = init() + [(0x300, MODUS), ("tex", None), (0x110, ACHTER), (0x104, PAD_T)] + driehoek(MET)[0] + [(0x104, PAD_K)] + driehoek(KLEUR)[0]
    return o + [(0x128, 1)]                                  # wissel bij de terugslag


def texturen():
    return [(0x800000 | 2 << 17 | t << 9 | s << 1, textuur(s + 1, t) << 16 | textuur(s, t)) for t in range(N) for s in range(0, N, 2)]


def teken(p, met):
    """Rekent een driehoek na: {(x, y): (kleur, z, zeker)}. Een punt telt in zijn midden, zoals zSST het doet [B]. Zeker is onwaar bij de rand en als de textuurplaats vlak bij een vakgrens ligt."""
    vl = driehoek(p)[1]; (ax, ay, _), (bx, by, _), (cx, cy, _) = p; uit = {}
    xop = lambda y, x0, y0, x1, y1: x0 + (x1 - x0) * (y - y0) / (y1 - y0)
    for y in range(ay, cy):
        h = y + .5; l = xop(h, ax, ay, cx, cy); m = xop(h, ax, ay, bx, by) if y < by else xop(h, bx, by, cx, cy); l, m = sorted((l, m))
        for x in range(int(l) - 1, int(m) + 2):
            binnen = l <= x + .5 < m; ruim = l + 1 < x + .5 < m - 1 and ay < y < cy - 1
            v = {k: q[0] + ((2 * (x - ax) + 1) * 8 * q[1] + (2 * (y - ay) + 1) * 8 * q[2] >> 4) for k, q in vl.items()}
            if met:
                s, t = (v[k] / 2 ** 18 / (v["W"] / 2 ** 30) / 4 for k in "ST")
                q = [min(N - 1, max(0, int(g // 1))) for g in (s, t)]; kleur = textuur(*q)
                ruim = ruim and all(.05 < g % 1 < .95 or g < -.05 or g > N for g in (s, t))
            else:
                g = [min(255, max(0, v[k] >> 12)) for k in "RGB"]; kleur = g[0] >> 3 << 11 | g[1] >> 2 << 5 | g[2] >> 3
            if binnen or ruim: uit[x, y] = kleur, min(65535, max(0, v["Z"] >> 12)), ruim
            else: uit.setdefault((x, y), (None, 0, False))
    return uit


def model():
    """(kleuren, zeker) van het hele beeld."""
    k = [0x0000 | 0x10 >> 3 << 11 | 0x20 >> 2 << 5 | 0x40 >> 3] * (B * H); z = [65535] * (B * H); zeker = [True] * (B * H)
    for p, met in ((MET, 1), (KLEUR, 0)):
        for (x, y), (c, d, ok) in teken(p, met).items():
            i = y * B + x
            if not ok: zeker[i] = False
            if c is not None and d < z[i]: k[i], z[i] = c, d
    return k, zeker


def png(k, naam):
    from PIL import Image
    Image.frombytes("RGB", (B, H), b"".join(bytes(((c >> 11) * 255 // 31, (c >> 5 & 63) * 255 // 63, (c & 31) * 255 // 31)) for c in k)).save(naam)


def pci(slot=10):
    c = lambda r, d: ["W I cf8 f %x" % (1 << 31 | slot << 11 | r), "W I cfc f %x" % d]
    return c(0x10, VEN) + c(4, 2) + c(0x40, 1)


def bus():
    o = pci()
    for r, w in scene():
        o += ["W M %x f %x" % (VEN + a, d) for a, d in texturen()] if r == "tex" else ["W M %x f %x" % (VEN + r, w)]
    return o + ["S M %x 70000380 0" % VEN, "Z M 0 0 1"]


PUNTEN = [(x * 2, y) for y in range(5, H, 37) for x in range(3, B // 2, 23)]


def lezen():
    """Punten van het zichtbare beeld teruglezen via het beeldvenster (4 MB verder, regels van 2 KB): eerst met keuze "voorste", dan met "achterste"."""
    return [o for keus in (0, 1 << 6) for o in ["W M %x f %x" % (VEN + 0x114, keus)] + ["R M %x f 0" % (VEN + 0x400000 + y * 2048 + x * 2) for x, y in PUNTEN]]


def tabel(naam):
    o = [(r, w) for r, w in scene() if r != "tex"]; k = [r for r, _ in scene()].index("tex")
    open(naam, "w").write("; gemaakt door tools/voodoo_demo.py: register, waarde\nvoor equ %d\nna equ %d\ntabel:\n" % (k, len(o) - k) + "".join("\tdd 0x%x, 0x%x\n" % x for x in o))


def main():
    a = sys.argv[1:]
    if a[:1] == ["--bus"]: open(a[1], "w").write("\n".join(bus()) + "\n")
    elif a[:1] == ["--tabel"]: tabel(a[1])
    else: png(model()[0], a[0] if a else "voodoo.png")


if __name__ == "__main__": main()
