"""Proefopzet voor microcode/water.s: willekeurige golven, lucht en rijtabel, met het verwachte beeld los van de microcode berekend."""
import os, random, struct, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(R, "tools"))
import vasm
DOEL = 0x40000
WATER = (0x08 >> 3) << 11 | (0x30 >> 2) << 5 | 0x38 >> 3
s32 = lambda v: (v & 0xFFFFFFFF) - ((v & 0x80000000) << 1)


def maak(zaad, blok, rijen=120, tijd=0x123456):
    """Geeft (geheugen, fifo, verwacht): verwacht[y][x] voor de waterrijen, en de lucht."""
    r = random.Random(zaad)
    bron = open(os.path.join(R, "microcode", "water.s")).read()
    assert bron.count("li   %232, #120") == 1
    woorden, _ = vasm.assemble(bron.replace("li   %232, #120", "li   %%232, #%d" % rijen))
    ram = bytearray(DOEL)
    for a, w in woorden.items(): ram[a:a + 4] = w.to_bytes(4, "big")
    golf = [(r.randint(-16383, 16383), r.randint(-16383, 16383)) for _ in range(128 * 128)]
    ram[0x10000:0x20000] = b"".join(struct.pack(">hh", *g) for g in golf)
    lucht = [r.randrange(65536) for _ in range(320 * 120)]
    ram[0x20000:0x20000 + 76800] = struct.pack(">38400H", *lucht)
    ram[0x34000:0x34000 + 6144] = b"\xF8\x1F" * 3072                    # ballon helemaal doorzichtig
    beeld = []
    for y in range(rijen):
        d = r.randrange(0, 200 << 16); dx = r.randrange(1, 1 << 16); x0 = r.randrange(-100 << 16, 100 << 16)
        su, sv = r.randrange(0, 60), r.randrange(0, 80); spiegel = r.randrange(-3 << 16, 125 << 16); mist = r.choice((1000, -1000, 1000))
        ram[0x1000 + 32 * y:0x1020 + 32 * y] = struct.pack(">8i", x0, dx, su, sv, d, spiegel, mist << 16, 0)
        z1, z2 = (d + tijd) >> 16 & 127, (d + (d >> 2) - tijd) >> 16 & 127
        rij = []
        for x in range(320):
            k = x >> blok
            p = x0 + k * (dx << blok); q = x0 + (x0 >> 2) + tijd + k * ((dx + (dx >> 2)) << blok)
            a, b = golf[z1 * 128 + (p >> 16 & 127)], golf[z2 * 128 + (q >> 16 & 127)]
            som = s32((a[0] + b[0] << 16) + (a[1] & 0xFFFF) + (b[1] & 0xFFFF))      # hele optelling, zoals de microcode
            hz = s32(som << 16)
            u = ((k << blok) << 16) + (som * su >> 16) + ((x - (k << blok)) << 16); v = spiegel + (hz * sv >> 16)
            u, v = min(319, max(0, u >> 16)), min(119, max(0, v >> 16))
            rij.append(lucht[v * 320 + u] if mist > 0 else WATER)
        beeld.append(rij)
    return bytes(ram), [DOEL, tijd, 0, blok], lucht, beeld
