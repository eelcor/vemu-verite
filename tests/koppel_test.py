#!/usr/bin/env python3
"""Toetst microcode/koppel.s (de Vérité rekent voor de Voodoo) tegen een aparte berekening in kommagetallen. Zonder driver, Quake of zSST.

Een driehoek in de ruimte ligt in een plat vlak, dus 1/w, s/w, t/w en de kleur zijn op het scherm vlakken die niet afhangen van hoe er geknipt is. Elke driehoek die
eruit komt, moet op zijn hoeken en in zijn midden op die vlakken liggen, en samen moeten de stukken precies de geknipte driehoek bedekken."""
import os, sys
import numpy as np
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
import koppel_demo as K
fout = n = 0; B, H = K.B, K.H


def toets(naam, goed, tekst=""):
    global fout, n; n += 1; fout += not goed; print(("OK    " if goed else "FOUT  ") + ("KORT, " if K.EXTRA[0] else "") + naam + (": " + tekst if tekst else ""))


def regs_van(w):
    """wat de Voodoo krijgt; met KORT nadat de processor de hellingen heeft uitgerekend"""
    import koppel_dos as D; u, _ = K.vemu(w); return D.kort(u) if K.EXTRA[0] else K.registers(u)


def s32(x): return ((x & 0xFFFFFFFF) ^ 1 << 31) - (1 << 31)
def s16(x): return ((x & 0xFFFF) ^ 1 << 15) - (1 << 15)


def knip(p):
    """x y w van een driehoek afgeknipt op het beeld en op w = 4, daarna op het scherm: hoeken in punten"""
    p = [np.array(q, float) for q in p]
    for v in ((0, 0, 1, -4), (-1, 0, 1, 0), (1, 0, 1, 0), (0, -1, 1, 0), (0, 1, 1, 0)):
        o = []; d = [q @ v[:3] + v[3] for q in p]
        for i in range(len(p)):
            j = i - 1
            if d[i] * d[j] < 0: o.append(p[j] + (p[i] - p[j]) * d[j] / (d[j] - d[i]))
            if d[i] >= 0: o.append(p[i])
        p = o
        if len(p) < 3: return []
    return [(B / 2 * (1 + q[0] / q[2]), H / 2 * (1 - q[1] / q[2])) for q in p]


def opp(p): return sum(p[i - 1][0] * p[i][1] - p[i][0] * p[i - 1][1] for i in range(len(p))) / 2


def vergelijk(m, hoeken, d, kleur=None):
    """hoeken: x y z s t van één driehoek; d: de driehoeken die eruit kwamen. Geeft (oppervlak te veel of te weinig, grootste fout in texels, in 1/w, in kleur)."""
    h = np.array([(m[:, :3] @ q[:3] + m[:, 3]) for q in hoeken]); st = np.array([q[3:5] for q in hoeken]) * 256
    # X/w en Y/w zijn schermplaatsen; los (1/w, s/w, t/w) op als vlak in x', y': a.x' + b.y' + c.w = grootheid
    vl = np.linalg.solve(h, np.column_stack([np.ones(3) * 4, st * 4] + ([np.array(kleur, float)] if kleur is not None else []))); eo = opp(knip(h)); o, ft, fw, fk = 0, 0, 0, 0
    for r in d:
        p = [(s16(r[8 + 8 * i]) / 16, s16(r[12 + 8 * i]) / 16) for i in range(3)]; o += abs(opp(p)); a = p[0]
        if p[0][1] > p[1][1] or p[1][1] > p[2][1] or not all(0 <= x <= B and 0 <= y <= H for x, y in p): return 9e9, 9, 9, 9
        if (opp(p) < 0) != (r[0x80] >> 31): return 9e9, 9, 9, 9
        dik = 2 * abs(opp(p)) / max(np.hypot(p[i][0] - p[i - 1][0], p[i][1] - p[i - 1][1]) for i in range(3))
        if dik < 1: continue                                 # zo smal dat de afronding op 1/16 punt overheerst
        for x, y in p + [(sum(q[0] for q in p) / 3, sum(q[1] for q in p) / 3)]:
            g = lambda i: (s32(r[0x20 + 4 * i]) + s32(r[0x40 + 4 * i]) * (x - a[0]) + s32(r[0x60 + 4 * i]) * (y - a[1])); q = g(7) / 2 ** 30
            e = np.array([2 * x / B - 1, 1 - 2 * y / H, 1]) @ vl; fw = max(fw, abs(q / e[0] - 1) * min(dik, 8))
            u = np.array([g(5), g(6)]) / 2 ** 18 / q - e[1:3] / e[0]; u -= 256 * np.round(u / 256); v = np.array([[1, 1], [1, -1], [-1, 1], [-1, -1]]) / 16
            rek = max(np.abs((np.array([2 * dx / B, -2 * dy / H, 0]) @ vl)[1:3] / e[0]).max() + abs((np.array([2 * dx / B, -2 * dy / H, 0]) @ vl)[0]) / e[0] * np.abs(e[1:3] / e[0]).max() for dx, dy in v)
            ft = max(ft, np.abs(u).max() / (1 + rek * 3))    # in texels, waarbij een hoek een paar zestienden van een punt mag schuiven
    return o - abs(eo), ft, fw, fk


