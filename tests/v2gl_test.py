#!/usr/bin/env python3
"""Toetst de OpenGL-laag voor de Voodoo 2 (pc/quake/gl_voodoo2.c) op de eigen computer, zonder driverbestanden en zonder Quake.

De laag draait met een nagemaakte kaart: wat hij in de opdrachtenrij zet gaat door tools/voodoo2_model.py, en de Vérité is microcode/muur.s in vemu.
  1 plaats, W en textuurplaats van elk hoekpunt naast een eigen berekening   2 texturen komen in het geheugen waar de registers naar wijzen
  3 muren van de Vérité gelijk aan die van de processor, ook afgeknipt        4 de rij gaat rond zonder iets te verliezen"""
import ctypes as C, os, random, struct, subprocess, sys, tempfile
import numpy as np
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
import vasm, voodoo2_model as M
goed = True
def meld(ok, t):
    global goed; goed &= bool(ok); print(("OK    " if ok else "FOUT  ") + t, flush=True)
fl = lambda w: struct.unpack("<f", struct.pack("<I", w))[0]


def microcode():
    w, _ = vasm.assemble(open(os.path.join(R, "microcode", "muur.s")).read()); r = bytearray(0x4000)
    for a, x in w.items(): r[a:a + 4] = x.to_bytes(4, "big")
    return bytes(r)


class Kaart:
    """De laag met een nagemaakte Voodoo 2 en Vérité eromheen."""
    n = 0
    def __init__(s, d, vrt=0):
        so = d + "/v2.so"
        if not os.path.exists(so): subprocess.run(["cc", "-O1", "-g", "-std=gnu99", "-shared", "-fPIC", "-fno-strict-aliasing", "-fwrapv", "-w", "-DV2_PROEF", "-I" + R + "/riscv/libc", "-I" + R + "/pc/quake", "-idirafter", R + "/riscv/libc", "-o", so, R + "/pc/quake/gl_voodoo2.c", d + "/haak.c", "-lm"], check=True)
        Kaart.n += 1; k = d + "/v2_%d.so" % Kaart.n; open(k, "wb").write(open(so, "rb").read()); s.l = C.CDLL(k); l = s.l      # elke kaart zijn eigen kopie, want de laag heeft globale toestand
        s.mem = (C.c_uint32 * (0x240000 >> 2))(); C.c_void_p.in_dll(l, "v2_kaart").value = C.addressof(s.mem)
        s.m = M.Voor(); s.gelezen = 0; s.d = d; s.in_ = []; s.uit = []; s.op = 0; s.traag = 0; s.ronden = 0; s.pak = []
        s.f = [C.CFUNCTYPE(C.c_uint32, C.c_uint32)(s.lees), C.CFUNCTYPE(None, C.c_uint32, C.c_uint32)(s.zet), C.CFUNCTYPE(None, C.c_uint32)(s.in_.append), C.CFUNCTYPE(C.c_uint32)(s.neem), C.CFUNCTYPE(C.c_int, C.c_int)(s.stand)]
        for n, f in zip(("h_lees", "h_zet", "h_uit", "h_in", "h_stand"), s.f): C.c_void_p.in_dll(l, n).value = C.cast(f, C.c_void_p).value
        for n, t in dict(glFrustum="d" * 6, glOrtho="d" * 6, glTexParameterf="uuf", glTexEnvf="uuf", glRotatef="ffff", glTranslatef="fff", glVertex3f="fff", glTexCoord2f="ff", glColor4f="ffff", glColor3f="fff", glDepthRange="ff", glMTexCoord2f="uff").items(): getattr(l, n).argtypes = [{"d": C.c_double, "u": C.c_uint, "f": C.c_float}[x] for x in t]
        l.v2_poly.restype = C.c_uint32; C.c_int.in_dll(l, "vrt_mb").value = vrt; l.v2_begin(640, 480)
    def zet(s, a, w): s.m.schrijf(a, w)
    def lees(s, a):
        if a == 0: return 0
        s.verwerk(s.traag); return s.m.ptr
    def verwerk(s, laat=0):
        """Wat er in de rij staat naar het model. De plaats waar de laag schrijft lezen we uit de laag zelf."""
        tot = s.l.v2_plaats(); n = 0
        while s.gelezen != tot and (not laat or n < laat):
            i = s.gelezen; s.m.schrijf(0x200000 + 4 * i, s.mem[(0x200000 >> 2) + i]); s.gelezen = (s.m.ptr >> 2) - (0x300 << 10); n += 1
            if s.gelezen < i: s.ronden += 1
    def stand(s, uit):
        if not uit: return 31
        if s.op == len(s.uit): s.reken()
        return min(15, len(s.uit) - s.op)
    def neem(s): s.op += 1; return s.uit[s.op - 1]
    def reken(s):
        if getattr(s, "gedaan", -1) == len(s.in_): return
        s.gedaan = len(s.in_); open(s.d + "/r", "wb").write(microcode()); open(s.d + "/f", "w").write("\n".join("%08x" % w for w in s.in_))
        r = subprocess.run([os.path.join(R, "vemu"), "--load", s.d + "/r@0", "--start", "0x100", "--fifo-file", s.d + "/f", "--uitvoer", s.d + "/u", "--strict", "--max", "100000000"], capture_output=True, text=True)
        if "wacht op invoer-FIFO" not in r.stdout: raise SystemExit("vemu: " + r.stdout[-500:] + r.stderr[-500:])
        s.uit = [int(x, 16) for x in open(s.d + "/u").read().split()]
    def kijk(s, x, y, z, a, b):
        l = s.l; l.glMatrixMode(0x1701); l.glLoadIdentity(); l.glFrustum(-4, 4, -3, 3, 4, 4096); l.glMatrixMode(0x1700); l.glLoadIdentity(); l.glRotatef(-90, 1, 0, 0); l.glRotatef(90, 0, 0, 1); l.glRotatef(-a, 0, 1, 0); l.glRotatef(-b, 0, 0, 1); l.glTranslatef(-x, -y, -z)


