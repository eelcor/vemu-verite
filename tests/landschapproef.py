"""Proefopzet voor microcode/landschap.s: willekeurig terrein en camera, met een controle los van de microcode.

De textuur geeft elke cel van het raster een eigen kleur. Per pixel wordt met kommagetallen uitgerekend welke driehoek vooraan hoort."""
import math, os, random, struct, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
import vasm
DOEL, GROND, PUNTEN, ACHTER = 0x100000, 0x200000, 0x10000, 0x0821
f16 = lambda v: int(math.floor(v * 65536 + .5)) & 0xFFFFFFFF
kleur = lambda i, j: 0x8000 | (i & 63) << 6 | (j & 63)


def maak(zaad, n=14, belicht=False):
    """Geeft (geheugen, fifo, camera). belicht: witte textuur en op elk punt willekeurig licht; anders vol licht. De camera kijkt over n x n punten; fifo tekent terrein en daarna het spiegelbeeld."""
    r = random.Random(zaad); ram = bytearray(0x400000); h = [[r.choice((0, 0, r.uniform(.1, 1.6))) for _ in range(64)] for _ in range(64)]
    for a, w in vasm.assemble(open(os.path.join(R, "microcode", "landschap.s")).read())[0].items(): ram[a:a + 4] = w.to_bytes(4, "big")
    for j in range(64):
        rij = b"".join(struct.pack(">H", 0xFFFF if belicht else kleur(i, j)) * 16 for i in range(64))
        for y in range(16): a = GROND + (16 * j + y) * 2048; ram[a:a + 2048] = rij
    ram[DOEL:DOEL + 153600] = struct.pack(">H", ACHTER) * 76800
    c = dict(i0=r.randrange(52, 64), j0=r.randrange(52, 64), n=n, y=r.uniform(3.3, 4.2), koers=r.uniform(-3, 3), rol=r.uniform(-.4, .4), h=h)
    s, k, sr, kr = math.sin(c["koers"]), math.cos(c["koers"]), math.sin(c["rol"]), math.cos(c["rol"]); m = (n - 1) / 2; c["x"], c["z"] = m - 7 * s, m - 7 * k
    for j in range(64): ram[0x8000 + 512 * j:0x8200 + 512 * j] = struct.pack(">128I", *(f16(v) for v in h[j] * 2))
    ram[0x28000:0x28000 + 153600] = b"\xff" * 153600          # oude Z-buffer: moet gewist worden
    dx, dz = -c["x"], -c["z"]; xr, w = dx * k - dz * s, dx * s + dz * k; f = 200
    A = lambda xr, y: [f16(f * (xr * kr - y * sr)), f16(f * (xr * sr + y * kr))]
    fifo = [1, DOEL, 3, 0x8000 + c["j0"] * 512 + c["i0"] * 4, n, n] + A(xr, c["y"]) + A(k, 0) + A(-s, 0) + [f16(w), f16(300), f16(s), 0, f16(k), 0]
    fifo += [f16((c["i0"] - 64) * 16), f16((c["j0"] - 64) * 16), f16(16), 0, 0, f16(16), f16(f * sr), f16(-f * kr)]
    c["l"] = [[r.random() for _ in range(64)] for _ in range(64)]; c["zon"], c["omg"] = ((r.uniform(60, 130), r.uniform(-60, -20), r.uniform(20, 90)), (r.uniform(20, 120), r.uniform(80, 200), r.uniform(20, 150))) if belicht else ((0,) * 3, (255,) * 3)
    for j in range(64): ram[0xD0000 + 512 * j:0xD0200 + 512 * j] = struct.pack(">128I", *(f16(v) for v in c["l"][j] * 2))
    (a, b, d), (e, g, q) = c["zon"], c["omg"]; kl = [f16(v) for v in (a, e, b, d, g, q)]
    for sp in (0, 1): fifo += [4, sp, GROND, 0x34, 1023 << 16 | 1023, 0x424260, 4 << 12 | 1 << 16 | 1 << 21 | 0xC, 0] + kl
    return bytes(ram), fifo + [0], c


