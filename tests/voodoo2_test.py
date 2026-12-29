#!/usr/bin/env python3
"""Toetst wat de Voodoo 2 meer heeft dan de Voodoo 1. Zonder argumenten: pc/voodoo2_voor.sv (pakketten en driehoeken) in Icarus naast tools/voodoo2_model.py.

  python3 tests/voodoo2_test.py --zsst <map>   de hele kaart met zSST in Verilator 5: opdrachten via de CMDFIFO, een vlak met twee texturen, tellen van de textuureenheden
  python3 tests/voodoo2_test.py --sprong <map> [bus]   tekent hetzelfde met en zonder het overslaan van lege punten: het hele geheugen moet gelijk zijn. bus: een eigen busbestand
zSST wordt niet meegeleverd. $VERILATOR kiest de Verilator."""
import os, random, re, shutil, subprocess, sys, tempfile
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
import voodoo2_model as M
import voodoo_demo as V
goed = True


def meld(ok, t):
    global goed; goed &= bool(ok); print(("OK    " if ok else "FOUT  ") + t)


def velden(m, gepakt):
    """Woorden per hoekpunt."""
    return 2 + (gepakt and m & 3 != 0) + (0 if gepakt else 3 * (m & 1) + (m >> 1 & 1)) + (m >> 2 & 1) + (m >> 3 & 1) + (m >> 4 & 1) + 2 * (m >> 5 & 1) + (m >> 6 & 1) + 2 * (m >> 7 & 1)


def opdrachten(z, aantal):
    """Een willekeurige stroom: losse registers, dan pakketten van alle soorten, af en toe een sprong naar het begin."""
    w = random.Random(z); g = lambda s: M.bits(M.F(w.choice((w.uniform(-s, s), w.randrange(-8, 640), w.uniform(0, 1), 0)))); wo = lambda: w.getrandbits(32)
    o = [("W", 0x210, 1), ("W", 0x400000 | 0x1234, wo()), ("W", 0x800000 | 0x40, wo())] + [("W", 0x264 + 4 * i, 0) for i in range(15) if i != 2]
    for d in range(12):                                      # driehoeken via losse registers
        o += [("W", 0x260, w.getrandbits(8) | w.getrandbits(4) << 16)]
        for p in range(w.randrange(3, 7)):
            o += [("W", 0x264 + 4 * i, wo() if i == 2 else g(600)) for i in range(15) if i < 2 or w.random() < .7] + [("W", 0x2A4 if p == 0 else 0x2A0, 1)]
    o += [("R", 0x1E8, 0), ("R", 0x214, 0), ("R", 0x25C, 0)] + [("W", a, x) for a, x in M.aanzetten()] + [("R", 0x24C, 0), ("W", 0x128, 1), ("W", 0x104, 5), ("W", 0x218, 77)]
    pk = []; plek = 0
    def zend(l):
        nonlocal plek
        o.extend(("W", a, x) for a, x in M.stroom(l, plek)); plek += 4 * len(l)
    for _ in range(aantal):
        s = w.randrange(10)
        if s == 0: zend([0])
        elif s == 1: zend(M.pakket1(w.choice((0x41, 0x24, 0x98, 0xB0)), [wo() for _ in range(w.randrange(1, 6))], w.randrange(8), w.random() < .8))
        elif s == 2: zend([4 | (0x44 | w.randrange(8) << 8) << 3 | 0x2A51 << 15 | 2 << 29] + [wo() for _ in range(bin(0x2A51).count("1") + 2)])
        elif s == 3: zend([2 | 0x7FFF << 3] + [wo() for _ in range(15)])
        elif s == 4:
            n = w.randrange(1, 9); zend([5 | n << 3 | w.choice((2, 3)) << 30 | w.getrandbits(8) << 22, w.randrange(1 << 21) << 2] + [wo() for _ in range(n)])
        else:
            m = w.getrandbits(8); gp = w.random() < .5; n = w.randrange(3, 13); punten = []
            for _ in range(n):
                p = [M.bits(M.F(w.randrange(0, 640 * 16) / 16)), M.bits(M.F(w.randrange(0, 480 * 16) / 16))]
                if gp and m & 3: p.append(wo())
                p += [g(300) for _ in range(velden(m, gp) - len(p))]; punten.append(p)
            zend(M.pakket3(punten, m, w.choice((0, 1, 1, 2)), w.getrandbits(4), gp, w.choice((0, 0, 3))))
        if w.random() < .05: zend([0 | 3 << 3 | (0x300 << 12 >> 2) << 6]); plek = 0
    return o + [("W", 0x24C, 0), ("W", 0x104, 9), ("R", 0x1E8, 0)]