HAAK = """#include <stdint.h>
extern volatile uint32_t *v2_kaart; uint32_t (*h_lees)(uint32_t), (*h_in)(void); void (*h_zet)(uint32_t, uint32_t), (*h_uit)(uint32_t); int (*h_stand)(int);
uint32_t v2_lees(uint32_t a) { return h_lees(a); } void v2_zet(uint32_t a, uint32_t w) { h_zet(a, w); } void v2p_uit(uint32_t w) { h_uit(w); } uint32_t v2p_in(void) { return h_in(); } int v2p_stand(int i) { return h_stand(i); }
"""


def driehoeken(uit):
    """Uit de registers naar de chip: per driehoek de drie plaatsen en {register: waarde}."""
    r, o = {}, []
    for a, _, w in uit:
        if a >> 22: continue
        for c in range(3):
            if a >> 10 & 15 & 1 << c or not a >> 10 & 15: r[c, a & 0x3FF] = w
        if a & 0x3FF == 0x100: o.append(dict(r))
    return o


def op_hoek(r, c, reg, i):
    """Textuurplaats (in hele texturen) op hoek i: beginwaarde plus hellingen, gedeeld door W."""
    dx, dy = (fl(r[0, 0x88 + 8 * i + 4 * j]) - fl(r[0, 0x88 + 4 * j]) for j in (0, 1)); f = lambda q: fl(r[c, q]) + dx * fl(r[c, q + 0x20]) + dy * fl(r[c, q + 0x40]); return f(reg) / f(0xBC) / 256


