#!/usr/bin/env python3
"""Vergelijkt de RTL van de RISC-kern met de emulator: alle testprogramma's en willekeurige programma's.

Gebruik: rtl_tests.py                 alles, in delen naast elkaar (draait zonder driverbestanden)
         rtl_tests.py zaad aantal     alleen willekeurige programma's
         rtl_tests.py vul zaad aantal alleen willekeurige vullingen
         rtl_tests.py draw zaad aantal alleen willekeurige parallelle draws
         rtl_tests.py cache zaad aantal alleen loads, stores en vooruit ophalen
         rtl_tests.py tri zaad aantal alleen willekeurige driehoeken, lijnen, spans en dots
         rtl_tests.py kleur zaad aantal alleen willekeurige draw1-draw5 door de kleurpijplijn
De willekeurige programma's gebruiken bewust telkens dezelfde paar registers, zodat bypass en wachten vaak nodig zijn.
"""
import os, random, struct, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
H = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(H)
sys.path.insert(0, os.path.join(R, "tools"))
import landschapproef, rtl_cmp, tnlproef, waterproef

BASIS = {246: 0x8000, 247: 0x8800, 248: 0x9000, 249: 0x9800, 250: 0x40000000, 251: 9}   # blijven staan
ALU2 = [o for o in range(0x52, 0x5F) if o != 0x5B]


def programma(zaad, n=1500):
    r = random.Random(zaad)
    schaduw = r.random() < .3                          # drawctl = 0xB: schaduwregisters aan, geen draw-opdrachten
    met_fifo = r.random() < .6                         # met FIFO geen Flag lezen: FIFOInRdy hangt van het moment af
    warm = [r.randrange(128, 240) for _ in range(5)]
    ws = [0x7628000B if schaduw else 0x76280000 | r.choice([0, 0x4000, 0x0120, 0x1235])]
    ws += [0x4E00000E, 0x4E00000F]                     # scissor 0 x 0: draw-opdrachten schrijven geen geheugen
    for q in range(128, 246):
        ws += [0x77000000 | q << 16 | r.choice([0, 1, 0xFFFF, 0x7FFF, 0x8000, r.getrandbits(16)]), q << 16 | q << 8 | r.getrandbits(8)]
    for q, v in BASIS.items():
        ws += [0x77000000 | q << 16 | v >> 16, 0x76000000 | 251 << 16 | (v & 0xFFFF), 0x15000000 | q << 16 | q << 8 | 251]
    fin = []

    def bron(paar=False):
        k = r.random()
        if k < .60: i = r.choice(warm)
        elif k < .72: i = r.randrange(128, 256)
        elif k < .84: i = r.randrange(64, 112 if not paar else 110)
        elif k < .92: i = r.randrange(0, 32)
        elif k < .96 and met_fifo: i = r.choice([32, 33, 40, 41])
        else: i = r.choice([34, 35, 36, 38, 46, 47, 56, 57] + ([] if met_fifo else [37]))
        if paar:
            i &= ~1
            if i in (36, 38, 46) or (i == 36 and met_fifo): i = 34
        return i

    def doel(paar=False):
        k = r.random()
        if k < .75: i = r.choice(warm)
        elif k < .87: i = r.randrange(128, 246)
        elif k < .97: i = 64 + 16 * r.randrange(4) + r.randrange(6)
        elif not paar: i = r.choice([35, 35, 33, 37, 47, 0])
        else: i = 0
        return i & ~1 if paar else i

    def gewoon():
        k = r.random(); op = None
        if k < .16: return r.randrange(16) << 24 | doel() << 16 | bron() << 8 | r.getrandbits(8)
        if k < .34: return (0x10 + r.randrange(16)) << 24 | doel() << 16 | bron() << 8 | bron()
        if k < .44: return (0x20 + r.randrange(15)) << 24 | doel(1) << 16 | bron(1) << 8 | bron(1)
        if k < .50: return (0x30 + r.randrange(15)) << 24 | doel(1) << 16 | bron(1) << 8 | bron()
        if k < .56: return r.randrange(0x40, 0x4E) << 24 | doel() << 16 | bron() << 8 | r.getrandbits(8)
        if k < .64: return r.choice(ALU2) << 24 | doel() << 16 | bron() << 8 | bron()
        if k < .67: return r.choice([0x42, 0x53]) << 24 | doel() << 16 | bron() << 8 | r.randrange(32)
        if k < .69: return 0x7623 << 16 | r.getrandbits(16)                       # Seg opnieuw zetten
        if k < .72: return r.randrange(0xC0, 0xC4) << 24 | doel(1) << 16 | bron()
        if k < .74:
            g = lambda: r.choice([r.choice(warm), r.randrange(128, 256), r.randrange(64, 128)])
            return 0xC4 << 24 | g() << 16 | g() << 8 | g()
        if k < .75: return 0x6B << 24 | doel() << 16                               # getpc
        if k < .83:
            op = r.choice([0x70, 0x71, 0x72, 0x73, 0x74, 0x75])
            return op << 24 | doel(op >= 0x74) << 16 | r.randrange(128) << 8 | r.choice([246, 247, 248, 249])
        if k < .91:
            op = r.choice([0x78, 0x79, 0x7A, 0x7C, 0x7D, 0x7E, 0x7F]); o = r.randrange(128)
            if op >= 0x7E: o &= ~1                                                # op 16 bytes uitgelijnd [S]
            return op << 24 | o << 16 | bron(op == 0x7C) << 8 | r.choice([246, 247, 248, 249])
        if k < .93: return r.choice([0x4F, 0x5F]) << 24 | bron() << 8 | r.choice([0, 1, 12, 14])   # spr 0, 1 en 12-14
        if schaduw: return 0
        if k < .95: return r.randrange(0xD0, 0xD8) << 24 | doel() << 16 | bron() << 8 | bron()
        if k < .965: return r.randrange(0xD8, 0xE0) << 24 | doel(1) << 16 | bron(1) << 8 | bron(1)
        if k < .985:
            g = lambda: r.randrange(64, 115) * 2
            d = g(); g = lambda: r.choice([d] + [q for q in range(128, 240, 2) if abs(q - d) >= 10])   # doel = bron of los ervan
            return r.choice([0xE0, 0xE1, 0xE4, 0xE5, 0xF0, 0xF1, 0xF2, 0xF3, 0xF8, 0xF9, 0xFA, 0xFB, 0xFC, 0xFD]) << 24 | d << 16 | g() << 8 | g()
        if k < .99: return 0xFE << 24 | doel(1) << 16 | r.randrange(64, 128) * 2 << 8 | r.randrange(64, 128) * 2
        return r.choice([0xE8, 0xE9, 0xEA, 0xEC] + [0xE7, 0xEB, 0xEF] * met_fifo) << 24 | doel() << 16 | 250 << 8 | bron()

    def mag(w):                                                                   # [A] ongedefinieerd: ophalen en kijken tegelijk
        op, a, b = w >> 24, w >> 8 & 255, w & 255
        return not ((0x10 <= op < 0x40 or 0x50 <= op < 0x60 or op >= 0xD0) and {a, b} & {32, 33} and {a, b} & {40, 41})

    zomaar = gewoon
    def gewoon():
        while True:
            w = zomaar()
            if mag(w): return w

    def koppel():
        """Een speciaal register veranderen en het (bijna) meteen weer lezen, of de FIFO achter elkaar leeglezen."""
        g = lambda: r.choice(warm)
        k = r.randrange(7); tussen = [0] * r.choice([0, 0, 0, 1, 2])
        lees = lambda i: [0x10000000 | g() << 16 | i << 8 | g()]
        if k < 2: return [r.choice([0x1E, 0x2E, 0x3E]) << 24 | g() << 8 & 0xFE00 | g() & 0xFE] + tussen + lees(r.choice([38, 46]))
        if k == 2: return [0xC4 << 24 | g() << 16 | g() << 8 | g()] + tussen + lees(r.choice([35, 38, 46]))
        if k == 3: return [0x102F0000 | g() << 8 | g()] + tussen + lees(47)
        if k == 4: return [0x42 << 24 | g() << 16 | g() << 8 | r.randrange(32)] + tussen + lees(r.choice([34, 35, 36]))
        if k == 5 and not met_fifo: return [0x10250000 | g() << 8 | g()] + tussen + lees(37)
        return [0x10000000 | g() << 16 | 33 << 8 | r.choice([33, g()]) for _ in range(r.randrange(4, 14))] if met_fifo else [0]

    while len(ws) < n:
        a = 0x100 + 4 * len(ws); k = r.random()
        if k < .80: ws.append(gewoon()); continue
        if k < .86: ws += koppel(); continue
        s = r.randrange(1, 7)                                                     # vooruit, voorbij het vertragingsslot
        if k < .95: ws.append(r.randrange(0x60, 0x66) << 24 | s << 8 | r.choice([r.choice(warm), bron()]))
        elif k < .97: ws.append(r.choice([0x68, 0x6A]) << 24 | s)
        elif k < .98: ws.append(r.choice([0x6C, 0x6E]) << 24 | (a + 4 + 4 * s) >> 2)
        else:
            q = r.choice(warm); ws += [0x76000000 | q << 16 | (a + 8 + 4 * s)] + [0x6F000000 | r.choice(warm) << 16 | q]
        ws.append(gewoon())
        ws += [gewoon() for _ in range(s)]
    if r.random() < .5:                                # uitvoer-FIFO laten vollopen, soms met FIFOOutForce
        ws += [0x77F00000 | r.choice([0, 0x4000]), 0x1025F000] + [0x10210000 | r.choice(warm) << 8] * 12
    ws += [0, 0x6D000000 | zaad & 0xFF]
    ram = bytearray(0xA800)
    for k, w in enumerate(ws): ram[0x100 + 4 * k:0x104 + 4 * k] = struct.pack(">I", w)
    ram[0x8000:0xA800] = r.randbytes(0x2800)
    return bytes(ram), [r.getrandbits(32) for _ in range(r.choice([3000, r.randrange(20, 90)]))] if met_fifo else []