def los():
    """losse driehoeken: ver, dichtbij, half achter de kijker, over alle randen"""
    w = np.random.default_rng(7); m = K.kijk((10, -20, 30), (20, 10)); q, p, soort = K.venster() + K.matrix(m), [], []
    for i in range(400):
        f = (900, 200, 40, 3000)[i % 4]; mid = np.array([-np.sin(.35), np.cos(.35), .17]) * w.uniform(5, f) + w.normal(0, f / 6, 3); h = [mid + w.normal(0, f / 3 if i % 8 < 4 else f / 60, 3) for _ in range(3)]
        st = w.uniform(-3, 3, (3, 2)) + w.integers(-40, 40, 2); p.append([(*map(lambda x: float(np.float32(x)), (*a, *b)),) for a, b in zip(h, st)])
        q += K.door([(0x148, i)]) + K.veelhoek(p[-1], K.HERHAAL)
    regs = regs_van(q); per, nu = {}, None
    st = {}
    for r, x in regs:
        st[r] = x
        if r == 0x148: nu = x
        if r == 0x80: per.setdefault(nu, []).append(dict(st))
    toets("elke driehoek kwam langs", nu == 399); u = []; niets = 0
    for i, h in enumerate(p):
        e = knip([m[:, :3] @ np.array(a[:3]) + m[:, 3] for a in h]); omtrek = sum(np.hypot(e[j][0] - e[j - 1][0], e[j][1] - e[j - 1][1]) for j in range(len(e))) if e else 0
        if i not in per: niets += 1; toets("driehoek %d mag weg" % i, not e or abs(opp(e)) < omtrek / 8) if e else None; continue
        a, t, q1, _ = vergelijk(m, h, per[i]); u.append((abs(a) / (omtrek + 1), t, q1, i))
    u = np.array(u); toets("de stukken bedekken precies wat te zien is", u[:, 0].max() < .15, "%d driehoeken, %d onzichtbaar; meest %.3f punt langs de rand, bij %d" % (len(u), niets, u[:, 0].max(), u[u[:, 0].argmax(), 3]))
    toets("textuur ligt op het juiste vlak", u[:, 1].max() < 1, "meest %.2f texel, bij %d" % (u[:, 1].max(), u[u[:, 1].argmax(), 3]))
    toets("1/w ligt op het juiste vlak", u[:, 2].max() < .2, "meest %.4f, bij %d" % (u[:, 2].max(), u[u[:, 2].argmax(), 3]))