def textuur(k, nr, b, h, mip=1, licht=0, zaad=1):
    """Laadt een textuur met al zijn lagen; geeft de beelden terug."""
    w = np.random.default_rng(zaad); l = k.l; l.glBindTexture(0, nr); lagen = []; n = 0
    while 1:
        a = w.integers(0, 256, (h, b, 1 if licht else 4), dtype=np.uint8)
        if not licht: a[..., 3] = 255
        l.glTexImage2D(0, n, 1 if licht else 3, b, h, 0, 0x1909 if licht else 0x1908, 0, a.ctypes.data_as(C.c_void_p)); lagen.append(a); n += 1
        if not mip or b == h == 1: break
        b, h = max(1, b // 2), max(1, h // 2)
    l.glTexParameterf(0, 0x2801, 0x2701 if mip else 0x2601); l.glTexParameterf(0, 0x2800, 0x2601); return lagen


def geheugen(uit):
    """Geheugen van de twee textuureenheden na alle schrijfacties, met de indeling van de chip [B]."""
    r = {}; mem = [np.zeros(4 << 20, np.uint8) for _ in "ab"]
    for a, be, w in uit:
        if a >> 23:
            u = a >> 21 & 3; m, t, bs = (r.get((u + 1, x), 0) for x in (0x300, 0x304, 0x30C)); n = 2 if m >> 11 & 1 else 1; l, y = a >> 17 & 15, a >> 9 & 255; x = (a >> 1 & 254) if n == 2 else a & 252
            f = lambda q: tuple(max(1, z >> q) for z in ((256, 256 >> (t >> 21 & 3)) if t >> 20 & 1 else (256 >> (t >> 21 & 3), 256))); wb, wh = f(l)
            p = (bs << 3) + sum(f(q)[0] * f(q)[1] for q in range(l)) * n + (y * wb + x) * n; k = min(4, (wb - x) * n)
            for i in range(k): mem[u][p + i & 0x3FFFFF] = w >> 8 * i & 255
        elif not a >> 22:
            for c in range(3):
                if a >> 10 & 15 & 1 << c: r[c, a & 0x3FF] = w
    return mem, r


def laag(mem, r, u, l):
    """Een laag teruglezen zoals de chip hem vindt."""
    m, t, bs = (r[u + 1, x] for x in (0x300, 0x304, 0x30C)); n = 2 if m >> 11 & 1 else 1; f = lambda q: tuple(max(1, z >> q) for z in ((256, 256 >> (t >> 21 & 3)) if t >> 20 & 1 else (256 >> (t >> 21 & 3), 256)))
    b, h = f(l); p = (bs << 3) + sum(f(q)[0] * f(q)[1] for q in range(l)) * n; i = (p + np.arange(b * h * n)) & 0x3FFFFF; d = mem[u][i]; return (d if n == 1 else d[::2].astype(int) | d[1::2].astype(int) << 8).reshape(h, b)


def naar565(a): a = a.astype(int); return a[..., 0] >> 3 << 11 | a[..., 1] >> 2 << 5 | a[..., 2] >> 3


def kamer(n, zaad, hoog=300):
    """Muren rond het midden: x y z s t ls lt, soms ver achter of naast het oog."""
    w = random.Random(zaad); o = []
    for _ in range(n):
        a = w.uniform(0, 6.283); r = w.uniform(30, 1500); c = np.array([np.cos(a) * r, np.sin(a) * r, w.uniform(-hoog, hoog)]); u = np.array([w.uniform(-1, 1) for _ in "xyz"]); u /= np.linalg.norm(u); v = np.cross(u, [w.uniform(-1, 1) for _ in "xyz"]); v /= np.linalg.norm(v)
        m, g = w.choice((3, 4, 4, 5, 7, 12, 20)), w.choice((40, 200, 200, 900)); q = []
        for i in range(m): h = 6.283 * i / m; p = c + g * (np.cos(h) * u + np.sin(h) * v); q.append([*p, np.cos(h) * g / 64 + 7.3, np.sin(h) * g / 64 - 5.1, .5 + .4 * np.cos(h), .5 + .4 * np.sin(h)])
        o.append(q)
    return o


def main():
    with tempfile.TemporaryDirectory() as d:
        open(d + "/haak.c", "w").write(HAAK); K = lambda vrt=0: Kaart(d, vrt)
        # 1: een losse driehoek naast een eigen berekening
        k = K(); l = k.l; textuur(k, 1, 64, 64); l.glTexEnvf(0, 0, 0x1E01); l.glEnable(0xB71); k.kijk(0, 0, 0, 0, 0); pt = [(200, 50, 40, .1, .2), (300, -80, 10, 1.4, .1), (250, 0, -90, .5, 2.2)]
        l.glBegin(9)
        for p in pt: l.glTexCoord2f(p[3], p[4]); l.glVertex3f(*p[:3])
        l.glEnd(); k.verwerk(); t = driehoeken(k.m.uit); wil = [(320 - y / x * 320, 240 - z / x * 320, 4 / x, s * 256 * 4 / x, u * 256 * 4 / x) for x, y, z, s, u in pt]
        ver = [abs(fl(t[0][0, 0x88 + 4 * i]) - wil[i // 2][i & 1]) for i in range(6)] if t else [9]
        meld(len(t) == 1 and max(ver) < .01 and abs(fl(t[0][0, 0xBC]) / wil[0][2] - 1) < 1e-4 and abs(fl(t[0][1, 0xB4]) / wil[0][3] - 1) < 1e-4, "driehoek op zijn plaats, W en S kloppen (hooguit %.5f punt ernaast)" % max(ver))
        # 2: texturen van allerlei maten, in beide eenheden
        n = 0; k = K(); l = k.l; l.glTexEnvf(0, 0, 0x1E01)
        for nr, (b, h) in enumerate(((256, 256), (64, 128), (128, 16), (8, 64), (32, 32), (16, 128)), 2):
            b_ = textuur(k, nr, b, h, zaad=nr); l.glBegin(9); [l.glVertex3f(x, y, 0) for x, y in ((0, 0), (.5, 0), (.5, .5))]; l.glEnd(); k.verwerk(); mem, r = geheugen(k.m.uit); e = r[1, 0x304] >> 2 & 15
            n += all((laag(mem, r, 0, e + i) == naar565(q)).all() for i, q in enumerate(b_)) and r[1, 0x304] >> 8 & 15 == e + len(b_) - 1
        meld(n == 6, "%d van de 6 texturen met alle lagen goed in het geheugen" % n)
        b_ = textuur(k, 20, 256, 16, 0); l.glBegin(9); [l.glVertex3f(x, y, 0) for x, y in ((0, 0), (.5, 0), (.5, .5))]; l.glEnd(); k.verwerk(); mem, r = geheugen(k.m.uit); q = laag(mem, r, 0, 0)
        meld(q.shape == (32, 256) and (q[::2] == naar565(b_[0])).all() and (q[1::2] == naar565(b_[0])).all(), "een textuur van 16 op 1 wordt opgerekt tot 8 op 1")
        # 3: muren via de processor en via de Vérité
        uit = []
        for vrt in (0, 8):
            k = K(vrt); l = k.l; l.glEnable(0xB71); textuur(k, 1, 64, 64); textuur(k, 2, 128, 64); [textuur(k, 10 + i, 128, 128, 0, 1, i) for i in range(3)]; v = [np.array(q, np.float32) for q in kamer(400, 7)]
            hand = [l.v2_poly(q.ctypes.data_as(C.c_void_p), len(q), 1 + (i & 1)) for i, q in enumerate(v)]; per = []
            for h in range(3):
                k.kijk(5 * h, 3, 10 * h, 7 * h, 111 * h); k.verwerk(); van = len(k.m.uit)
                for i, q in enumerate(v): l.v2_muur(q.ctypes.data_as(C.c_void_p), len(q), hand[i], 1 + (i & 1), 10 + i % 3)
                l.v2_stort(); k.verwerk(); per.append(k.m.uit[van:])
            uit.append((per, all(hand) if vrt else not any(hand), k))
        # de tweede eenheid hoort bij de muur; lichtkaart en muur moeten bij dezelfde driehoek geladen zijn
        for h in range(3):
            a, b = (driehoeken(uit[i][0][h]) for i in (0, 1)); fout, erg = [], 0
            ok = len(a) == len(b) and len(a) > 100
            if ok:
                for x, y in zip(a, b):
                    fout.append(max(abs(fl(x[0, 0x88 + 4 * i]) - fl(y[0, 0x88 + 4 * i])) for i in range(6)))
                    erg = max(erg, abs(fl(y[0, 0xBC]) / fl(x[0, 0xBC]) - 1))
                    for c in (1, 2):
                        for reg in (0xB4, 0xB8):              # op alle drie de hoeken; een heel aantal herhalingen verschil mag, als het voor de hele driehoek hetzelfde is
                            ver = [op_hoek(x, c, reg, i) - op_hoek(y, c, reg, i) for i in range(3)]; erg = max([erg] + [abs(q - round(ver[0])) for q in ver])
                    ok &= all(x.get((c, 0x30C)) == y.get((c, 0x30C)) for c in (1, 2) if (c, 0x30C) in x and (c, 0x30C) in y)
            # grens: een half punt van een textuur van 64; smalle stroken van vlakbij tot ver weg verliezen dat aan afronding in de hellingen
            meld(ok and max(fout) < .05 and erg < 1 / 128, "muren, blik %d: %d en %d driehoeken, hooguit %.4f punt en %.5f textuur verschil" % (h, len(a), len(b), max(fout or [99]), erg))
        # 4: rondgaan, ook als de chip achterloopt
        k = K(); l = k.l; textuur(k, 1, 64, 64); l.glTexEnvf(0, 0, 0x1E01); k.verwerk(); van = len(driehoeken(k.m.uit)); k.traag = 500
        for i in range(9000): l.glBegin(9); [l.glVertex3f(x, y, 0) for x, y in ((0, 0), (.5, 0), (.5, .5), (0, .4 + i / 1e5))]; l.glEnd()
        k.traag = 0; k.verwerk(); t = driehoeken(k.m.uit)[van:]; meld(len(t) == 18000 and k.ronden >= 2, "de rij gaat %d keer rond en alle %d driehoeken komen aan" % (k.ronden, len(t)))
    sys.exit(not goed)


if __name__ == "__main__": main()