def vulprogramma(zaad, blokken=45):
    """Alle opdrachten van de Fill Engine, met parameters die veranderen terwijl een vorige vulling nog loopt."""
    r = random.Random(zaad)
    ws = [0x76280000, 0x4E00000E, 0x4E00000F]
    met_fifo = r.random() < .7
    wachtkans = r.choice([0, .1, .4, .9])                                          # zelden wachten laat de wachtrij vollopen

    def zet(q, v):
        if v >> 16 == 0: return [0x76000000 | q << 16 | v]
        return [0x77000000 | q << 16 | v >> 16, 0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251]

    def masker():
        k = r.random()
        if k < .5: return 0xFFFFFFFF
        if k < .75: return sum(r.choice([0, 0xFF]) << 8 * j for j in range(4))
        return r.choice([r.getrandbits(32), 0x00FFF000, 0x7FFF7FFF, 0])
    for q in range(144, 246): ws += zet(q, r.getrandbits(32))
    for q in range(128, 144): ws += zet(q, r.getrandbits(32))
    ws += zet(128, 1) + zet(246, 0x8000) + zet(247, 0x10000) + zet(248, 0x9000)
    bpp = 1
    for _ in range(blokken):
        if r.random() < .5:
            bpp = r.choice([1, 2, 4]); ws += zet(128, r.getrandbits(24) << 8 | r.choice([0, 0x80]) | r.getrandbits(4) << 3 | bpp)
        if r.random() < .3: ws += zet(129, masker())
        if r.random() < .4: ws += zet(130, r.choice([r.getrandbits(32), 0x12345678, 0x12345678 >> 8]))
        if r.random() < .4: ws += zet(131, r.getrandbits(r.choice([3, 6, 32])))
        for _ in range(r.randrange(4)):                                            # patroon: los, als paar of uit het geheugen
            q = r.randrange(136, 144)
            ws.append(r.choice([0x10000000 | q << 16 | r.randrange(144, 246) << 8, 0x20000000 | (q & ~1) << 16 | r.randrange(72, 122) << 9,
                                0x74000000 | (q & ~1) << 16 | r.randrange(256) << 8 | 246, 0x75000000 | (q & ~3) << 16 | r.randrange(127) << 9 | 246]))
        n = r.choice([0, 1, 2, 3, r.randrange(1, 40), r.randrange(1, 40), r.randrange(1, 300)])
        if r.random() < .02: n = r.choice([1984, 5000])
        adr, stap = 0x10000 + r.randrange(0x3000) // bpp * bpp, r.choice([0, 0x100, 64, n * bpp & 0xFFFF])
        rij = [r.choice([176] * 12 + [180, r.choice([129, 130, 131, 136, 137])]) for _ in range(r.choice([1, 1, 2, 5]))]
        laatste = adr + stap * sum(d == 176 for d in rij[:-1]) + max(n - 1, 0) * bpp & ~7      # laatste woord van de laatste vulling
        ws += zet(176, adr) + zet(177, n) + zet(178, stap) + zet(249, laatste) + [0] * r.choice([0, 0, 40])
        for d in rij:                                    # geketend, zoals de microcode
            op = r.choice([0xE8, 0xE9, 0xEA, 0xEA, 0xEC, 0xED, 0xEE] + [0xE7, 0xEB, 0xEF] * 2 * met_fifo)
            ws.append(op << 24 | d << 16 | 176 << 8 | 178)                         # [A] doel soms onder de parameters
            if met_fifo and r.random() < .3:                                       # de kern wil ook een woord uit de FIFO
                ws.append(0x10000000 | r.randrange(180, 246) << 16 | r.choice([33, 41]) << 8)
            for _ in range(r.choice([0, 0, 1, 4])):                                # ondertussen rekenen, laden en opslaan
                ws.append(r.choice([0x10000000 | r.randrange(180, 246) << 16 | r.randrange(180, 246) << 8 | r.randrange(180, 246),
                                    0x74000000 | r.randrange(90, 122) << 17 | r.randrange(256) << 8 | 246,
                                    0x7C000000 | r.randrange(256) << 16 | r.randrange(90, 122) << 9 | 248]))
        if r.random() < wachtkans:                                                        # wachten op PixelBusy, dan de vulling teruglezen
            ws += [0x04B32502, 0x61000000 | (-2 & 0xFFFF) << 8 | 179, 0x74F400F9, 0x7C00F4F8]
            for _ in range(2):
                q = r.randrange(90, 122)
                ws += [0x74000000 | q << 17 | r.randrange(256) << 8 | 247, 0x7C000000 | r.randrange(256) << 16 | q << 9 | 248]
    ws += [0, 0x6D000000 | zaad & 0xFF]
    ram = bytearray(0x20000)
    for k, w in enumerate(ws): ram[0x100 + 4 * k:0x104 + 4 * k] = struct.pack(">I", w)
    assert 0x100 + 4 * len(ws) < 0x8000
    ram[0x8000:0x20000] = r.randbytes(0x18000)
    fifo = []
    if met_fifo:                                                                   # vaak chroma-key raken; soms droogt de stroom op
        fifo = [r.choice([r.getrandbits(32), 0x12345678, 0x56785678, 0x78563478]) for _ in range(r.choice([12000, 12000, r.randrange(400)]))]
    return bytes(ram), fifo


