#!/usr/bin/env python3
"""Rekenmodel van wat pc/voodoo2_voor.sv doet: de pakketten van de CMDFIFO en het opzetten van driehoeken, als gewone schrijfacties van een Voodoo 1.
Volgorde en formules van MAME (voodoo_2.cpp) en de Glide-bron [B]; kommagetallen van 32 bits, te kleine zijn nul. Ook hulpjes om pakketten te maken."""
import math, struct
VENSTER = 0x200000


def F(x):
    """Afronden op 32 bits. Rekenen in 64 bits en dan afronden geeft voor + - x / hetzelfde als meteen in 32 bits."""
    x = float(x); return struct.unpack("<f", struct.pack("<f", x))[0] if abs(x) < 3.4028235e38 else math.copysign(3.4028234663852886e38, x)


def bits(f): return struct.unpack("<I", struct.pack("<f", F(f)))[0]
def getal(b): return struct.unpack("<f", struct.pack("<I", b & 0xFFFFFFFF))[0] if b & 0x7F800000 else 0.0
def nul(f): return F(f) if bits(f) & 0x7F800000 else 0.0
def min_(a, b): return nul(F(a) - F(b))
def maal(a, b): return nul(F(a) * F(b))


class Voor:
    """uit: lijst van (adres, bytes, woord) naar de chip."""
    # veld: (register binnen de groep van acht, chips)
    PLEK = {3: (0, 1), 4: (1, 1), 5: (2, 1), 6: (4, 1), 7: (3, 1), 8: (7, 7), 9: (7, 6), 10: (5, 6), 11: (6, 6), 12: (7, 4), 13: (5, 4), 14: (6, 4)}

    def __init__(s): s.uit = []; s.reg = {}; s.modus = 0; s.nu = [0] * 15; s.v = [[0] * 15] * 3; s.n = 0; s.woorden = []; s.ptr = 0; s.aan = False; s.n_dr = 0; s.basis = 0

    def schrijf(s, a, w, be=15):
        r = a >> 2 & 0xFF
        if a >> 22: s.uit.append((a, be, w)); return
        if s.aan and a >> 21 & 1:
            if a >> 18 & 1: w = int.from_bytes(w.to_bytes(4, "little"), "big")
            s.ptr = (s.basis << 12) + (a & 0x3FFFC) + 4; s.woorden.append(w); s.pakket(); return
        if s.aan and not (0x78 <= r < 0x98 or r == 0): return
        s.register(a >> 10 & 15, r, w, a, be)

    def register(s, chip, r, w, a=None, be=15):
        if 0x78 <= r <= 0x7F or 0x90 <= r <= 0xBF:
            s.reg[r] = w
            if r == 0x78: s.basis = w & 0xFFF
            elif r == 0x7A: s.ptr = w & 0xFFFFFF
            elif r == 0x93: s.aan = bool(w >> 8 & 1)
            elif r == 0x98: s.modus = w & 0xFFFFF
            elif r == 0x9B: s.kleur(w, 15)
            elif 0x99 <= r <= 0xA7: s.nu[r - 0x99] = w
            elif r in (0xA8, 0xA9): s.punt(r == 0xA9)
        else: s.uit.append((a if a is not None else chip << 10 | r << 2, be, w))

    def kleur(s, w, m):
        for i, sch in enumerate((16, 8, 0, 24)):
            if m >> i & 1: s.nu[3 + i] = bits(F(w >> sch & 255))

    def punt(s, begin):
        p = list(s.nu)
        if begin: s.v = [p, p, p]; s.n = 1; return
        s.v = [s.v[0] if s.modus >> 16 & 1 else s.v[1], s.v[2], p]; s.n += 1
        if s.n >= 3: s.driehoek()

    def driehoek(s):
        v = [[getal(x) for x in p] for p in s.v]; d = lambda i: (min_(v[0][i], v[1][i]), min_(v[0][i], v[2][i]))
        (x1, x2), (y1, y2) = d(0), d(1); opp = min_(maal(x1, y2), maal(x2, y1)); m = s.modus; neg = bits(opp) >> 31
        if m >> 17 & 1:
            t = m >> 18 & 1
            if not m >> 16 & 1 and not m >> 19 & 1: t ^= (s.n - 3) & 1
            if t == neg: return
        if opp == 0: return
        s.n_dr += 1; inv = nul(F(1) / opp); a1, a2, b1, b2 = (maal(q, inv) for q in (y2, y1, x1, x2))
        ch = lambda c, r, w: s.uit.append((c << 10 | r << 2, 15, w))
        for i in range(6): ch(1, 0x22 + i, s.v[i // 2][i & 1])
        velden = [f for f, b in zip(range(3, 15), (0, 0, 0, 1, 2, 3, 4, 5, 5, 6, 7, 7)) if m >> b & 1]
        for f in velden: q, c = s.PLEK[f]; ch(c, 0x28 + q, s.v[0][f])
        for f in velden:
            q, c = s.PLEK[f]; d1, d2 = d(f)
            ch(c, 0x30 + q, bits(min_(maal(d1, a1), maal(d2, a2)))); ch(c, 0x38 + q, bits(min_(maal(d2, b1), maal(d1, b2))))
        ch(0, 0x40, neg << 31)

    def pakket(s):
        """Verwerkt het voorste pakket als het compleet is."""
        w = s.woorden; k = w[0]; t = k & 7; b = lambda p, n: k >> p & (1 << n) - 1
        if t == 0:
            if b(3, 3) == 3: s.ptr = b(6, 22) << 2
            n = 1
        elif t == 1: n = 1 + b(16, 16)
        elif t == 2: n = 1 + bin(k >> 3).count("1")
        elif t == 3:
            per = [0, 1] + ([2] if b(28, 1) and b(10, 2) else []) + ([] if b(28, 1) else [3, 4, 5] * b(10, 1) + [6] * b(11, 1)) + [7] * b(12, 1) + [8] * b(13, 1) + [9] * b(14, 1) + [10, 11] * b(15, 1) + [12] * b(16, 1) + [13, 14] * b(17, 1)
            n = 1 + len(per) * b(6, 4) + b(29, 3)
        elif t == 4: n = 1 + bin(b(15, 14)).count("1") + b(29, 3)
        elif t == 5: n = 2 + b(3, 19)
        else: raise ValueError("pakket %d" % t)
        if len(w) < n: return
        s.woorden = []; d = w[1:]
        if t == 1:
            for i, x in enumerate(d): r = b(3, 12) + (i if b(15, 1) else 0); s.register(r >> 8, r & 255, x)
        elif t in (2, 4):
            i = iter(d); basis = 0xB0 if t == 2 else b(3, 12); m = k >> 3 if t == 2 else b(15, 14)
            for q in range(29):
                if m >> q & 1: r = basis + q; s.register(r >> 8, r & 255, next(i))
        elif t == 3:
            s.modus = b(10, 8) | b(22, 4) << 16; i = iter(d)
            for v in range(b(6, 4)):
                for f in per:
                    x = next(i)
                    if f == 2: s.kleur(x, 7 * b(10, 1) | 8 * b(11, 1))
                    else: s.nu[f] = x
                s.punt(b(3, 3) == 1 and v == 0 or b(3, 3) == 0 and v % 3 == 0)
        elif t == 5 and b(30, 2) >= 2:
            for i, x in enumerate(d[1:]): a = d[0] + 4 * i; s.uit.append((0x800000 | a & 0x7FFFFC if b(30, 2) == 3 else 0x400000 | a & 0x3FFFFC, 15 ^ (b(26, 4) if i == 0 else b(22, 4)), x))


def pakket3(punten, velden, code=1, modus=0, gepakt=False, vul=0):
    """punten: lijsten van woorden, in de volgorde van het pakket; velden: bits 10 t/m 17 als getal van 8 bits; modus: vier bits (fan, wegdraaien aan, teken, zonder om en om)."""
    return [3 | code << 3 | len(punten) << 6 | velden << 10 | modus << 22 | int(gepakt) << 28 | vul << 29] + [w for p in punten for w in p] + [0] * vul


def pakket1(reg, woorden, chip=0, ophogen=True): return [1 | (chip << 8 | reg) << 3 | int(ophogen) << 15 | len(woorden) << 16] + list(woorden)


def pakket4(paren, chip=0):
    """paren: {register: woord} binnen veertien registers."""
    r = sorted(paren); return [4 | (chip << 8 | r[0]) << 3 | sum(1 << q - r[0] for q in r) << 15] + [paren[q] for q in r]


def pakket5(adres, woorden, ruimte=3): return [5 | len(woorden) << 3 | ruimte << 30, adres] + list(woorden)


def aanzetten(basis=0x300): return [(0x1E0, basis), (0x1E8, basis << 12), (0x24C, 1 << 8)]


def stroom(woorden, begin=0):
    """Woorden op volgorde in het venster van de CMDFIFO."""
    return [(VENSTER + (begin + 4 * i) % 0x40000, w) for i, w in enumerate(woorden)]