def punten(c):
    """Per rasterpunt (X, Y, X gespiegeld, Y gespiegeld, w, hoogte)."""
    s, k, sr, kr = math.sin(c["koers"]), math.cos(c["koers"]), math.sin(c["rol"]), math.cos(c["rol"]); uit = []
    for j in range(c["n"]):
        for i in range(c["n"]):
            h = c["h"][(c["j0"] + j) % 64][(c["i0"] + i) % 64]; dx, dz = i - c["x"], j - c["z"]; w = dx * s + dz * k; q = []
            for t in (h, -h): a, b = 200 * (dx * k - dz * s) / w, 200 * (c["y"] - t) / w; q += [160 + a * kr - b * sr, 120 + a * sr + b * kr]
            uit.append((*q, w, h))
    return uit


def lees_punten(b, n): return [(q[0] / 65536, q[1] / 65536, q[2] / 65536, q[3] / 65536, 2**24 / (q[4] & ~0x7F), q[5] >> 6 & 1, q[4] >> 2 & 15, q[5] >> 2 & 15) for q in struct.iter_unpack(">10i", b[:40 * n * n])]


def controleer_licht(c, beeld, stap=4):
    """Kleur = omgeving + zon x licht, recht verlopend over het scherm. Geeft (gemeten pixels, grootste afwijking in stappen van 565)."""
    p, n, vlak = punten(c), c["n"], []
    for sp in (0, 1):
        for j in range(n - 1):
            for i in range(n - 1):
                a, b, d, e = (i, j), (i + 1, j), (i, j + 1), (i + 1, j + 1)
                for t in ((a, b, d), (e, d, b)):
                    q = [p[y * n + x] for x, y in t]
                    if any(v[4] < .7 for v in q) or all(v[5] == 0 for v in q): continue
                    (x0, y0), (x1, y1), (x2, y2) = [(v[2 * sp], v[2 * sp + 1]) for v in q]; o = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
                    if (o < 0) != bool(sp) and abs(o) > .01: vlak.append((x0, y0, x1, y1, x2, y2, o, [1 / v[4] for v in q], [c["l"][(c["j0"] + y) % 64][(c["i0"] + x) % 64] for x, y in t]))
    aantal = 0; ergst = 0.0
    for y in range(3, 237, stap):
        for x in range(3, 317, stap):
            raak = []
            for x0, y0, x1, y1, x2, y2, o, q, l in vlak:
                u = ((x1 - x) * (y2 - y) - (x2 - x) * (y1 - y)) / o; v = ((x2 - x) * (y0 - y) - (x0 - x) * (y2 - y)) / o; r = 1 - u - v; rand = abs(o) ** .5
                if min(u, v, r) > -.2: raak.append((u * q[0] + v * q[1] + r * q[2], min(u, v, r) > .1 and rand > 14, u * l[0] + v * l[1] + r * l[2]))
            if not raak or not max(raak)[1]: continue
            l = max(raak)[2]; k = beeld[y * 320 + x]; aantal += 1
            for z, g, s, m in zip(c["zon"], c["omg"], (11, 5, 0), (31, 63, 31)): ergst = max(ergst, abs((k >> s & m) - (g + z * l) * m / 255))
    return aantal, ergst