def drawprogramma(zaad, blokken=34):
    """Parallelle draws met alle ROP's, patronen, chroma-key, maskers en formaten, afgewisseld met vullingen en teruglezen."""
    r = random.Random(zaad)
    ws = [0x76280000]

    def zet(q, v):
        if v >> 16 == 0: return [0x76000000 | q << 16 | v]
        return [0x77000000 | q << 16 | v >> 16, 0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251]

    def spr(n, v):
        if v >> 16 == 0: return [0x4E000000 | v << 8 | n]
        k = r.randrange(2); q = r.randrange(200, 230)
        return zet(q, v) + ([0x4F000000 | q << 8 | n] if k else [0x76FC0000 | n, 0x5F000000 | q << 8 | 252])

    def masker():
        k = r.random()
        if k < .5: return 0xFFFFFFFF
        if k < .75: return sum(r.choice([0, 0xFF]) << 8 * j for j in range(4))
        return r.choice([r.getrandbits(32), 0x00FFF000, 0x7FFF7FFF, 0])
    for q in range(128, 246): ws += zet(q, r.getrandbits(32))
    ws += zet(128, 1) + zet(129, 0xFFFFFFFF) + zet(176, 0x12000) + zet(177, 9)
    ws += zet(246, 0x8000) + zet(247, 0xFFE00800) + zet(248, 0x9000) + zet(249, 0x10000)
    fmt, bpp, stride, sstride = 4, 2, 256, 256
    ws += spr(14, 0x7FF) + spr(15, 0x7FF) + spr(6, 4) + spr(3, 0x0101) + spr(4, 0x10000)
    basis = 0x10000
    for _ in range(blokken):
        if r.random() < .3:
            fmt, bpp = r.choice([(1, 1), (2, 1), (4, 2), (5, 2), (6, 2), (12, 4), (12, 4)]); ws += spr(6, fmt)
        if r.random() < .3:                                                        # regelbreedten 256 tot 832 [S] tabel 4.3b
            sv, stride = r.choice([(0x01, 256), (0x11, 272), (0x02, 512), (0x04 | 0x40, 132), (0x05, 768), (0x36, 640)]); ws += spr(59, sv << 8)
        if r.random() < .3:
            sv, sstride = r.choice([(0x01, 256), (0x11, 272), (0x02, 512), (0x04, 4), (0x34, 68), (0x00, 0), (0x46, 704)]); ws += spr(58, sv)
        if r.random() < .3: basis = 0x10000 + 4 * r.randrange(0x400); ws += spr(4, basis)          # op woorden uitgelijnd [S]
        if r.random() < .5: ws += spr(r.choice([5, 64]), r.choice([12, 12, r.randrange(16)]))
        if r.random() < .25: ws += spr(7, masker())
        if r.random() < .4: ws += spr(r.choice([19, 27]), r.getrandbits(32))
        if r.random() < .2: ws += spr(20, r.getrandbits(32))
        if r.random() < .3: ws += spr(14, r.choice([0x7FF, r.randrange(60) << 16 | r.randrange(20, 140), 0xFFF, 0x7000FFF]))
        if r.random() < .2: ws += spr(15, r.choice([0x7FF, r.randrange(20) << 16 | r.randrange(10, 60)]))
        pat = r.random() < .3
        if pat:
            breed = r.randrange(8 // bpp, 33)                                      # minstens 8 bytes [S] 4.7
            ws += spr(12, 0x10000 | r.choice([0, 0x20000]) | breed - 1)
            ws += spr(8, r.getrandbits(32)) if r.random() < .5 else spr(10, 0x8000 + r.randrange(0x7F0))
            if r.random() < .5: ws += spr(13, r.randrange(32))
        else: ws += spr(12, 0)
        bron = r.random() < .5
        sleutel = bron and r.random() < .4
        ws += spr(1, 0x10 * bron | 0x800 * sleutel)
        if sleutel:                                                                # de sleutel ligt vaak in de brondata
            ws += spr(23, r.choice([0x12345678, 0x56785678, 0x78787878, 0x56125678, 0x56125678, 0x12785678])) + spr(26, r.choice([0xFFFFFFFF, 0xFFFFFFFF, 0xF0F0F0F0, 0x0000FFFF, 0]))
        links = r.random() < .4 and not pat
        ws += zet(181, 0x80000000 if links else 0) + zet(180, 0x80000000 if links else 0) + zet(178, 0) + zet(179, 0)
        for _ in range(r.choice([1, 1, 2, 4])):
            n = r.choice([0, 1, 2, 3, r.randrange(1, 40), r.randrange(1, 40), r.randrange(1, 130)])
            x = r.choice([r.randrange(120), r.randrange(120), r.randrange(-20, 10), r.randrange(120), r.randrange(2000, 2060)]); y = r.choice([r.randrange(40), r.randrange(40), -1, 60])
            # bron: los van het doel, of (op dezelfde regel) schuivend in de goede richting [A]
            u, v = r.randrange(200), r.randrange(0, 24)
            ws += zet(182, (x & 0xFFFF) << 16) + zet(183, (y & 0xFFFF) << 16)
            ws.append(0xD8000000 | 182 << 16 | 182 << 8 | 180)                      # step xy, richting uit S1
            ws += zet(184, (u & 0xFFFF) << 16) + zet(185, (v & 0xFFFF) << 16)
            ws += [0xD3000000 | 187 << 16 | 185 << 8 | 179, 0xD2000000 | 187 << 16 | 185 << 8 | 179]   # step u, step v
            ws += zet(186, n << 16) + [0xD7000000 | 187 << 16 | 186 << 8 | 178]     # step cnt
            op = r.choice([0xE0, 0xE1, 0xE1, 0xE4, 0xE5, 0xE5]); keer = r.choice([1, 1, 3]) if op != 0xE1 else 1
            paar, srcb = 188, 0x30000 + r.randrange(0x100)
            if bron and r.random() < .4:                                            # kopie binnen het doel
                d = (v - y) * stride + (u - x) * bpp; ver = lambda e: abs(e) > n * bpp + 32
                if sstride == stride and (keer == 1 and (d >= 0 if not links else d <= 0) or all(ver(d - k * stride) and ver(d - k * 4) for k in range(3))):
                    srcb = basis
            ws += spr(0, srcb)
            ws += zet(188, r.getrandbits(32)) + zet(189, (y if op & 4 else u) << 16 & 0xFFFFFFFF) + zet(178, 0) + zet(179, 0x10000 if op & 4 else 0)
            ws += [op << 24 | paar << 16 | paar << 8 | 178] * keer
            if r.random() < .2: ws.append(0xE8000000 | 190 << 16 | 176 << 8 | 178)  # vulling er direct achteraan
        if r.random() < .15:                                                        # XOR steeds op hetzelfde woord: lezen mag de vorige schrijfactie niet inhalen
            ws += spr(12, 0) + spr(5, 6) + spr(1, 0) + spr(7, 0xFFFFFFFF) + spr(14, 0x7FF) + spr(15, 0x7FF)
            ws += zet(180, 0) + zet(182, r.randrange(4) << 16) + zet(183, 7 << 16) + zet(186, 1 << 16) + zet(188, r.getrandbits(32)) + zet(189, 0) + zet(178, 0)
            ws += [0xD8000000 | 182 << 16 | 182 << 8 | 180, 0xD7000000 | 187 << 16 | 186 << 8 | 178, 0xE1000000 | 188 << 16 | 188 << 8 | 178] * 12
        if r.random() < .25:                                                        # kopieerketen: elke draw leest het woord dat de vorige net schreef
            fmt, bpp, stride, sstride, basis = 4, 2, 256, 256, basis & ~7
            ws += spr(4, basis) + spr(6, 4) + spr(3, 0x0101) + spr(12, 0) + spr(5, 12) + spr(1, 0x10) + spr(7, 0xFFFFFFFF) + spr(14, 0x7FF) + spr(15, 0x7FF)
            ws += zet(180, 0) + zet(183, 7 << 16) + zet(185, 7 << 16) + zet(186, 6 << 16) + zet(178, 0) + zet(179, 0)
            for k in range(12): ws += zet(200 + 2 * k, 2 + 8 * k << 16) + zet(201 + 2 * k, 8 * k + 4 << 16)   # x, u: 6 pixels over twee woorden
            ws += spr(0, basis - 16) + zet(182, 0) + zet(176, basis + 7 * 256) + [0xD8000000 | 182 << 16 | 182 << 8 | 180, 0xD3000000 | 187 << 16 | 185 << 8 | 179]
            los = r.random() < .5                                                   # soms na elke draw wachten op PixelBusy en meteen het woord lezen
            for k in range(12):
                ws += [0xD0000000 | 187 << 16 | 200 + 2 * k << 8 | 180, 0xD7000000 | 187 << 16 | 186 << 8 | 178, 0xE1000000 | 188 << 16 | 200 + 2 * k << 8 | 178]
                if los: ws += [0x04B32502, 0x61000000 | (-2 & 0xFFFF) << 8 | 179, 0x74000000 | 224 << 16 | 2 * k + 1 << 8 | 176] + zet(179, 0)
        if r.random() < .15:                                                        # sleutel waarvan maar één helft bij de pixel past
            ws += spr(6, 4) + spr(12, 0) + spr(5, 12) + spr(1, 0x810) + spr(23, r.choice([0x56125678, 0x12785678])) + spr(26, 0xFFFFFFFF) + spr(0, 0x30000 + 4 * r.randrange(64))
            ws += zet(180, 0) + zet(182, 0) + zet(183, 5 << 16) + zet(186, 24 << 16) + zet(188, 0) + zet(189, 0) + zet(178, 0)
            ws += [0xD8000000 | 182 << 16 | 182 << 8 | 180, 0xD7000000 | 187 << 16 | 186 << 8 | 178, 0xE1000000 | 188 << 16 | 188 << 8 | 178] + spr(6, fmt)
        if r.random() < .3:                                                         # kleur via step, ook buiten 0..255
            for op in r.sample([0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xDA, 0xDB, 0xDC, 0xDD, 0xDE], 3):
                a = r.randrange(200, 230) & ~1; b = r.randrange(200, 230) & ~1
                ws += zet(a, r.choice([r.getrandbits(32), r.randrange(0x200) << 16])) + [op << 24 | 188 << 16 | (a | (op < 0xD8 and op != 0xD2 and op != 0xD3 and r.randrange(2))) << 8 | b]
        if r.random() < .5:                                                         # vlak na elkaar op dezelfde regel, zonder te wachten
            n, y = r.choice([r.randrange(1, 9), r.randrange(20, 120)]), r.randrange(30); rij = basis + y * stride
            ws += spr(12, 0) + spr(1, 0) + spr(14, 0x7FF) + spr(15, 0x7FF) + zet(128, 1) + zet(177, n * bpp) + zet(178, 0) + zet(179, 0)
            ws += zet(244, (rij + (n - 1) * bpp) & ~7) + zet(180, 0) + zet(182, 0) + zet(183, y << 16) + zet(186, n << 16) + zet(188, 0) + zet(189, 0) + zet(176, rij)
            ws += zet(184, 0) + zet(190, r.getrandbits(32) & ~0x20000) + zet(192, y << 16)
            streep = [0xD8000000 | 182 << 16 | 182 << 8 | 180, 0xD7000000 | 187 << 16 | 186 << 8 | 178, 0xE1000000 | 188 << 16 | 188 << 8 | 178]
            vul = [0xE8000000 | 176 << 16 | 176 << 8 | 178]
            streep2 = [0xD8000000 | 182 << 16 | 182 << 8 | 180, 0xD7000000 | 187 << 16 | 186 << 8 | 178] + vul + [0xE1000000 | 188 << 16 | 188 << 8 | 178]
            kopie = [0x4E000000 | 0x10 << 8 | 1, 0xD2000000 | 191 << 16 | 193 << 8 | 179]    # bron = de regel zelf, doel twee regels lager
            k = r.randrange(4)
            if k == 0: ws += streep + vul
            elif k == 1: ws += streep2
            elif k == 2: ws += spr(7, r.choice([0, 0xFFFFFFFF])) + [0x4F000000 | 190 << 8 | 28] + zet(188, 0) + streep + [0x4F000D07]
            else:
                sst = [s for s in ((0x01, 256), (0x11, 272), (0x02, 512), (0x44, 132), (0x05, 768), (0x36, 640)) if s[1] == stride][0][0]
                ws += spr(0, rij) + spr(58, sst) + zet(193, 0) + zet(194, (y + 4) << 16) + zet(195, y << 16)
                sstride = stride
                ga = [0xD7000000 | 187 << 16 | 186 << 8 | 178, 0xE1000000 | 188 << 16 | 188 << 8 | 178]
                laag, hoog = [0xD0000000 | 197 << 16 | 195 << 8 | 178, 0xD0000000 | 196 << 16 | 182 << 8 | 180], [0xD0000000 | 197 << 16 | 194 << 8 | 178, 0xD0000000 | 196 << 16 | 182 << 8 | 180]
                hoog = [w | (1 << 8 if (w >> 8 & 255) == 194 else 0) for w in hoog]; ws += zet(195, (y + 4) << 16) + zet(199, y << 16)
                laag = [0xD0000000 | 197 << 16 | 199 << 8 | 178, laag[1]]
                ws += kopie + hoog + ga + [0x4E000001] + laag + ga + [0x4E001001] + hoog + ga
            ws += [0x04B32502, 0x61000000 | (-2 & 0xFFFF) << 8 | 179, 0x74C800F4, 0x7C00C8F8]
            if r.random() < .5: ws += [0x72C838F7, 0x7A000000 | r.randrange(256) << 16 | 200 << 8 | 248]    # Pick (spr 28) teruglezen
        if r.random() < .2:                                                         # vulling in het doel, daarna meteen tekenen
            ws += zet(128, 1) + zet(176, 0x10000 + r.randrange(0x3000)) + zet(177, r.randrange(1, 200)) + [0xE8000000 | 190 << 16 | 176 << 8 | 178]
        if r.random() < .4:                                                         # wachten op PixelBusy en teruglezen
            ws += [0x04B32502, 0x61000000 | (-2 & 0xFFFF) << 8 | 179, 0]
            for _ in range(2):
                q = r.randrange(100, 120)
                ws += [0x74000000 | q << 17 | r.randrange(256) << 8 | 249, 0x7C000000 | r.randrange(256) << 16 | q << 9 | 248]
        if r.random() < .3:                                                         # toestand lezen en schrijven via 0xFFE00800, na PixelBusy = 0 [S]
            ws += [0x04B32502, 0x61000000 | (-2 & 0xFFFF) << 8 | 179, 0]
            for n in r.sample([0, 1, 3, 4, 5, 6, 7, 8, 12, 13, 14, 15, 19, 20, 23, 26, 28, 112, 113, 119, 121, 132, 133], 3):
                q = r.randrange(200, 230)
                ws += [0x72000000 | q << 16 | 2 * n << 8 | 247, 0x7A000000 | r.randrange(256) << 16 | q << 8 | 248] if n < 128 and 2 * n < 256 else []
            if r.random() < .5: ws.append(0x7A000000 | 2 * r.choice([19, 20]) << 16 | r.randrange(200, 230) << 8 | 247)
    ws += [0, 0x6D000000 | zaad & 0xFF]
    ram = bytearray(0x50000)
    for k, w in enumerate(ws): ram[0x100 + 4 * k:0x104 + 4 * k] = struct.pack(">I", w)
    assert 0x100 + 4 * len(ws) < 0x8000, len(ws)
    ram[0x8000:0x30000] = r.randbytes(0x28000)
    ram[0x30000:0x50000] = b"".join(r.choice([bytes.fromhex("12345678"), bytes.fromhex("78787878"), r.randbytes(4)]) for _ in range(0x8000))
    return bytes(ram), []


def driehoeken(r, zet, kans):
    """Eén tot vier keer tri na elkaar: driehoek, lijn, span of dot, met kloppende randen en soms met willekeurige waarden."""
    dc = 0xB | r.randrange(256) << 4 | kans(.15, 1 << 12) | kans(.2, 1 << 14)
    if r.random() < .3: dc |= 0xF0                                                  # textuur met perspectief
    ws, eerst = [0x76280000 | dc], True
    net = r.random() < .25                                                          # deling door Q komt precies uit, of Q = 0 met een kleine U en V
    R1 = lambda v: int(v * 65536) & 0xFFFFFFFF
    for _ in range(r.choice([1, 2, 3, 4])):
        rond = r.choice([1, 2, 16, 65536]); pt = lambda m: r.randrange(-3 * rond if r.random() < .1 else 0, m * rond) / rond
        x, y = [pt(48) for _ in range(3)], sorted(pt(40) for _ in range(3))
        if r.random() < .1: y[1] = y[r.choice([0, 2])]
        if r.random() < .05: y[2] = y[0]
        af, vorm = r.random() < .25, r.choice([0, 0, 0, 0, 0, 1, 2, 3])
        h = lambda a, b: max(-30000, min(30000, (x[b] - x[a]) / (y[b] - y[a]))) if y[b] != y[a] else 0
        m02, m01, m12 = h(0, 2), h(0, 1), h(1, 2); links = x[1] < x[0] + m02 * (y[1] - y[0])
        if vorm == 2: links = x[1] < x[0]
        if r.random() < .04: links = not links
        yy = [(40 - q if af else q) for q in y]
        w = {0: R1(x[0]), 1: R1(yy[0]), 14: R1(m02), 16: R1(x[1]), 17: R1(yy[1]), 30: R1(m01), 32: links << 31 | af | vorm << 1 | kans(.1, 32), 33: R1(yy[2]), 46: R1(m12)}
        if vorm in (2, 3): w[1] = R1(y[0]); w[32] &= ~r.choice([0, 1, 1, 1])
        def lus(k, a, dx, dy): w[k], w[16 + k], w[32 + k] = a & 0xFFFFFFFF, dx & 0xFFFFFFFF, dy & 0xFFFFFFFF
        hx = lambda m: r.choice([0, r.randrange(-m, m), r.randrange(-m, m)])
        lus(2, r.choice([r.randrange(0x8000000), r.randrange(0x4000000), 0x12340000, r.randrange(0x7F00000, 0x8100000)]), hx(0x100000), hx(0x100000))
        lus(3, r.choice([0x1000000, r.randrange(0x100000, 0x2000000), r.randrange(-0x1000000, 0x1000000), 0, 0xFFFFFF]), hx(0x20000), hx(0x20000))
        for k in (4, 5, 6, 7, 8, 9, 10, 11): lus(k, r.randrange(-0x200000, 0x1200000), hx(0x100000), hx(0x100000))
        for k in (12, 13): lus(k, r.choice([0, -0x10000 * r.randrange(1, 9), r.randrange(-0x100000, 0x800000)]), hx(0x28000), hx(0x28000))
        if net:
            nul = r.random() < .4
            lus(3, 0 if nul else r.choice([0x1000000, 0x800000, 0x2000000, -0x1000000]), 0, 0)
            for k in (12, 13): lus(k, r.randrange(-300, 300) if nul else 0x10000 * r.randrange(-3, 9), r.randrange(-9, 9) if nul else r.choice([0, 0x10000, -0x10000]), 0)
        for k in range(48):
            if k in w and r.random() < .01 and k not in (1, 17, 33, 0, 16, 14, 30, 46): w[k] = r.getrandbits(32) & (0xFFFFFFF7 if k == 32 else 0xFFFFFFFF)
        if r.random() < .3:                                                         # met een andere drawctl gaan de schaduwregisters niet mee
            ws += zet(176, r.getrandbits(32)) + zet(177, r.getrandbits(32)) + [0x76280000 | r.choice([0, 3, 7, 15, 9, 10])]
            ws += [0x10000000 | 128 + k << 16 | 176 << 8 | 177 for k in r.sample([0, 1, 2, 3, 12, 13, 14, 16, 17, 30, 33, 46], 4)] + [0x76280000 | dc]
        ks = [k for k in w if eerst or k in (0, 1, 14, 16, 17, 30, 32, 33, 46) or r.random() < .6]; r.shuffle(ks); eerst = False
        paar = r.choice([None, 0, 2, 4, 6, 8, 10, 12, 16, 18, 22, 28, 34, 44])            # dit paar rekent tri zelf nog uit
        if paar is not None and paar + 1 not in w: paar = None
        for k in ks:
            if paar is not None and k in (paar, paar + 1): continue
            u = r.random()
            if u < .6: ws += zet(128 + k, w[k])
            elif u < .8 or k & 1 or k + 1 not in w:                                   # via een optelling, of via step dat ook de Pixel Engine zet
                a = r.getrandbits(32); ws += zet(200, a) + zet(203, w[k] - a)
                ws.append((0x10 if u < .75 else r.choice([0xD2, 0xD3, 0xD4, 0xD5, 0xD6])) << 24 | 128 + k << 16 | 200 << 8 | 203)
            else:
                a, b = r.getrandbits(32), r.getrandbits(32)
                ws += zet(200, a) + zet(201, b) + zet(202, w[k] - a) + zet(203, w[k + 1] - b) + [r.choice([0x20, 0x20, 0xDD, 0xDE]) << 24 | 128 + k << 16 | 200 << 8 | 202]
        if r.random() < .15: ws += zet(250, r.getrandbits(32)) + [0x4F000000 | 250 << 8 | r.choice([19, 27])]     # FGColor zet ook de beginkleur
        if paar is None: ws.append(0xFE << 24 | 190 << 16 | 200 << 8 | 202)
        else:
            a, b = r.getrandbits(32), r.getrandbits(32)
            ws += zet(200, a) + zet(201, b) + zet(202, w[paar] - a) + zet(203, w[paar + 1] - b) + [0xFE << 24 | 128 + paar << 16 | 200 << 8 | 202]
        if r.random() < .1: ws += [0x76280000 | r.choice([0, 0x192, dc]), 0x76280000 | dc]
    return ws + ([0x76280000] if r.random() < .5 else [])


def driehoekprogramma(zaad):
    return kleurprogramma(zaad, 10, True)


def kleurprogramma(zaad, blokken=30, tri=False):
    """draw1-draw5 en rdraw1-rdraw5 met willekeurige textuur, Z, mist, blending, dithering, ROP's, maskers en registerparen."""
    r = random.Random(zaad)
    ws = []

    def zet(q, v):
        v &= 0xFFFFFFFF
        if v >> 16 == 0: return [0x76000000 | q << 16 | v]
        return [0x77000000 | q << 16 | v >> 16] + ([0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251] if v & 0xFFFF else [])

    def spr(n, v): return [0x4E000000 | v << 8 | n] if v >> 16 == 0 else zet(250, v) + [0x4F000000 | 250 << 8 | n]

    def kans(p, v, anders=0): return v if r.random() < p else anders
    # parameters per paar, alleen om zinvolle waarden te kiezen; de keuze zelf komt uit drawctl
    P1 = ["-", "Y", "U", "R", "A", "X", "F", "U"]
    P3 = ["GB", "ZA", "Z-", "-F", "ZF", "--", "RF", "RA", "R-", "ZR", "-A", "FA", "I-", "ZI", "IA", "IF"]
    P2 = ["--"] * 8 + ["XV", "YV", "RV", "-V", "IV", "ZV", "AV", "ZU"] + P3[:5] + ["FV"] + P3[6:]

    def waarde(p):
        if r.random() < .04: return r.getrandbits(32), r.getrandbits(32)
        if p in "XY": return r.randrange(-3 if r.random() < .15 else 2, 50) << 16 | r.randrange(0x10000), r.choice([0, 0x10000, 0x10000, -0x10000, 0x8000, r.randrange(-0x10000, 0x14000)])
        if p in "UV": return r.randrange(-0x100000, 0x800000), r.choice([0, 0x10000, -0x10000, r.randrange(-0x40000, 0x40000)])
        if p == "Q": return r.choice([0x1000000, 0x1000000, r.randrange(0x100000, 0x2000000), r.randrange(-0x1000000, 0x1000000), 0, 1]), r.choice([0, 0, r.randrange(-0x40000, 0x40000)])
        if p == "Z": return r.choice([r.randrange(0x8000000), r.randrange(0x4000000), 0x12340000, r.randrange(0x7F00000, 0x8100000)]), r.choice([0, 0, r.randrange(-0x100000, 0x100000)])
        return r.randrange(-0x200000, 0x1200000), r.randrange(-0x200000, 0x200000)
    for q in range(128, 250): ws += zet(q, r.getrandbits(32))
    ws += zet(248, 0x9000) + zet(249, 0x10000) + spr(14, 0x7FF) + spr(15, 0x7FF) + spr(3, 0x020101)
    for k in range(32, 40): ws += spr(k, r.getrandbits(32))
    for b in range(blokken):
        if b == 0 or r.random() < .35: ws += spr(6, r.choice([1, 2, 3, 4, 4, 4, 5, 6, 12, 12]))
        if b == 0 or r.random() < .2: ws += spr(3, r.choice([0x01, 0x02, 0x11, 0x34, 0x46]) | r.choice([0x01, 0x02, 0x11, 0x05]) << 8 | r.choice([0x01, 0x02, 0x44]) << 16)
        if b == 0 or r.random() < .2: ws += spr(4, 0x10000 + 4 * r.randrange(0x400)) + spr(16, 0x20000 + 2 * r.randrange(0x400))
        if b == 0 or r.random() < .3: ws += spr(0, 0x30000 + r.choice([0, 0, 8 * r.randrange(64), r.randrange(0x200)]))
        if b == 0 or r.random() < .4: ws += spr(2, r.choice([1, 7, 15, 31, 63, 0x7FF, r.randrange(0x100)]) | r.choice([0, 3, 15, 31, 63, r.randrange(64)]) << 16)
        sleutel = r.random() < .2
        sm = r.choice([0, 1, 2, 3, 4, 4, 5, 6, 8, 9, 10, 12, 13, 13]) | r.choice([0, 1, 1, 2, 3, 4, 7]) << 4 | kans(.35, 0x80) | kans(.2, 1 << 9) | kans(.15, 1 << 10) | sleutel << 11
        sm |= kans(.2, 1 << 12) | kans(.25, 1 << 13) | kans(.3, 1 << 14) | kans(.4, 1 << 15) | kans(.4, 1 << 16) | kans(.25, 1 << 17)
        ws += spr(1, sm)
        if sleutel: ws += spr(23, r.choice([0x12345678, 0x56785678, 0x78787878])) + spr(26, r.choice([0xFFFFFFFF, 0xFFFFFFFF, 0xF0F0F0F0, 0x00FF00FF]))
        dm = r.choice([12, 12, 12, r.randrange(16)]) | r.randrange(256) << 4 | kans(.4, r.choice([1, 2, 3, 4, 5, 6, 3, 6] + [7] * (r.random() < .1))) << 12 | kans(.5, 1 << 16) | kans(.2, 1 << 18) | kans(.4, 1 << 19)
        dm |= kans(.35, 1 << 20) | kans(.3, 1 << 21) | kans(.3, 1 << 22) | kans(.2, 1 << 23) | kans(.3, 1 << 24) | kans(.15, 1 << 25)
        if r.random() < .12: dm = dm & 0xFFF | 1 << 19 | r.choice([0x8B0, 0x0B0, 0xF90, 0x980, 0x540, 0xEB0]) & 0xFF0 | r.choice([0, 1 << 23])        # vooral mengen
        if r.random() < .08: dm = 12 | 1 << 20                                      # alleen dithering
        ws += spr(5, dm)
        for n in (17, 20, 21, 22, 29, 30, 24, 19): ws += spr(n, r.getrandbits(32) & (0x1F if n == 29 else 0xFFFFFFFF)) if r.random() < .3 or b == 0 else []
        ws += spr(7, 0xFFFFFFFF if r.random() < .8 else r.choice([r.getrandbits(32), 0x00FFF000, 0])) if r.random() < .5 else []
        if r.random() < .4: ws += spr(14, r.choice([0x7FF, 0x7FF, 0xFFF, r.randrange(12) << 16 | r.randrange(30, 60)])) + spr(15, r.choice([0x7FF, 0x7FF, r.randrange(8) << 16 | r.randrange(30, 60)]))
        ws += spr(12, 0x10000 | r.choice([0, 0x20000]) | r.randrange(32)) + spr(8, r.getrandbits(32)) if r.random() < .2 else spr(12, 0)
        # beginwaarden via step: X, Y, U, V, Z, mist
        net = r.random() < .25                                                      # U en V op hele getallen: de afronding na deling door Q beslist
        for q, p in ((180, "X"), (181, "Y"), (182, "V"), (183, "U"), (184, "Z"), (186, "F")):
            ws += zet(q, r.choice([0, 0, -0x10000 * r.randrange(1, 9), 0x10000 * r.randrange(9)]) if net and p in "UV" else waarde(p)[0])
        ws += zet(178, r.choice([0, 0x80000000])) + zet(179, 0) + zet(188, r.choice([1, 2, 3, 5, 9, 20, r.randrange(4, 40), r.randrange(20, 90), r.randrange(20, 90), r.choice([0, 0xFFFF])]) << 16)
        ws += [0xD8000000 | 190 << 16 | 180 << 8 | 178, 0xD2000000 | 190 << 16 | 182 << 8 | 179, 0xD3000000 | 190 << 16 | 183 << 8 | 179]
        ws += [0xD6000000 | 190 << 16 | 184 << 8 | 178, 0xD4000000 | 190 << 16 | 186 << 8 | 178, 0xD7000000 | 190 << 16 | 188 << 8 | 179]
        if tri:
            ws += driehoeken(r, zet, kans)
        else:
            dc = r.choice([c for c in range(16) if c != 11]) | r.choice([r.randrange(8, 32), r.randrange(32)]) << 4 | r.randrange(16) << 9 | r.randrange(8) << 13
            op = r.choice([0xF0, 0xF1, 0xF1, 0xF1, 0xF2, 0xF3, 0xF3, 0xF3, 0xF8, 0xF9, 0xF9, 0xFA, 0xFB, 0xFB, 0xFC, 0xFD, 0xFD])
            wat = ("Q" if dc & 1 else "Z" if dc & 15 == 10 else "Y" if dc & 15 == 14 else "X") + P1[dc >> 1 & 7] + P2[dc >> 4 & 31] + P3[dc >> 9 & 15] + P3[dc >> 13 & 7] + "GB"
            n = 2 * (1 + (op >> 1 & 1) if op < 0xF8 else 3 + (op >> 1 & 3))
            for k in range(n):
                a, d = waarde(wat[k] if wat[k] != "-" else "R")
                if net and wat[k] == "Q": a, d = r.choice([0, 0xFFFFFF, 0xFFFFC0, 0x1000001]), 0
                ws += zet(200 + k, a) + zet(210 + k, d)
            ws += [0x76280000 | dc]
            doel = r.choice([200, 200, 220])
            for _ in range(1 if op & 1 else r.choice([1, 2, 5])):
                ws.append(op << 24 | doel << 16 | 200 << 8 | 210)
            if op & 1 and r.random() < .3:                                              # nog eens op dezelfde plek, dus tegen gelijke Z, met een andere test
                ws += spr(67, r.choice([1, 2, 3, 4, 5, 6]) << 12) + spr(68, r.choice([0, 0x10000]))
                if r.random() < .5: ws += zet(180, 0x40000) + zet(188, 90 << 16) + zet(200, 0x20000)
                ws += [0xD8000000 | 190 << 16 | 180 << 8 | 178, 0xD6000000 | 190 << 16 | 184 << 8 | 178, 0xD7000000 | 190 << 16 | 188 << 8 | 179]
                ws.append(op << 24 | 220 << 16 | 200 << 8 | 210)
            if r.random() < .2:                                                         # textuur verandert tussen twee draws met dezelfde instellingen
                ws += zet(128, 4) + zet(129, 0xFFFFFFFF) + zet(130, r.getrandbits(32)) + zet(176, 0x30000 + 4 * r.randrange(64)) + zet(177, r.randrange(64, 200)) + [0xE8000000 | 190 << 16 | 176 << 8 | 178]
                ws += [0xD7000000 | 190 << 16 | 188 << 8 | 179, 0xD8000000 | 190 << 16 | 180 << 8 | 178, op << 24 | 220 << 16 | 200 << 8 | 210]
        if r.random() < .3: ws += spr(r.choice([5, 1, 19, 20]), r.getrandbits(32) & 0xFFFF)          # meteen erna de toestand wijzigen
        if r.random() < .2: ws += [0x76280000 | r.choice([0, 1, 2, 0x192])]
        if r.random() < .15: ws += zet(128, 2) + zet(176, 0x10000 + 2 * r.randrange(0x1800)) + zet(177, r.randrange(1, 100)) + [0xE8000000 | 190 << 16 | 176 << 8 | 178]
        if r.random() < .4:                                                         # wachten op PixelBusy, geheugen en toestand teruglezen
            ws += [0x04B32502, 0x61000000 | (-2 & 0xFFFF) << 8 | 179, 0]
            q = r.randrange(100, 112)
            ws += [0x74000000 | q << 17 | r.randrange(256) << 8 | 249, 0x7C000000 | r.randrange(256) << 16 | q << 9 | 248]
            ws += zet(247, 0xFFE00800) + [0x72000000 | 240 << 16 | 2 * r.choice([13, 19, 28, 112, 113, 114, 117, 119, 121]) % 256 << 8 | 247, 0x7A000000 | r.randrange(256) << 16 | 240 << 8 | 248]
    ws += [0, 0x6D000000 | zaad & 0xFF]
    ram = bytearray(0x50000)
    assert 0x100 + 4 * len(ws) < 0x8000, len(ws)
    for k, w in enumerate(ws): ram[0x100 + 4 * k:0x104 + 4 * k] = struct.pack(">I", w)
    ram[0x8000:0x30000] = r.randbytes(0x28000)
    ram[0x30000:0x50000] = b"".join(r.choice([bytes.fromhex("12345678"), bytes.fromhex("78787878"), r.randbytes(4), r.randbytes(4)]) for _ in range(0x8000))
    return bytes(ram), []


def vullingen(zaad, aantal, maak=vulprogramma, naam="vullingen"):
    fout, uit = 0, []
    for z in range(zaad, zaad + aantal):
        ram, fifo = maak(z)
        for eerlijk in (False, True):
            g, ic = (0, 0, 0, 0, 1, 0, 2, 0)[z % 8] if eerlijk else (2, 1, 0, 0, 0, 0, 0, 0)[z % 8], bool((z >> 1 ^ eerlijk) & 1) and naam != "cache"       # cache: ICacheOff moet daar echt werken
            goed, t = rtl_cmp.vergelijk(ram, start=0x100, fifo=fifo, traag=(0, 0, 25, 60, 0, 10, 25, 88)[z % 8], zaad=z + 1, eerlijk=eerlijk, geheugen=g, icache=ic)
            if not goed:
                fout += 1; uit.append("  %s %d%s, geheugen %d, icache %d: %s" % (naam, z, " eerlijk" * eerlijk, g, ic, t))
    return not fout, "%d programma's met %s vanaf %d, fout %d\n%s" % (aantal, naam, zaad, fout, "\n".join(uit[:3]))


def willekeurig(zaad, aantal):
    fout, uit = 0, []
    for z in range(zaad, zaad + aantal):
        ram, fifo = programma(z)
        goed, t = rtl_cmp.vergelijk(ram, start=0x100, fifo=fifo, traag=(0, 0, 25, 60)[z % 4], zaad=z + 1)
        if not goed:
            fout += 1; uit.append("  programma %d: %s" % (z, t))
    return not fout, "%d willekeurige programma's vanaf %d, fout %d\n%s" % (aantal, zaad, fout, "\n".join(uit[:3]))


def grens16mb():
    """Doorlopen voorbij de laatste instructie blijft binnen hetzelfde 16 MB-gebied [S] 2.5."""
    f = os.path.join(H, "grens.rom.bin"); open(f, "wb").write(b"\xff" * 0x1FFF0 + bytes(16))
    goed, t = rtl_cmp.vergelijk(rom=f, maxi=30)
    return goed, "grens van 16 MB" + ("" if goed else ": " + t)


def zonder_doel():
    """clip en pre hebben geen doelregister: met 33 in dat veld en een volle uitvoer-FIFO mogen ze niet wachten."""
    ws = [0x76F68000] + [0x1021F6F6] * 6 + [0x1E21F6F6, 0x732100F6, 0x6D000007]
    ram = bytes(0x100) + b"".join(struct.pack(">I", w) for w in ws)
    goed, t = rtl_cmp.vergelijk(ram, start=0x100, maxi=200)
    goed = goed and "halt=1 oorzaak=7," in t
    return goed, "clip en pre zonder doelregister" + ("" if goed else ": " + t)


def water(blok, traag):
    """microcode/water.s: twee waterrijen met losse draw2 (blok 0) of rdraw2."""
    ram, fifo, _, _ = waterproef.maak(50 + blok, blok, 2)
    goed, t = rtl_cmp.vergelijk(ram, start=0x100, fifo=fifo, traag=traag)
    return goed, "water, blok %d, traag %d" % (blok, traag) + ("" if goed else ": " + t)


def landschap(zaad, traag):
    """microcode/landschap.s: hoekpunten, textuur met perspectief, Z, mist en het spiegelbeeld."""
    ram, fifo, _ = landschapproef.maak(zaad, 7, True)
    if zaad > 21: ram, fifo, _ = landschapproef.maaklicht(zaad); fifo[3] = 6      # zes lijnen licht en schaduw
    goed, t = rtl_cmp.vergelijk(ram, start=0x100, fifo=fifo, traag=traag)
    return goed, "landschap, zaad %d, traag %d" % (zaad, traag) + ("" if goed else ": " + t)


def tnl(zaad, traag):
    """microcode/tnl.s: transform, lighting en voorbereiding van driehoeken, en de driehoeken zelf."""
    ram, fifo, _, _ = tnlproef.maak(zaad, 24, 30)
    goed, t = rtl_cmp.vergelijk(ram, start=0x100, fifo=fifo, traag=traag)
    return goed, "tnl, zaad %d, traag %d" % (zaad, traag) + ("" if goed else ": " + t)


def cacheprogramma(zaad, n=900):
    """Loads, stores, pre en lvra door elkaar in een klein gebied, met vullingen erin, en code die groter is dan de instructiecache of verandert."""
    r = random.Random(zaad)
    def zet(q, v): v &= 0xFFFFFFFF; return [0x77000000 | q << 16 | v >> 16, 0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251]
    ws = []
    for q in range(128, 176): ws += zet(q, r.getrandbits(32))
    ws += zet(136, 0) + zet(130, 0xFFFFFFFF) + zet(129, 2)                        # a8, a2 en a1: verschuiving, masker en formaat van fill
    ws += zet(240, 0x9000) + zet(241, 0x9000 + 8 * r.randrange(8)) + zet(242, 0xFFFE0000) + zet(246, 1) + zet(247, 0) + zet(248, 0xA000) + zet(249, 0x05000000) + [0] * 4
    ws += [0x02252508] if r.random() < .7 else []                                 # andn flag, flag, #8
    def reeks(n):
        w = []
        while len(w) < n:
            b, o, q, x = r.choice([240, 240, 241]), r.randrange(6), r.randrange(180, 230), r.random()
            if x < .22: w.append(0x74000000 | (q & 254) << 16 | o << 8 | b)
            elif x < .38: w.append(0x75000000 | (q & 254) << 16 | o << 8 | b)
            elif x < .46: w.append(0x73000000 | o << 8 | b)
            elif x < .56: w.append(r.choice([0x70000000 | q << 16 | r.randrange(48) << 8, 0x71000000 | q << 16 | r.randrange(24) << 8, 0x72000000 | q << 16 | r.randrange(12) << 8]) | b)
            elif x < .72: w.append(0x7C000000 | o << 16 | (r.randrange(140, 230) & 254) << 8 | b)
            elif x < .82: w.append(r.choice([0x78000000 | r.randrange(48) << 16, 0x79000000 | r.randrange(24) << 16, 0x7A000000 | r.randrange(12) << 16, 0x7D000000 | o << 16]) | r.randrange(140, 230) << 8 | b)
            elif x < .84: w.append(0x7E000000 | r.choice([0, 2, 4]) << 16 | r.randrange(140, 230) << 8 | 240)
            elif x < .86: w.append(0x74000000 | (q & 254) << 16 | r.randrange(4) << 8 | 242)      # ROM
            elif x < .865:                                                        # adresgat (leest 0) en meteen daarna ROM
                w += [0x74000000 | (r.randrange(180, 230) & 254) << 16 | r.randrange(4) << 8 | k for k in (249, 242)]
            elif x < .875:                                                        # storerij vol: om en om twee rijen van dezelfde SDRAM-bank
                w += [0x7C000000 | r.randrange(6) << 16 | (r.randrange(140, 230) & 254) << 8 | (240, 248)[k % 2] for k in range(10)]
            elif x < .90:                                                         # een vulling in hetzelfde gebied; daarna wachten op PixelBusy en lezen
                w += zet(232, 0x9000 + 4 * r.randrange(12)) + zet(233, r.randrange(1, 9)) + [0x73000000 | o << 8 | b] * r.randrange(2) + [0x74000000 | (q & 254) << 16 | o << 8 | b]
                w += [0xE8000000 | 234 << 16 | 232 << 8 | 247] + [0x73000000 | r.randrange(6) << 8 | b] * r.randrange(3) + [0x04B32502, 0x61000000 | (-2 & 0xFFFF) << 8 | 179, 0]
                w += [0x74000000 | (r.randrange(180, 230) & 254) << 16 | k << 8 | 240 for k in r.sample(range(6), 3)]
            else: w.append(0x10000000 | q << 16 | r.randrange(180, 230) << 8 | r.randrange(180, 230))
        return w
    ws += reeks(n)
    # twee routines precies 4 KB uit elkaar, om de beurt, met tussendoor nieuwe code op dezelfde plek
    A, B = 0x6000 + 4 * r.randrange(60), 0x7000 + 4 * r.randrange(60)
    ram = bytearray(0x10000)
    for a in (A, B):
        w = reeks(r.randrange(5, 40)) + [0x6F000000 | 235 << 16 | 254, 0]        # terug via ra
        ram[a:a + 4 * len(w)] = struct.pack(">%dI" % len(w), *w)
    ws += zet(243, A) + zet(244, B)
    for k in range(8):
        ws += [0x6E000000 | (A if k % 2 else B) >> 2, 0]
        if r.random() < .5:
            ws += [0x05252508, 0, 0, 0, 0] + zet(245, 0x10000000 | r.randrange(180, 230) << 16 | 246 << 8 | 246) + [0x7A000000 | r.choice([243, 244]) | 245 << 8]
            ws += [0x72000000 | 231 << 16 | r.choice([243, 244])] + [0] * 6 + [0x02252508, 0, 0, 0, 0]      # ICacheOff, store, weer aan
    ws += [0, 0x6D000000 | zaad & 0xFF]
    assert 0x100 + 4 * len(ws) < 0x6000, len(ws)
    ram[0x100:0x100 + 4 * len(ws)] = struct.pack(">%dI" % len(ws), *ws)
    ram[0x9000:0x9100] = r.randbytes(0x100)
    return bytes(ram), []


def cachewedloop(zaad):
    """Een engine schrijft terwijl een load, lvra of pre naar hetzelfde blok onderweg is. De waarde van die load ligt niet vast en wordt niet gebruikt;
    na het wachten op PixelBusy moet de kern wel de nieuwe gegevens zien."""
    r = random.Random(zaad)
    def zet(q, v): v &= 0xFFFFFFFF; return [0x77000000 | q << 16 | v >> 16, 0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251]
    ws = [0x02252508] + zet(136, 0) + zet(130, 0xFFFFFFFF) + zet(129, 2) + zet(240, 0x9000) + zet(241, 0x9800) + zet(247, 0)
    for q in range(180, 196): ws += zet(q, r.getrandbits(32) | 0x01010101)
    for k in range(80):
        ws += [0x7C000000 | i << 16 | r.randrange(180, 196, 2) << 8 | 240 for i in range(16)] + [0x74000000 | 238 << 16 | 241]      # blok naar elders
        ws += zet(232, 0x9000) + zet(233, 64) + zet(242, 0xB000 + 64 * k)
        i = r.choice([1, 3, 5, 7, r.randrange(16)])
        op = r.choice([0x73000000, 0x73000000, 0x74000000 | 236 << 16, 0x75000000 | 236 << 16])
        ws += [0xE8000000 | 234 << 16 | 232 << 8 | 247] + [0] * r.randrange(12) + [op | i << 8 | 240]
        ws += [0x04B32502, 0x61000000 | (-2 & 0xFFFF) << 8 | 179, 0]
        for n, j in enumerate((i, i ^ 1, min(i + 1, 15))):
            ws += [0x74000000 | 238 << 16 | j << 8 | 240, 0x7C000000 | n << 16 | 238 << 8 | 242]
    # volle storerij: een lus van 16 stores om en om in twee rijen van dezelfde SDRAM-bank, elke ronde met nieuwe waarden; daarna teruglezen
    ws += zet(248, 0xA000) + zet(244, 3) + zet(242, 0xD000)
    lus = [0x7C000000 | n // 2 << 16 | 180 + n // 2 * 2 << 8 | (240, 248)[n % 2] for n in range(16)] + [0x10000000 | q << 16 | q << 8 | 244 for q in range(180, 196)]
    lus += [0x10000000 | 244 << 16 | 244 << 8 | 130]
    ws += lus + [0x61000000 | (-(len(lus) + 1) & 0xFFFF) << 8 | 244, 0]
    for n in range(16):
        ws += [0x74000000 | 238 << 16 | n // 2 << 8 | (240, 248)[n % 2], 0x7C000000 | n << 16 | 238 << 8 | 242]
    ws += [0, 0x6D000001]
    uit = []
    for g in (0, 1, 2):
        goed, t = rtl_cmp.vergelijk(bytes(0x100) + struct.pack(">%dI" % len(ws), *ws) + bytes(0x10000), start=0x100, fifo=[], eerlijk=True, geheugen=g)
        if not goed:
            uit.append("geheugen %d: %s" % (g, t))
    return not uit, "engine tegen load en pre, zaad %d\n  %s" % (zaad, "\n  ".join(uit))


def vooruit_ophalen():
    """lvra moet op SDRAM sneller zijn dan lv bij oplopend lezen, met dezelfde uitkomst."""
    cycli = {}
    for op in (0x74, 0x75):
        ws = [0x02252508, 0x76F09000, 0x76F10040] + [0] * 4                                # basis en teller
        ws += [op << 24 | 180 << 16 | 240] + [0x10B6B4B5, 0x10B7B6B5] * 6 + [0x74000000 | 182 << 16 | 1 << 8 | 240] + [0x10B8B6B7] * 2
        ws += [0, 0x6D000001]
        ram = bytearray(0x10000); ram[0x100:0x100 + 4 * len(ws)] = struct.pack(">%dI" % len(ws), *ws); ram[0x9000:0x9040] = bytes(range(1, 65))
        goed, t = rtl_cmp.vergelijk(bytes(ram), start=0x100, fifo=[], geheugen=2)
        if not goed:
            return False, "vooruit ophalen: " + t
        cycli[op] = int(t.split(" instructies, ")[1].split()[0])
    return cycli[0x75] < cycli[0x74], "vooruit ophalen: lv %d cycli, lvra %d" % (cycli[0x74], cycli[0x75])


def direct_teruglezen():
    """Toestand van de Pixel Engine lezen, 0 tot 3 instructies na een step of een schrijfactie in een schaduwregister."""
    fout, uit = 0, []
    def zet(q, v): return [0x77000000 | q << 16 | v >> 16, 0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251]
    for naam, op, dc in (("step u", 0xD3000000 | 190 << 16 | 180 << 8 | 181, 0), ("schaduw u", 0x10000000 | 140 << 16 | 180 << 8 | 181, 11),
                         ("schaduw z", 0x10000000 | 130 << 16 | 180 << 8 | 181, 11)):
        for tussen in range(4):
            ws = zet(247, 0xFFE00800) + zet(180, 0x123456) + zet(181, 0x10000) + [0x76280000 | dc] + [0] * 8 + [op] + [0] * tussen
            ws += [0x72000000 | 240 + k << 16 | 2 * n << 8 | 247 for k, n in enumerate((114, 119) if "z" in naam else (119, 114))] + [0] * 4 + [0x6D000000]
            for traag in (0, 40):
                goed, t = rtl_cmp.vergelijk(bytes(0x100) + struct.pack(">%dI" % len(ws), *ws) + bytes(0x1000), start=0x100, fifo=[], traag=traag)
                if not goed: fout += 1; uit.append("  %s, %d ertussen: %s" % (naam, tussen, t))
    return not fout, "toestand direct teruglezen, fout %d\n%s" % (fout, "\n".join(uit[:3]))


def textuur_uit_beeld(traag, eerlijk):
    """Korte spans met textuur vlak na elkaar: elke span leest wat de vorige net tekende, ook woorden die al eerder als textuur gelezen waren."""
    r = random.Random(traag)
    def zet(q, v): v &= 0xFFFFFFFF; return [0x77000000 | q << 16 | v >> 16, 0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251]
    def spr(n, v): return zet(250, v) + [0x4F000000 | 250 << 8 | n]
    ws = spr(6, 4) + spr(3, 0x020101) + spr(4, 0x10000) + spr(0, 0x10000) + spr(2, 0x7FF | 63 << 16) + spr(1, 4 | 1 << 4) + spr(5, 6)
    ws += spr(7, 0xFFFFFFFF) + spr(14, 0x7FF) + spr(15, 0x7FF) + spr(12, 0) + [0x762800CB]                      # U en V, zonder deling; XOR, dus het beeld blijft veranderen
    for k in range(48): ws += zet(128 + k, {16: 0x20000, 28: 0x10000, 32: 4}.get(k, 0))
    for k in range(8): ws += zet(180 + k, k << 16)
    rij = 0
    for _ in range(40):                                                             # rij = laatst getekend; daar komt de textuur vandaan
        doel = r.choice([k for k in range(4) if k != rij])
        ws += [0x10000000 | 129 << 16 | 180 + doel << 8 | 180, 0x10000000 | 141 << 16 | 180 + rij << 8 | 180, 0xFE000000 | 190 << 16 | 180 << 8 | 180]
        rij = doel
        if r.random() < .3: ws += [0x10000000 | 129 << 16 | 180 + r.choice([4, 5]) << 8 | 180, 0xFE000000 | 190 << 16 | 180 << 8 | 180]
    ws += [0, 0x6D000000]
    ram = bytearray(0x100) + struct.pack(">%dI" % len(ws), *ws); ram += bytes(0x10000 - len(ram)) + r.randbytes(0x10000)
    goed, t = rtl_cmp.vergelijk(bytes(ram), start=0x100, fifo=[], traag=traag, eerlijk=eerlijk)
    return goed, "textuur uit beeld, traag %d" % traag + ("" if goed else ": " + t)


def textuur_raakt(zaad):
    """Losse pixels (tri als span, of draw2) met een textuur die het doel of de Z-buffer net wel of net niet raakt. Elke pixel leest zo mogelijk wat
    een van de vorige net schreef. Draws mogen elkaar alleen overlappen als de gebieden echt los van elkaar liggen."""
    r = random.Random(zaad)
    def zet(q, v): v &= 0xFFFFFFFF; return [0x77000000 | q << 16 | v >> 16] + ([0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251] if v & 0xFFFF else [])
    def spr(n, v): return zet(250, v) + [0x4F000000 | 250 << 8 | n]
    ws = [0x02252508] + spr(7, 0xFFFFFFFF) + spr(12, 0) + spr(3, 0x010101)
    for k in range(48): ws += zet(128 + k, 0)
    for blok in range(14):
        f, b = r.choice([(4, 2), (12, 4), (2, 1)])
        mu, mv, sr, sb, metz = r.choice([3, 7, 15]), r.choice([0, 1, 3]), r.randrange(4, 24), r.randrange(1, 6), r.random() < .5
        doel, zb = 0x10000 + 8 * r.randrange(16), 0x18000 + 8 * r.randrange(16)
        naar, nb = (zb, 2) if metz and r.random() < .5 else (doel, b)                       # dit gebied moet de textuur raken
        if r.random() < .5: tex = naar + r.randrange(sb + 1) * 256 + r.choice([0, 0, (sr - 1) * nb & -4, 8 * r.randrange(4), 256 - 8])
        else: tex = naar - r.randrange(mv + 2) * 256 - r.choice([0, 0, mu * b & -4, 8 * r.randrange(4), 256 - 8])
        ws += spr(6, f) + spr(4, doel) + spr(16, zb) + spr(0, tex) + spr(2, mu | mv << 16) + spr(1, f | 1 << 4) + spr(5, 6 | metz << 16) + spr(14, sr) + spr(15, sb)
        als_tri, vorig = r.random() < .5, []
        ws += [0x762800CB if als_tri else 0x76280094]
        if als_tri: ws += zet(160, 4)
        else: ws += zet(188, 200 << 16) + zet(179, 0) + [0xD7000000 | 190 << 16 | 188 << 8 | 179]
        for _ in range(14):
            x, y = r.choice([0, sr - 1, r.randrange(sr)]), r.choice([0, sb - 1, r.randrange(sb)])
            uv = [(u, v) for u in range(mu + 1) for v in range(mv + 1) for a, n in vorig[-3:] if a <= tex + v * 256 + u * b < a + n or tex + v * 256 + u * b <= a < tex + v * 256 + u * b + b]
            u, v = r.choice(uv) if uv else (r.choice([0, mu, r.randrange(mu + 1)]), r.choice([0, mv]))
            if als_tri: ws += zet(128, x << 16) + zet(129, y << 16) + zet(144, x + 1 << 16) + zet(140, u << 16) + zet(141, v << 16) + zet(130, r.randrange(1, 0x7FF) << 16) + [0xFE000000 | 190 << 16 | 180 << 8 | 180]
            else: ws += zet(200, x << 16) + zet(201, u << 16) + zet(202, y << 16) + zet(203, v << 16) + [0xF2000000 | 220 << 16 | 200 << 8 | 210]
            vorig += [(doel + y * 256 + x * b, b)] + ([(zb + y * 256 + x * 2, 2)] if metz else [])
    ws += [0, 0x6D000000]
    ram = bytearray(0x100) + struct.pack(">%dI" % len(ws), *ws)
    assert len(ram) < 0xE000, len(ram)
    ram += bytes(0xE000 - len(ram)) + r.randbytes(0x12000)
    fout = []
    for g, traag in ((0, 0), (1, 0), (2, 0), (0, 40)):
        goed, t = rtl_cmp.vergelijk(bytes(ram), start=0x100, fifo=[], geheugen=g, traag=traag)
        if not goed: fout.append("geheugen %d, traag %d: %s" % (g, traag, t))
    return not fout, "textuur raakt doel of Z, zaad %d\n  %s" % (zaad, "\n  ".join(fout))


def textuur_op_zijn_plaats(zaad):
    """Losse pixels met bron en doel op hetzelfde adres en dezelfde regelbreedte, zoals vQuake onder water. Vaak leest een pixel de regel die net
    geschreven is, ook met het bilineaire filter en over de rand van het masker heen; de rest mag gewoon doorlopen."""
    r = random.Random(zaad)
    def zet(q, v): v &= 0xFFFFFFFF; return [0x77000000 | q << 16 | v >> 16] + ([0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251] if v & 0xFFFF else [])
    def spr(n, v): return zet(250, v) + [0x4F000000 | 250 << 8 | n]
    ws = [0x02252508] + spr(7, 0xFFFFFFFF) + spr(12, 0) + spr(3, 0x010101)
    for k in range(48): ws += zet(128 + k, 0)
    for blok in range(12):
        f, b = r.choice([(4, 2), (12, 4), (2, 1)]); mu, mv = r.choice([3, 15, 63]), r.choice([1, 7, 15]); sr, sb = r.randrange(4, 256 // b + 1), r.randrange(2, 20)
        doel = 0x10000 + 8 * r.randrange(16); ws += spr(6, f) + spr(4, doel) + spr(0, doel) + spr(2, mu | mv << 16) + spr(14, sr) + spr(15, sb)
        ws += spr(1, f | 1 << 4 | r.choice([0, 1 << 7]) | r.choice([0, 1 << 16])) + spr(5, 6)
        als_tri, vorig = r.random() < .5, []
        ws += [0x762800CB if als_tri else 0x76280094]
        if als_tri: ws += zet(160, 4)
        else: ws += zet(188, 200 << 16) + zet(179, 0) + [0xD7000000 | 190 << 16 | 188 << 8 | 179]
        for k in range(16):
            x, y = r.randrange(min(sr, mu + 2)), r.randrange(sb)
            v = r.choice([r.randrange(mv + 1)] + [a + d for a in vorig[-3:] for d in (0, 0, -1, mv + 1)]); u = r.randrange(mu + 1)
            fu, fv = r.choice([0, 0x8000, 0x5500]), r.choice([0, 0x8000, 0xC000])
            if als_tri: ws += zet(128, x << 16) + zet(129, y << 16) + zet(144, x + 1 << 16) + zet(140, u << 16 | fu) + zet(141, (v << 16) + fv) + zet(130, r.randrange(1, 0x7FF) << 16) + [0xFE000000 | 190 << 16 | 180 << 8 | 180]
            else: ws += zet(200, x << 16) + zet(201, u << 16 | fu) + zet(202, y << 16) + zet(203, (v << 16) + fv) + [0xF2000000 | 220 << 16 | 200 << 8 | 210]
            vorig.append(y)
    ws += [0, 0x6D000000]
    ram = bytearray(0x100) + struct.pack(">%dI" % len(ws), *ws)
    assert len(ram) < 0xE000, len(ram)
    ram += bytes(0xE000 - len(ram)) + r.randbytes(0x12000)
    fout = []
    for g, traag in ((0, 0), (1, 0), (2, 0), (0, 40)):
        goed, t = rtl_cmp.vergelijk(bytes(ram), start=0x100, fifo=[], geheugen=g, traag=traag)
        if not goed: fout.append("geheugen %d, traag %d: %s" % (g, traag, t))
    return not fout, "textuur op zijn plaats, zaad %d\n  %s" % (zaad, "\n  ".join(fout))


def textuur_vernieuwd(zaad):
    """Textuurwoorden blijven over draws heen bewaard. Tussen de draws schrijven de kern, de Fill Engine en andere draws in een kleine textuur, die op
    drie plekken ligt die elkaar in de cache verdringen. De volgende draw moet altijd de nieuwe inhoud lezen."""
    r = random.Random(zaad)
    def zet(q, v): v &= 0xFFFFFFFF; return [0x77000000 | q << 16 | v >> 16] + ([0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251] if v & 0xFFFF else [])
    def spr(n, v): return zet(250, v) + [0x4F000000 | 250 << 8 | n]
    stil = [0x04B32502, 0x61000000 | (-2 & 0xFFFF) << 8 | 179, 0]                   # wachten op PixelBusy
    tex, doel = [0x10000 + 0x800 * k for k in range(3)], 0x18000
    ws = [0x02252508] + spr(7, 0xFFFFFFFF) + spr(12, 0) + spr(3, 0x010101) + spr(6, 4) + spr(1, 4 | 1 << 4) + spr(2, 0x1F) + spr(5, 12) + spr(14, 0x80) + spr(15, 0x40)
    ws += zet(128, 2) + zet(129, 0xFFFFFFFF) + zet(131, 0) + zet(247, 0) + zet(188, 0x7000 << 16) + zet(179, 0) + [0x76280094, 0xD7000000 | 190 << 16 | 188 << 8 | 179]
    for q in range(210, 224): ws += zet(q, 0)
    ws += zet(202, 0) + zet(203, 0) + zet(220, 0)
    for k in range(3): ws += zet(240 + k, tex[k])
    n, nu = 0, 0
    ws += spr(0, tex[0]) + spr(4, doel)
    for _ in range(110):
        if r.random() < .3: nu = r.randrange(3); ws += spr(0, tex[nu])
        for _ in range(r.randrange(1, 4)):                                          # losse pixels, elk een eigen plek in het doel
            ws += zet(200, (n % 0x80) << 16) + zet(201, r.randrange(32) << 16) + zet(202, (n >> 7) << 16) + [0xF2000000 | 220 << 16 | 200 << 8 | 210]; n += 1
        x, k = r.random(), nu if r.random() < .7 else r.randrange(3)
        if x < .55:                                                                 # kern: meteen erna tekenen; soms zoveel stores dat de storerij vol raakt
            for q in range(180, 188): ws += zet(q, r.getrandbits(32) & 0xFFFF0000)
            ws += stil + [0x7C000000 | r.randrange(8) << 16 | r.randrange(180, 188, 2) << 8 | 240 + k for _ in range(r.choice([1, 1, 2, 8]))]
        elif x < .75: ws += zet(136, r.getrandbits(32)) + zet(137, r.getrandbits(32)) + stil + zet(232, tex[k] + 4 * r.randrange(8)) + zet(233, r.randrange(1, 20)) + [0xE8000000 | 234 << 16 | 232 << 8 | 247] + stil
        elif x < .85:                                                               # de kern schrijft terwijl een pixel het woord misschien net leest;
            u = r.randrange(32)                                                     # diezelfde pixel daarna nog eens, dan ligt de uitkomst wel vast
            pixel = [0xF2000000 | 220 << 16 | 200 << 8 | 210]
            ws += zet(181, r.getrandbits(32) & 0xFFFF0000) + zet(180, r.getrandbits(32) & 0xFFFF0000) + zet(200, (n % 0x80) << 16) + zet(201, u << 16) + zet(202, (n >> 7) << 16)
            ws += pixel + [0] * r.randrange(16) + [0x7C000000 | u // 4 << 16 | 180 << 8 | 240 + nu] + pixel; n += 1
        elif x < .95:                                                               # draw zelf schrijft in de textuur
            ws += spr(4, tex[k]) + zet(200, r.randrange(32) << 16) + zet(201, r.randrange(32) << 16) + zet(202, 0) + [0xF2000000 | 220 << 16 | 200 << 8 | 210] + spr(4, doel)
    ws += [0, 0x6D000000]
    ram = bytearray(0x100) + struct.pack(">%dI" % len(ws), *ws)
    assert len(ram) < 0xF000, len(ram)
    ram += bytes(0xF000 - len(ram)) + r.randbytes(0x12000)
    fout = []
    for g, traag in ((0, 0), (1, 0), (2, 0), (0, 40), (0, 75)):
        goed, t = rtl_cmp.vergelijk(bytes(ram), start=0x100, fifo=[], geheugen=g, traag=traag, eerlijk=zaad % 2 == 1, zonder="W")
        if not goed: fout.append("geheugen %d, traag %d: %s" % (g, traag, t))
    return not fout, "textuur vernieuwd, zaad %d\n  %s" % (zaad, "\n  ".join(fout))


def draws_op_rij(zaad):
    """Losse draws zonder pauze ertussen, terwijl Cnt bijna op, nul of negatief is. Een draw schrijft zijn registers alleen terug als er getekend wordt;
    de kern rekent dat vooruit. Met rdraws, een andere drawctl (nooit 11, dat is verboden [S] 2.9), een nieuwe Cnt en gewone instructies ertussen."""
    r = random.Random(zaad)
    def zet(q, v): v &= 0xFFFFFFFF; return [0x77000000 | q << 16 | v >> 16, 0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251]
    def spr(n, v): return zet(250, v) + [0x4F000000 | 250 << 8 | n]
    ws = [0x02252508] + spr(7, 0xFFFFFFFF) + spr(12, 0) + spr(3, 0x010101) + spr(6, 4) + spr(1, 0) + spr(5, 12) + spr(4, 0x18000) + spr(14, 0x40) + spr(15, 0x20)
    for q in range(196, 240): ws += zet(q, r.randrange(0x18 << 16))
    ws += zet(179, 0)
    for k in range(8): ws += zet(180 + k, (k - 1) << 16)
    for _ in range(420):
        x = r.random()
        if x < .12: ws += [0xD7000000 | 190 << 16 | r.randrange(180, 188) << 8 | 179]
        elif x < .17: ws += [0x76280000 | r.choice([4, 4, 2, 0x94])]
        elif x < .20: ws += [r.choice([0xF1, 0xF3]) << 24 | 220 << 16 | 200 << 8 | 210]
        elif x < .35: ws += [0x10000000 | r.randrange(196, 240) << 16 | r.randrange(196, 240) << 8 | 179]
        else: ws += [r.choice([0xF0, 0xF0, 0xF0, 0xF2, 0xF8, 0xFA, 0xFC]) << 24 | r.choice([200, 220]) << 16 | 200 << 8 | 210]
    ws += [0, 0x6D000000]
    ram = bytearray(0x100) + struct.pack(">%dI" % len(ws), *ws)
    assert len(ram) < 0xF000, len(ram)
    ram += bytes(0xF000 - len(ram)) + r.randbytes(0x12000)
    fout = []
    for g, traag in ((0, 0), (1, 0), (0, 40)):
        goed, t = rtl_cmp.vergelijk(bytes(ram), start=0x100, fifo=[], geheugen=g, traag=traag)
        if not goed: fout.append("geheugen %d, traag %d: %s" % (g, traag, t))
    return not fout, "draws op rij, zaad %d\n  %s" % (zaad, "\n  ".join(fout))


def staande_spans(zaad):
    """Verticale spans: elke pixel een ander woord voor Z en doel, met afkeuren op alfa en Z, patroon, textuurfunctie en blending. Ondertussen leest de
    kern ook, dus er zijn zoveel mogelijk leesacties tegelijk onderweg."""
    r = random.Random(zaad)
    def zet(q, v): v &= 0xFFFFFFFF; return [0x77000000 | q << 16 | v >> 16] + ([0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251] if v & 0xFFFF else [])
    def spr(n, v): return zet(250, v) + [0x4F000000 | 250 << 8 | n]
    ws = [0x02252508] * (zaad % 2) + spr(7, 0xFFFFFFFF) + spr(3, 0x010301) + spr(14, 0x40) + spr(15, 0x40) + zet(249, 0xF000)
    for k in range(48): ws += zet(128 + k, 0)
    ws += spr(4, 0x10000) + spr(16, 0x20000) + spr(0, 0x30000) + spr(2, 0x3F | 0x1F << 16)
    for blok in range(16):
        ws += spr(6, r.choice([4, 4, 12])) + spr(1, 12 | r.choice([0, 0, 0, 1, 2, 2, 3]) << 4) + spr(29, r.choice([0, 100, 200, 250])) + spr(20, r.getrandbits(32))
        ws += spr(5, r.choice([6, 12, 12]) | r.choice([0x450, 0x890, 0]) << 0 | r.choice([0, 1, 4, 4, 6]) << 12 | r.choice([0, 1 << 16]) | r.choice([0, 1 << 19]) | r.choice([0, 1 << 25, 1 << 25]) | r.choice([0, 0, 1 << 21]))
        ws += spr(12, r.choice([0, 0x30000])) + spr(8, r.getrandbits(32)) + spr(21, r.getrandbits(32)) + [0x762800CB] + zet(160, 36)
        for q in (132, 133, 134, 135, 137): ws += zet(q, r.randrange(256) << 16)
        ws += zet(149, r.choice([0, 9, 20, 40, -9, -20, -40]) << 16)                 # alfaverloop: zonder textuur valt een pixel af voordat zijn Z-woord er is
        for _ in range(r.randrange(1, 6)):
            x, n = r.randrange(60), r.randrange(1, 40)
            ws += zet(128, x << 16) + zet(129, r.randrange(20) << 16) + zet(144, x + n << 16) + zet(130, r.randrange(0x7FF) << 16) + zet(140, r.randrange(64) << 16) + zet(156, 0x10000) + zet(141, r.randrange(32) << 16)
            ws += [0xFE000000 | 190 << 16 | 180 << 8 | 180] + [0x74000000 | 200 << 16 | r.randrange(256) << 8 | 249 for _ in range(r.randrange(6))]
    ws += [0, 0x6D000000]
    ram = bytearray(0x100) + struct.pack(">%dI" % len(ws), *ws)
    assert len(ram) < 0xF000, len(ram)
    ram += bytes(0xF000 - len(ram)) + r.randbytes(0x31000)
    fout = []
    for g, traag in ((0, 0), (1, 0), (2, 0), (0, 60), (0, 88)):
        goed, t = rtl_cmp.vergelijk(bytes(ram), start=0x100, fifo=[], geheugen=g, traag=traag, zaad=zaad + 1)
        if not goed: fout.append("geheugen %d, traag %d: %s" % (g, traag, t))
    return not fout, "staande spans, zaad %d\n  %s" % (zaad, "\n  ".join(fout))


def bestaand(naam, fifo=()):
    f = os.path.join(H, naam)
    rom = f + ".rom.bin" if os.path.exists(f + ".rom.bin") else None
    ram = open(f + ".ram.bin", "rb").read() if os.path.exists(f + ".ram.bin") else None
    for traag in (0, 40):
        goed, t = rtl_cmp.vergelijk(ram, rom, start=None if rom else 0x100, fifo=fifo, traag=traag)
        if not goed: return False, "%s: %s" % (naam, t)
    return True, naam


if __name__ == "__main__":
    rtl_cmp.bouw()
    if len(sys.argv) == 3:
        goed, t = willekeurig(int(sys.argv[1]), int(sys.argv[2])); print(t); sys.exit(not goed)
    if len(sys.argv) == 4:
        soort = (drawprogramma, "draws") if sys.argv[1] == "draw" else (kleurprogramma, "draw1-5") if sys.argv[1] == "kleur" else (driehoekprogramma, "tri") if sys.argv[1] == "tri" else (cacheprogramma, "cache") if sys.argv[1] == "cache" else (vulprogramma, "vullingen")
        goed, t = vullingen(int(sys.argv[2]), int(sys.argv[3]), *soort); print(t); sys.exit(not goed)
    FIFO = {"fifo": [16, 32, 48], "spec": [0x11223344, 0x55667788], "fillfifo": [0x12345678 + k for k in range(64)]}
    namen = [f[:-2] for f in sorted(os.listdir(H)) if f.endswith(".s") and "_kader" not in f]
    for n in namen:
        subprocess.run([sys.executable, os.path.join(R, "tools", "vasm.py"), os.path.join(H, n + ".s"), os.path.join(H, n)],
                       check=True, stderr=subprocess.DEVNULL)
    with ThreadPoolExecutor(min(6, os.cpu_count() or 2)) as p:
        werk = [p.submit(bestaand, n, FIFO.get(n, ())) for n in namen] + [p.submit(willekeurig, 100 * k, 6) for k in range(8)]
        werk += [p.submit(vullingen, 100 * k, 8) for k in range(4)]
        werk += [p.submit(vullingen, 100 * k, 8, drawprogramma, "draws") for k in range(4)]
        werk += [p.submit(vullingen, 100 * k, 16, kleurprogramma, "draw1-5") for k in range(4)]
        werk += [p.submit(vullingen, 100 * k, 4, driehoekprogramma, "tri") for k in range(8)]
        werk += [p.submit(vullingen, 100 * k, 16, cacheprogramma, "cache") for k in range(4)]
        werk += [p.submit(grens16mb), p.submit(zonder_doel), p.submit(direct_teruglezen), p.submit(vooruit_ophalen)] + [p.submit(cachewedloop, k) for k in range(2)]
        werk += [p.submit(textuur_uit_beeld, t, e) for t, e in ((0, False), (50, True))]
        werk += [p.submit(textuur_raakt, k) for k in range(6)] + [p.submit(textuur_op_zijn_plaats, k) for k in range(8)] + [p.submit(staande_spans, k) for k in range(6)] + [p.submit(textuur_vernieuwd, k) for k in range(6)] + [p.submit(draws_op_rij, k) for k in range(8)]
        werk += [p.submit(water, b, t) for b, t in ((0, 0), (0, 40), (1, 25))]
        werk += [p.submit(tnl, z, t) for z, t in ((10, 0), (11, 40))]
        werk += [p.submit(landschap, z, t) for z, t in ((20, 0), (21, 40), (22, 40), (23, 0))]
        uit = [w.result() for w in werk]
    for goed, t in uit: print(("OK    rtl: " if goed else "FOUT  rtl: ") + t.strip())
    print("%d/%d geslaagd" % (sum(g for g, _ in uit), len(uit)))
    sys.exit(not all(g for g, _ in uit))