def richting():
    """KEER en ANDERSOM, waaier en strook"""
    m = K.kijk((0, 0, 0), (0, 0)); rond = [(20 * np.cos(a), 100, 20 * np.sin(a), 0, 0) for a in np.arange(6) * np.pi / 3]; strook = [(10 * i, 100, 10 * (i % 2 != 0) - 5, 0, 0) for i in range(-3, 5)]      # tegen de klok in
    for naam, p, v, k in (("waaier", rond, 0, 4), ("strook", strook, K.STROOK, 6)):
        for f, keer, wil in ((0, 0, k), (K.KEER, 0, k), (K.KEER | K.ANDERSOM, 0, 0), (K.KEER, 1, 0), (K.KEER | K.ANDERSOM, 1, k)):
            q = [(-x, *r) for x, *r in p] if keer else p
            d = K.driehoeken(regs_van(K.venster() + K.matrix(m) + K.veelhoek(q, v | f))); toets("%s, vlaggen %d%s: %d driehoeken" % (naam, f, ", gespiegeld" if keer else "", wil), len(d) == wil)


def kleuren():
    m = K.kijk((0, 0, 0), (0, 0)); p = [(-30, 100, -20, 0, 0), (30, 100, -20, 1, 0), (0, 100, 30, 0, 1)]; kl = (0xFF102030, 0x80F0E0D0, 0x00407F08)
    r = K.driehoeken(regs_van(K.venster() + K.matrix(m) + K.veelhoek([(*a, k) for a, k in zip(p, kl)], K.KLEUR)))[0]
    def op(r, i, a): x, y = B / 2 + a[0] / 100 * B / 2, H / 2 - a[2] / 100 * B / 2; g = lambda o: s32(r[o + 4 * i]); return (g(0x20) + g(0x40) * (x - s16(r[8]) / 16) + g(0x60) * (y - s16(r[12]) / 16)) / 4096
    f = max(abs(op(r, i, a) - (k >> s & 255)) for a, k in zip(p, kl) for i, s in ((0, 16), (1, 8), (2, 0), (4, 24))[:3 if K.EXTRA[0] else 4]); toets("kleur per hoekpunt", f < .5, "meest %.3f" % f)
    l = np.array([.36, -.48, .8]); nm = [(0, -1, 0), (.6, 0, .8), (0, 1, 0)]
    r = K.driehoeken(regs_van(K.venster() + K.matrix(m) + K.licht(l, .25, .5, 0x80C86432) + K.veelhoek([(*a, *q) for a, q in zip(p, nm)], K.LICHT)))[0]
    f = max(abs(op(r, i, a) - c * (.25 + .5 * max(0, l @ q))) for a, q in zip(p, nm) for i, c in ((0, 200), (1, 100), (2, 50))); f = max(f, *(abs(op(r, 4, a) - (255 if K.EXTRA[0] else 128)) for a in p)); toets("licht per hoekpunt", f < .5, "meest %.3f" % f)


def door():
    p = [(0x110, 0x12345678), (0x800000, 0xCAFEBABE), (0x128, 1)]; toets("losse registers gaan ongewijzigd door", K.registers(K.vemu(K.door(p))[0]) == p)


def beeld():
    """de hele proefscène: de vloer en muren bedekken elk punt, en elke zijde sluit aan"""
    for q in (.1, .45, .8):
        d = K.driehoeken(K.registers(K.vemu(K.beeld(q))[0])); _, a = K.teken([r for r in d if r[0x104] != K.KLEURTEX]); toets("kamer op stand %.2f: elk punt precies één keer" % q, (a == 1).all(), "%d gaten, %d dubbel" % ((a == 0).sum(), (a > 1).sum()))