def voor():
    with tempfile.TemporaryDirectory() as d:
        p = d + "/t"; subprocess.run(["iverilog", "-g2012", "-o", p] + [os.path.join(R, "pc", f) for f in ("tb_voodoo2_voor.sv", "voodoo2_voor.sv")], check=True)
        pr = []
        for z, traag in ((1, 0), (2, 4), (3, 7), (4, 0)):
            o = opdrachten(z, 400); m = M.Voor(); wil = []
            for s, a, x in o:
                if s == "W": m.schrijf(a, x); wil += ["%06x %x %08x" % q for q in m.uit]; m.uit = []
                else: r = a >> 2; wil.append("lees %06x %08x" % (a, {0x7A: m.ptr, 0x97: m.n_dr, 0x93: m.reg.get(0x93, 0)}.get(r, 0xA5000000 | a)))
            wil.append("ptr %06x" % m.ptr); open("%s/in%d" % (d, z), "w").write("".join("%s %x f %x\n" % q for q in o))
            pr.append((z, traag, wil, m.n_dr, subprocess.Popen(["vvp", p, "+in=%s/in%d" % (d, z), "+uit=%s/uit%d" % (d, z), "+traag=%d" % traag, "+zaad=%d" % z], stdout=subprocess.PIPE, text=True)))
        for z, traag, wil, n, q in pr:
            u = q.communicate()[0].split("\n")[0]; g = open("%s/uit%d" % (d, z)).read().split("\n")[:-1]
            uit_ = lambda l: ([x for x in l if x[0] == "l"], [x for x in l if x[0] != "l"])   # een eigen register antwoordt soms voordat het vorige bij de chip is
            g, wil = (sum(uit_(x), []) for x in (g, wil)); f = next((i for i, (a, b) in enumerate(zip(g, wil)) if a != b), None)
            meld(g == wil and n > 100, "pakketten en driehoeken naast het rekenmodel: %d schrijfacties, %d driehoeken, chip %d/8 bezet (%s)" % (len(wil), n, traag, u))
            if g != wil: print("      eerste verschil bij %s van %d en %d:" % (f, len(g), len(wil)), g[f - 2:f + 3] if f is not None else "", wil[f - 2:f + 3] if f is not None else "")