def maaklicht(zaad):
    """Opdracht 5 los: willekeurige hoogtes, normalen en stand van de zon. Geeft (geheugen, fifo, verwacht licht per punt)."""
    r = random.Random(zaad); ram = bytearray(0x100000); w = lambda a, v: ram.__setitem__(slice(a, a + 4), struct.pack(">I", f16(v)))
    for a, v in vasm.assemble(open(os.path.join(R, "microcode", "landschap.s")).read())[0].items(): ram[a:a + 4] = v.to_bytes(4, "big")
    h = [[r.choice((0, r.uniform(0, 2), r.uniform(0, 5))) for _ in range(64)] for _ in range(64)]; nor = [[[r.uniform(-.6, .6), r.uniform(.3, .8), r.uniform(-.6, .6)] for _ in range(64)] for _ in range(64)]
    for j in range(64):
        for i in range(64):
            for a, v in ((0x8000, h[j][i]), (0x8100, h[j][i]), (0xD8100, nor[j][i][0]), (0xE0000, nor[j][i][1]), (0xE0100, nor[j][i][2])): w(a + 512 * j + 4 * i, v)
            w(0xD8000 + 512 * j + 4 * i, 0)
    langs_x = zaad & 1; stap = 1 if zaad & 2 else -1; helling = r.uniform(-1, 1); daling = r.uniform(.15, .8); zon = [r.uniform(-.6, .6), r.uniform(.2, .8), r.uniform(-.6, .6)]; heel = math.floor(helling)
    fifo = [5, r.randrange(64), stap & 0xFFFFFFFF, 192, 2 if langs_x else 9, 9 if langs_x else 2, heel & 0xFFFFFFFF, f16(helling - heel), f16(daling)] + [f16(v) for v in zon] + [0]
    H = (lambda lijn, p: h[p & 63][lijn & 63]) if langs_x else (lambda lijn, p: h[lijn & 63][p & 63]); schaduw = {(a, b): H(a, b) for a in range(64) for b in range(64)}
    for _ in range(64):                                      # vast punt: elke lijn volgt uit de vorige aan de zonkant
        nieuw = {(a, b): max(H(a, b), schaduw[a + stap & 63, b + heel & 63] * (1 - helling + heel) + schaduw[a + stap & 63, b + heel + 1 & 63] * (helling - heel) - daling) for a, b in schaduw}
        if nieuw == schaduw: break
        schaduw = nieuw
    uit = [[0] * 64 for _ in range(64)]
    for a in range(64):
        for b in range(64):
            straal = schaduw[a + stap & 63, b + heel & 63] * (1 - helling + heel) + schaduw[a + stap & 63, b + heel + 1 & 63] * (helling - heel) - daling; i, j = (a, b) if langs_x else (b, a)
            uit[j][i] = max(0, sum(p * q for p, q in zip(nor[j][i], zon))) * max(0, min(1, (h[j][i] - straal) * 4 + 1))
    return bytes(ram), fifo, uit


def controleer(c, beeld, stap=3):
    """(goed, fout, leeg, waarvan spiegelbeeld). Pixels vlak langs een rand tellen niet mee."""
    p, n, vlak = punten(c), c["n"], []
    for sp in (0, 1):
        for j in range(n - 1):
            for i in range(n - 1):
                a, b, d, e = j * n + i, j * n + i + 1, (j + 1) * n + i, (j + 1) * n + i + 1
                for t in ((a, b, d), (e, d, b)):
                    q = [p[v] for v in t]
                    if any(v[4] < .7 for v in q) or all(v[5] == 0 for v in q): continue
                    (x0, y0), (x1, y1), (x2, y2) = [(v[2 * sp], v[2 * sp + 1]) for v in q]; o = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
                    if (o < 0) != bool(sp) and abs(o) > .01: vlak.append((x0, y0, x1, y1, x2, y2, o, [1 / v[4] for v in q], kleur(c["i0"] + i, c["j0"] + j), sp))
    def op(x, y):
        beste = (0, ACHTER, 0)
        for x0, y0, x1, y1, x2, y2, o, q, kl, sp in vlak:
            u = ((x1 - x) * (y2 - y) - (x2 - x) * (y1 - y)) / o; v = ((x2 - x) * (y0 - y) - (x0 - x) * (y2 - y)) / o
            if u >= 0 and v >= 0 and u + v <= 1: beste = max(beste, (u * q[0] + v * q[1] + (1 - u - v) * q[2], kl, sp))
        return beste[1:]
    goed = fout = leeg = spiegel = 0
    for y in range(3, 237, stap):
        for x in range(3, 317, stap):
            wil = op(x, y)
            if beeld[y * 320 + x] == wil[0]: goed += wil[0] != ACHTER; leeg += wil[0] == ACHTER; spiegel += wil[1]
            elif all(op(x + a, y + b) == wil for a, b in ((-1, 0), (1, 0), (0, -1), (0, 1))): fout += 1
    return goed, fout, leeg, spiegel
