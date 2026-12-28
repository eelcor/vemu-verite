"""Proefopzet voor microcode/tnl.s: willekeurige hoekpunten, driehoeken, matrix en licht, met een controle los van de microcode."""
import math, os, random, struct, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(R, "tools"))
import vasm
UIT, DOEL = 0x50000, 0x100000
f16 = lambda v: int(round(v * 65536)) & 0xFFFFFFFF


def eenheid(r):
    while True:
        v = [r.uniform(-1, 1) for _ in range(3)]; n = math.sqrt(sum(q * q for q in v))
        if .1 < n <= 1: return [q / n for q in v]


def maak(zaad, punten=60, hoeken=40):
    """Geeft (geheugen, fifo, verwachte hoekpunten [x y z r g b], driehoeken)."""
    r = random.Random(zaad); dot = lambda a, b: sum(x * y for x, y in zip(a, b))
    ram = bytearray(0xA0000)
    for a, w in vasm.assemble(open(os.path.join(R, "microcode", "tnl.s")).read())[0].items(): ram[a:a + 4] = w.to_bytes(4, "big")
    m0 = eenheid(r); q = eenheid(r); d = dot(m0, q); m1 = [b - d * a for a, b in zip(m0, q)]; n = math.sqrt(dot(m1, m1)); m1 = [v / n for v in m1]
    m2 = [m0[1] * m1[2] - m0[2] * m1[1], m0[2] * m1[0] - m0[0] * m1[2], m0[0] * m1[1] - m0[1] * m1[0]]
    s, tx, ty, tz, li, ha, amb, st = 280 / 16, r.uniform(-.5, .5), r.uniform(-.5, .5), r.uniform(4.6, 6), eenheid(r), eenheid(r), r.uniform(.1, .4), r.uniform(.4, 1)
    v = []
    for k in range(punten):
        p, n, c = [r.uniform(-1.2, 1.2) for _ in range(3)], eenheid(r), [r.randrange(256) for _ in range(3)]
        struct.pack_into(">8I", ram, 0x10000 + 32 * k, *map(f16, p), f16(n[2]), f16(n[0]), f16(n[1]), c[0] << 16 | c[1] << 8 | c[2], 0)
        w = dot(m2, p) + tz; i = amb + st * max(0, dot(n, li)); g = 200 * max(0, dot(n, ha)) ** 16
        v.append([160 + (280 * dot(m0, p) + 16 * tx) / w, 120 + (280 * dot(m1, p) + 16 * ty) / w, 65536 - 163840 / w] + [q * i + g for q in c])
    tri = [r.sample(range(punten), 3) for _ in range(hoeken)]
    for k, t in enumerate(tri): struct.pack_into(">4I", ram, 0x30000 + 16 * k, *(UIT + 32 * i for i in t), 0)
    fifo = [DOEL, punten, hoeken] + [f16(q) for q in (m0[0] * s, m1[0] * s, m0[1] * s, m1[1] * s, m0[2] * s, m1[2] * s, tx, ty, *m2, tz, *li, *ha, amb, st)]
    return bytes(ram), fifo, v, tri


def lees_punten(b):
    """Uitvoertabel naar [x y z r g b]; z in hele stappen van de Z-buffer."""
    return [[q[0] / 65536, q[1] / 65536, q[2] / 2048, q[3] / 65536, q[4] / 65536, q[5] / 65536] for q in struct.iter_unpack(">8i", b)]


def controleer(pt, tri, beeld, stap=2):
    """Rekent per pixel met vlakvergelijkingen uit wat er hoort te staan. Pixels vlak langs een rand of met bijna gelijke Z tellen niet mee."""
    vlak = []
    for t in tri:
        a, b, c = (pt[i] for i in t); o = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
        if o > 0: vlak.append((a, b, c, o))
    goed = fout = leeg = 0
    for y in range(1, 239, stap):
        for x in range(1, 319, stap):
            raak, twijfel = [], False
            for a, b, c, o in vlak:
                wa = ((b[0] - x) * (c[1] - y) - (c[0] - x) * (b[1] - y)) / o; wb = ((c[0] - x) * (a[1] - y) - (a[0] - x) * (c[1] - y)) / o; wc = 1 - wa - wb
                mn = min(wa, wb, wc); lang = max(abs(a[0] - b[0]) + abs(a[1] - b[1]), abs(c[0] - b[0]) + abs(c[1] - b[1]), abs(a[0] - c[0]) + abs(a[1] - c[1]))
                marge = lang / o * 1.5                               # ongeveer anderhalve pixel van een rand
                if mn > marge: raak.append([wa * a[k] + wb * b[k] + wc * c[k] for k in range(2, 6)])
                elif mn > -marge: twijfel = True
            if twijfel: continue
            raak.sort(); p = beeld[y * 320 + x]
            if not raak: leeg += 1; fout += p != 0; continue
            if len(raak) > 1 and raak[1][0] - raak[0][0] < 60: continue
            wil = [min(255, max(0, q)) for q in raak[0][1:]]; is_ = [(p >> 11) * 255 / 31, (p >> 5 & 63) * 255 / 63, (p & 31) * 255 / 31]
            ok = all(abs(q - z) < 22 for q, z in zip(wil, is_)); goed += ok; fout += not ok
    return goed, fout, leeg