def processor():
    """KOP.EXE (pc/koppel): zijn scène is die van koppel_demo.py, en reken.c tekent op de processor hetzelfde als koppel.s op de Vérité"""
    import shutil, koppel_dos as D
    if not shutil.which("cc"): print("OVERGESLAGEN: geen C-compiler"); return
    getal = lambda w: np.array(w, np.uint32).view(np.float32)
    for q in (.1, .45, .8):
        a, b = D.stroom(q, 1), K.beeld(q); i = [k for k in range(min(len(a), len(b))) if a[k] != b[k]]
        toets("KOP.EXE op stand %.2f: dezelfde woorden" % q, len(a) == len(b) and (not i or np.abs(getal([a[k] for k in i]) - getal([b[k] for k in i])).max() < 1e-4), "%d woorden, %d net anders afgerond" % (len(a), len(i)))
        d, e = K.driehoeken(D.reken(a)), K.driehoeken(K.registers(K.vemu(a)[0])); f = np.abs(K.teken(d)[0].astype(int) - K.teken(e)[0]).max(2)
        toets("processor naast Vérité op stand %.2f" % q, abs(len(d) - len(e)) <= 5 and (f > 24).mean() < .005, "%d en %d driehoeken, %.2f%% van de punten duidelijk anders" % (len(d), len(e), 100 * (f > 24).mean()))


def ingekort():
    """KORT: zelfde beeld, veel minder woorden, en het maakt niet uit in welke brokken de processor leest"""
    import koppel_dos as D
    for q in (.1, .45, .8):
        u, k = K.vemu(D.stroom(q))[0], K.vemu(D.stroom(q, 0, 1))[0]; r = D.kort(k); d, e = K.driehoeken(K.registers(u)), K.driehoeken(r); f = np.abs(K.teken(d)[0].astype(int) - K.teken(e)[0]).max(2)
        toets("KORT op stand %.2f" % q, abs(len(d) - len(e)) <= 5 and (f > 24).mean() < .005 and len(k) * 3 < len(u), "%d en %d driehoeken, %d in plaats van %d woorden, %.2f%% van de punten duidelijk anders" % (len(d), len(e), len(k), len(u), 100 * (f > 24).mean()))
    toets("KORT in brokken gelezen", all(D.kort(k, s) == r for s in (1, 7, 8)))


def bewaard():
    """vormen in het geheugen van de Vérité: precies dezelfde uitvoer als wanneer ze elk beeld door de FIFO gaan"""
    import koppel_dos as D
    for kort in (0, 1):
        q = (.1, .45, .8); a = [x for p in q for x in K.vemu(D.stroom(p, 0, kort))[0]]; per = [D.stroom(p, 0, kort, 1) for p in q]; b = K.vemu(D.stroom(0, 0, kort, None) + [x for w in per for x in w])[0]
        toets("bewaarde vormen%s: zelfde uitvoer" % (", KORT" if kort else ""), a == b, "%d woorden per beeld in plaats van %d" % (len(per[0]), len(D.stroom(.1))))
    m = K.kijk((0, 0, 0), (0, 0)); p = [(-30, 100, -20, 5.25, 0), (30, 100, -20, 6, 0), (0, 100, 30, 5, 1), (-60, 90, 10, -3, 2)]; v = [K.veelhoek([(*a, 0xFF102030 * (i + 1) & 0xFFFFFFFF) for i, a in enumerate(p)], K.KLEUR | f) for f in (0, K.STROOK, K.HERHAAL)] + [K.veelhoek(p)]
    kop = K.venster() + K.matrix(m); a = K.vemu(kop + [x for w in v for x in w])[0]; b = K.vemu(kop + K.bewaar(0x5000, v) + K.speel(0x5000) * 2)[0]; toets("bewaarde veelhoeken met kleur, twee keer gespeeld", b == a + a and len(a) > 0)


import shutil
if shutil.which("cc"): K.EXTRA[0] = K.KORT; los(); richting(); kleuren(); K.EXTRA[0] = 0; ingekort(); bewaard()
los(); richting(); kleuren(); door(); beeld(); processor()
print("%d toetsen, %d fouten" % (n, fout)); sys.exit(fout > 0)