# ---------------------------------------------------------------- de hele kaart
def licht(s, t):
    """De tweede textuur: een zacht verloop, in 565."""
    return (31 - s // 4) << 11 | (63 - t // 2) << 5 | (15 + (s + t) // 8)


def breed(c): r, g, b = c >> 11, c >> 5 & 63, c & 31; return r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2


VLAK = [(420, 40, 20000, 1.0, (255, 0)), (60, 200, 20000, 1 / 3.0, (0, 0)), (500, 440, 20000, 1 / 1.6, (255, 255)), (100, 450, 20000, 1 / 1.3, (128, 255))]     # x, y, z, 1/W, S en T; de laatste maakt er een strip van
TWEEDE = lambda st: (255 - st[1], st[0] * .5 + 30)           # S en T van de tweede textuur
MENG = V.MODUS & ~(1 << 12) | 1 << 14 | 1 << 17              # uitkomst van de tweede eenheid x eigen kleur
MENG = MENG & ~(1 << 18)


def punten():
    f = lambda x: M.bits(M.F(x))
    return [[f(x), f(y), f(z), f(w), f(s * w), f(t * w), f(TWEEDE((s, t))[0] * w), f(TWEEDE((s, t))[1] * w)] for x, y, z, w, (s, t) in VLAK]


def verwacht():
    """Beeld van de twee driehoeken: kleur en zekerheid per punt."""
    k = [breed_naar(0x00102040)] * (V.B * V.H); zeker = [True] * len(k)
    for i, d in enumerate(((0, 1, 2), (1, 2, 3))):
        (x0, y0, _, w0, s0), (x1, y1, _, w1, s1), (x2, y2, _, w2, s2) = (VLAK[j] for j in d); opp = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        for y in range(max(0, min(y0, y1, y2) - 1), max(y0, y1, y2) + 1):
            for x in range(min(x0, x1, x2) - 1, max(x0, x1, x2) + 1):
                px, py = x + .5, y + .5; b1 = ((px - x0) * (y2 - y0) - (x2 - x0) * (py - y0)) / opp; b2 = ((x1 - x0) * (py - y0) - (px - x0) * (y1 - y0)) / opp; b0 = 1 - b1 - b2
                m = min(b0, b1, b2)
                if m < -.01: continue
                w = b0 * w0 + b1 * w1 + b2 * w2; st = [(b0 * s0[j] * w0 + b1 * s1[j] * w1 + b2 * s2[j] * w2) / w for j in (0, 1)]; q = [g / 4 for g in (*st, *TWEEDE(st))]; n = y * V.B + x
                if n >= len(k): continue
                if m < .01 or not all(.06 < g % 1 < .94 or g < -.06 or g > V.N for g in q): zeker[n] = False
                if m >= 0:
                    e = [min(V.N - 1, max(0, int(g // 1))) for g in q]; c = [a * (b + 1) >> 8 for a, b in zip(breed(licht(e[2], e[3])), breed(V.textuur(e[0], e[1])))]; k[n] = c[0] >> 3 << 11 | c[1] >> 2 << 5 | c[2] >> 3
    return k, zeker


def breed_naar(c): return (c >> 19 & 31) << 11 | (c >> 10 & 63) << 5 | c >> 3 & 31


def busregels():
    """Opstarten zoals Glide: eerst los de eenheden tellen, dan de rest door de CMDFIFO."""
    w = lambda a, d: "W M %x f %x" % (V.VEN + a, d); o = V.pci(); klok = ["S M %x 380 0" % V.VEN]
    o += [w(a, d) for a, d in V.init()] + [w(0x240 + 8, 0)]
    # tellen: trexInit1 bit 18, met een vlak van een hele driehoek zoals in info.c; het beeld lezen we terug
    vlak = [w(a, d) for a, d in ((0x110, 1 << 9), (0x114, 0), (0x104, 1 | 1 << 27), (0x300, 0xD << 8), (0x304, 0), (0x8, 0), (0xC, 0), (0x10, 36 << 4), (0x14, 0), (0x18, 0), (0x1C, 36 << 4), (0x34, 0), (0x38, 0), (0x3C, 0), (0x54, 1 << 18), (0x58, 0), (0x5C, 0), (0x74, 0), (0x78, 1 << 18), (0x7C, 0), (0x80, 0))]
    for keus in (0, 5 << 23): o += [w(0x320 | 1 << 11, 1 << 18 | keus)] + vlak + klok + ["R M %x f 0" % (V.VEN + 0x400000 + 2048 * 4 + 8)]
    o += [w(0x320, 0)] + [w(a, d) for a, d in V.init()]
    for eenheid, tex in ((0, V.textuur), (1, licht)):
        c = 2 << eenheid; o += [w(0x300 | c << 10, V.MODUS if eenheid else MENG), w(0x304 | c << 10, 8 | 8 << 6), w(0x30C | c << 10, 0)]
        if eenheid == 0: o += [w(0x800000 | 2 << 17 | t << 9 | s << 1, tex(s + 1, t) << 16 | tex(s, t)) for t in range(V.N) for s in range(0, V.N, 2)]
    o += [w(a, d) for a, d in M.aanzetten()]
    pk = [x for t in range(V.N) for x in M.pakket5(1 << 21 | 2 << 17 | t << 9, [licht(s + 1, t) << 16 | licht(s, t) for s in range(0, V.N, 2)])]     # textuur voor de tweede eenheid, als pakketten
    pk += M.pakket4({0x44: V.ACHTER, 0x41: V.PAD_T}) + M.pakket3(punten(), 0b10110000 | 1 << 2 | 0, 1, 0) + M.pakket1(0x4A, [1])
    o += [w(a, d) for a, d in M.stroom(pk[:-2])] + [w(0x128, 1)] + ["R M %x f 0" % V.VEN] + [w(a, d) for a, d in M.stroom(pk[-2:], 4 * len(pk) - 8)]
    return o + ["S M %x 70000380 0" % V.VEN, "Z M 0 0 1", "R M %x f 0" % (V.VEN + 0x1E8), "R M %x f 0" % (V.VEN + 0x1F4), "R M %x f 0" % (V.VEN + 0x25C), "R M %x f 0" % (V.VEN + 0x240), "R M %x f 0" % (V.VEN + 0x248), "W I cf8 f %x" % (1 << 31 | 10 << 11), "R I cfc f 0"], 0x300000 + 4 * len(pk)


def bouw(z, d, top="tb_voodoo", eigen=("tb_voodoo.sv",), extra=(), een=False):
    """De kaart met zSST vertalen; een = als Voodoo 1."""
    os.environ["VOODOO2"] = "" if een else "1"; sys.path.insert(0, os.path.join(R, "pc")); import zsst_herstel
    f = [os.path.join(z, x) for x in re.findall(r"\S+\.sv", re.search(r"^RTL :=(.*?)\n\n", open(os.path.join(z, "Makefile")).read(), re.S | re.M)[1])]
    for n in zsst_herstel.lijst():
        i = [k for k, x in enumerate(f) if x.endswith(n)][0]; t = zsst_herstel.herstel(n, open(f[i]).read()); f[i] = d + "/" + os.path.basename(n); open(f[i], "w").write(t)
    f += [os.path.join(R, "pc", x) for x in ("voodoo_lod.sv",) + (() if een else ("voodoo2_tmus.sv", "voodoo2_voor.sv")) + ("voodoo_host.sv", "voodoo.sv") + tuple(eigen)]
    r = subprocess.run([os.environ.get("VERILATOR", "verilator"), "-j", "8", "-O3"] + ([] if een else ["-DVOODOO2"]) + ["-Wno-fatal", "-Wno-lint", "-Wno-style", "--top-module", top, "-Mdir", d + "/obj"] + (list(extra) or ["--binary", "--timing", "-o", "tb"]) + f, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if r.returncode: print("\n".join(x for x in r.stdout.split("\n") if "Error" in x)[:3000]); raise SystemExit("bouwen mislukt")


def schijf():
    """tools/voodoo2_schijf.py op een nagemaakt stukje: alleen vakje 32 van de gammatabel verandert, en maar een keer."""
    import voodoo2_schijf as s
    e = b"voor" + s.OUD + b"na"; n = s.dxe(e)
    meld(len(s.OUD) == 12 and n == b"voor" + s.OUD[:8] + b"\xff\xff\xff\x20" + b"na", "herstel van Glide: vakje 32 van de gammatabel wordt FFFFFF")
    try: s.dxe(n); meld(False, "een onbekende Glide wordt geweigerd")
    except SystemExit: meld(True, "een onbekende Glide wordt geweigerd")


def sprong():
    """De regels die zsst_herstel.py in zSST zet, los in Icarus: na een sprong van acht mag er nooit een punt binnen de driehoek overgeslagen zijn."""
    sys.path.insert(0, os.path.join(R, "pc")); import zsst_herstel
    w = random.Random(59); l = []
    for k in range(400):
        g = w.choice((3, 20, 200, 2047)); m = [w.randrange(-g, 640 + g) * 16 + w.randrange(16) for _ in "xy"]; p = [[max(-32768, min(32767, c + w.randrange(-g * 16, g * 16 + 1))) for c in m] for _ in "abc"]
        if k % 7 == 0: p[1][1] = p[0][1]                      # een zijde die precies vlak ligt
        if k % 11 == 0: p[2][0] = p[1][0]                     # of precies recht
        if k % 13 == 0: p[2] = [2 * b - a for a, b in zip(*p[:2])] if max(map(abs, p[0] + p[1])) < 8000 else p[2]      # of een driehoek zonder oppervlak
        opp = (p[1][0] - p[0][0]) * (p[2][1] - p[0][1]) - (p[2][0] - p[0][0]) * (p[1][1] - p[0][1]); x, y = p[w.randrange(3)]
        for q in (w.randrange(3) for _ in range(4)): l.append("%d %d %d %d %d %d %d %d" % (*p[0], *p[1], *p[2], opp < 0, y // 16 + w.randrange(-2, 3) + (p[q][1] - y) // 32))
    with tempfile.TemporaryDirectory() as d:
        open(d + "/in", "w").write("\n".join(l) + "\n")
        open(d + "/t.sv", "w").write("""module t; logic signed [16:0] ax, ay, bx, by, cx, cy; logic signed [37:0] edge_ab, edge_bc, edge_ca, ver_ab, ver_bc, ver_ca; logic triangle_negative, sprong, binnen; logic signed [17:0] sx, sy;
    integer f, x, y, x0, n = 0, sla = 0, fout = 0, in = 0; integer vrij;
    always_comb begin
        edge_ab = ((sx - ax) * (by - ay)) - ((sy - ay) * (bx - ax)); edge_bc = ((sx - bx) * (cy - by)) - ((sy - by) * (cx - bx)); edge_ca = ((sx - cx) * (ay - cy)) - ((sy - cy) * (ax - cx));
        binnen = triangle_negative ? edge_ab >= 0 && edge_bc >= 0 && edge_ca >= 0 : edge_ab <= 0 && edge_bc <= 0 && edge_ca <= 0;
""" + zsst_herstel.SPRONG + """    end
    initial begin f = $fopen("%s/in", "r");
        while ($fscanf(f, "%%d %%d %%d %%d %%d %%d %%d %%d", ax, ay, bx, by, cx, cy, triangle_negative, y) == 8) begin
            x0 = ax < bx ? ax : bx; if (cx < x0) x0 = cx; x0 = (x0 + 7) >>> 4; vrij = -1000000; sy = y * 16 + 8; n++;
            for (x = x0; x < x0 + 700; x++) begin sx = x * 16 + 8; #1; if (binnen) begin in++; if (x < vrij) fout++; end if (sprong) begin sla++; if (x + 8 > vrij) vrij = x + 8; end end
        end
        $display("%%0d lijnen, %%0d punten binnen, %%0d sprongen, %%0d fout", n, in, sla, fout); $finish; end
endmodule""" % d)
        r = subprocess.run(["iverilog", "-g2012", "-o", d + "/t", d + "/t.sv"]); u = subprocess.run(["vvp", d + "/t"], stdout=subprocess.PIPE, text=True).stdout if r.returncode == 0 else ""
    m = re.search(r"(\d+) lijnen, (\d+) punten binnen, (\d+) sprongen, (\d+) fout", u); meld(m and m[1] == "1600" and int(m[2]) > 50000 and int(m[3]) > 100000 and m[4] == "0", "lege punten overslaan raakt nooit een punt van de driehoek: " + (m[0] if m else "liep niet af"))


def plaat():
    """Busregels: willekeurige driehoeken, groot, klein, dun en half buiten beeld, met diepte, menging, stippels, textuur en omgekeerde y."""
    w = random.Random(2059); o = V.pci() + ["W M %x f %x" % (V.VEN + a, d) for a, d in V.init() + [(0x300, V.MODUS)] + V.texturen()]
    for k in range(600):
        g = w.choice((4, 12, 40, 40, 160)) if k % 40 else 600; m = w.randrange(-20, 660), w.randrange(-20, 500); f = lambda c: max(-900, min(1500, c + w.randrange(-g * 16, g * 16 + 1) / 16))
        h = sorted([V.hoek(f(m[0]), f(m[1]), [w.randrange(256) for _ in "rgb"], w.randrange(65536), w.choice((1.0, 1.5, 3.0)), (w.randrange(256), w.randrange(256))) for _ in "abc"], key=lambda p: p[1])
        if k % 9 == 0: h[1] = (h[1][0], h[0][1], h[1][2])     # vlakke bovenkant
        if (h[0][0] - h[1][0]) * (h[1][1] - h[2][1]) == (h[1][0] - h[2][0]) * (h[0][1] - h[1][1]): continue
        fbz = V.ACHTER | (k % 5 == 0) << 17 | (k % 6 == 0) << 2 | (k % 8 == 0) << 12
        o += ["W M %x f %x" % (V.VEN + a, d) for a, d in [(0x110, fbz), (0x104, w.choice((V.PAD_T, V.PAD_K))), (0x10C, w.choice((0, 0, 1 << 4 | 4 << 8))), (0x140, w.getrandbits(32))] + V.driehoek(h)[0]]
        if k % 25 == 0: o.append("S M %x 380 0" % V.VEN)
    return o + ["S M %x 70000380 0" % V.VEN]


def vergelijk_sprong(z, bus=None):
    with tempfile.TemporaryDirectory() as d:
        soorten = [(een, zonder) for een in ((False,) if bus else (False, True)) for zonder in (False, True)]; import importlib, zsst_herstel
        if not bus: bus = d + "/bus"; open(bus, "w").write("\n".join(plaat()) + "\n")
        pr = []
        for i, (een, zonder) in enumerate(soorten):
            os.environ["ZONDER_SPRONG"] = "1" if zonder else ""; os.environ["VOODOO2"] = "" if een else "1"; importlib.reload(zsst_herstel); os.mkdir("%s/%d" % (d, i)); bouw(z, "%s/%d" % (d, i), een=een)
            pr.append(subprocess.Popen(["%s/%d/obj/tb" % (d, i), "+bus=" + bus, "+uit=%s/uit%d" % (d, i), "+mem=%s/mem%d" % (d, i), "+half=10"], stdout=subprocess.PIPE, text=True))
        u = [q.communicate()[0] for q in pr]
        if not all("Voodoo bezig" in x for x in u): meld(False, "de testbank liep niet af: " + " | ".join(x[-200:] for x in u)); return
        u = [int(re.search(r"Voodoo bezig (\d+)", x)[1]) for x in u]; mem = [open("%s/mem%d" % (d, i)).read() for i in range(len(pr))]
        for i in range(0, len(pr), 2):
            n = sum(a != b for a, b in zip(mem[i].split(), mem[i + 1].split())); leeg = mem[i].lower().count("f81f" * 4)
            meld(n == 0 and len(mem[i]) == len(mem[i + 1]) and u[i] < u[i + 1], "Voodoo %d met en zonder overslaan: %d woorden verschillen; bezig %d tegen %d klokken (%.0f%%), %d woorden nooit beschreven" % (1 if soorten[i][0] else 2, n, u[i], u[i + 1], 100 * u[i] / u[i + 1], leeg))


def kaart(z, plaatje=None):
    with tempfile.TemporaryDirectory() as d:
        bouw(z, d); regels, ptr = busregels(); open(d + "/bus", "w").write("\n".join(regels) + "\n")
        pr = [subprocess.Popen([d + "/obj/tb", "+bus=%s/bus" % d, "+uit=%s/uit%d" % (d, i), "+mem=%s/mem%d" % (d, i), "+half=" + h], stdout=subprocess.PIPE, text=True) for i, h in enumerate(("9.7", "5.3"))]
        wil, zeker = verwacht()
        for i, q in enumerate(pr):
            u = q.communicate()[0]; print("      " + " | ".join(u.split("\n")[:3])); g = [int(x, 16) for x in open("%s/uit%d" % (d, i))]
            c = [breed(x & 0xFFFF) for x in g[:2]]; meld(c[0][2] & 0xF8 == 0xD0 and c[1][1] == 0 and len(g) == 9, "de textuureenheden melden zich: %s" % [hex(x) for x in g[:2]])
            meld(g[2] >> 28 & 7 == 1, "een losse swapbufferCMD telt als wachtende wissel (%d)" % (g[2] >> 28 & 7))
            meld(g[3:6] + g[8:] == [ptr, 0, 2, 0x0002121A], "leeswijzer, diepte, aantal driehoeken en PCI-nummer: %s" % [hex(x) for x in g[3:6] + g[8:]])
            meld(0 < g[6] >> 16 < 200 and g[6] & 0xFFF < 525 and g[7] & 0x1800, "plaats van de beeldstraal en het beeldscherm: %x %x" % (g[6], g[7]))
            w = [x for x in open("%s/mem%d" % (d, i)).read().split() if x[0] not in "@/"]; b = V.MAAT * 4096 >> 3; k = [int(x[j:j + 4], 16) for x in w[b:b + V.B * V.H // 4] for j in (0, 4, 8, 12)]
            if plaatje: V.png(k, "%s.%d.png" % (plaatje, i)); V.png(wil, plaatje + ".wil.png")
            f = [j for j in range(len(k)) if zeker[j] and k[j] != wil[j]]
            meld(not f and sum(zeker) > 240000, "vlak met twee texturen, opgezet door de chip: %d van de %d zekere punten verschillen" % (len(f), sum(zeker)))
            if f: print("      eerste:", [(j % V.B, j // V.B, hex(k[j]), hex(wil[j])) for j in f[:6]])


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["--zsst"]: kaart(*a[1:3])
    elif a[:1] == ["--sprong"]: sys.path.insert(0, os.path.join(R, "pc")); vergelijk_sprong(*a[1:3])
    elif shutil.which("iverilog"): schijf(); sprong(); voor()
    else: print("OVERGESLAGEN: geen Icarus")
    sys.exit(not goed)
