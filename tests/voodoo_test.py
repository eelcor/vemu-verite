#!/usr/bin/env python3
"""Toetst de Voodoo-kaart. Zonder argumenten: de PCI-kant en de geheugenbrug (pc/voodoo_host.sv) in Icarus, met vier klokverhoudingen.

  python3 tests/voodoo_test.py --zsst <map>           bouwt pc/tb_voodoo.sv met zSST in Verilator 5 en vergelijkt het proefbeeld met het rekenmodel
  python3 tests/voodoo_test.py --niveau <map> [oud]   alleen de keuze van het textuurniveau; oud neemt het niveau zoals zSST het berekent, dan hoort hij te falen
  python3 tests/voodoo_test.py --mem mem.txt          vergelijkt alleen een geheugeninhoud, van tb_voodoo of van de hele pc
  python3 tests/voodoo_test.py --bord uit [beeld.png] idem, na de JPEG-encoder van het bord (tb_1768dos met +voodoo)
zSST (github.com/nand2mario/zSST) wordt niet meegeleverd. $VERILATOR kiest de Verilator.
"""
import collections, os, re, shutil, subprocess, sys, tempfile
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
import voodoo_demo as V
goed = True


def meld(ok, t):
    global goed; goed &= bool(ok); print(("OK    " if ok else "FOUT  ") + t)


def host():
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, "t"); subprocess.run(["iverilog", "-g2012", "-o", p] + [os.path.join(R, "pc", f) for f in ("tb_voodoo_host.sv", "voodoo_host.sv")], check=True)
        l = [("9.7", 1), ("7.5", 2), ("5.0", 3), ("3.1", 4)]
        pr = [subprocess.Popen(["vvp", p, "+half=" + h, "+zaad=%d" % z], stdout=subprocess.PIPE, text=True) for h, z in l]
        for (h, z), q in zip(l, pr):
            u = q.communicate()[0]; m = re.search(r"(\d+) antwoorden, (\d+) fout", u)
            meld(m and m[2] == "0" and u.count("OK ") == 27, "PCI-kant en geheugenbrug, chip op %.0f MHz: %s" % (500 / float(h), m[0] if m else "liep niet af"))
            if not m or m[2] != "0": print(u)
        if shutil.which("yasm"):                             # het x86-programma: past het in de ROM
            V.tabel(d + "/voodoo.inc"); r = subprocess.run(["yasm", "-f", "bin", "-I", d + "/", "-o", d + "/rom", os.path.join(R, "pc", "voodoo_demo.asm")])
            meld(r.returncode == 0 and os.path.getsize(d + "/rom") == 65536, "pc/voodoo_demo.asm geeft een ROM van 64 KB")


def beeld(naam, basis=0, plaatje=None):
    w = open(naam).read().split(); w = [x for x in w if not x.startswith(("@", "//"))]; b = basis + V.MAAT * 4096 >> 3
    vergelijk([int(x[i:i + 4], 16) for x in w[b:b + V.B * V.H // 4] for i in (0, 4, 8, 12)], plaatje)


def bord(naam, plaatje=None):
    """Uitvoer van fpga1768/tb_1768dos.sv met +voodoo: het beeld zoals de Voodoo het schreef, en wat er na de encoder van over is."""
    import io, math, mjpeg
    from PIL import Image, ImageChops, ImageStat
    d = open(naam, "rb").read(); kop, d = d.split(b"\n", 1); b, h, n = map(int, kop.split()); r = 2 * b * h
    meld((b, h, len(d)) == (V.B, V.H, r + n), "beeld van %dx%d en een stroom van %d bytes" % (b, h, n)); vergelijk([d[i] << 8 | d[i + 1] for i in range(0, r, 2)])
    na = Image.open(io.BytesIO(mjpeg.jpeg(d[r:], b, h, mjpeg.kwant(80)))); na.load(); na = na.convert("RGB")
    if plaatje: na.save(plaatje)
    wat = Image.new("RGB", (b, h)); wat.putdata([((v >> 11) * 255 // 31, (v >> 5 & 63) * 255 // 63, (v & 31) * 255 // 31) for v in V.model()[0]])
    f = sum(x * x for x in ImageStat.Stat(ImageChops.difference(wat, na)).rms) / 3; db = 10 * math.log10(65025 / max(f, 1e-9))
    meld(db > 28, "het beeld na de JPEG-encoder naast het rekenmodel: %.1f dB" % db)


def vergelijk(k, plaatje=None):
    if plaatje: V.png(k, plaatje)
    m, zeker = V.model(); n = sum(zeker); f = [i for i in range(len(m)) if zeker[i] and m[i] != k[i]]
    meld(not f and n > 285000, "proefbeeld: %d van de %d punten die het model zeker weet verschillen (%d randpunten niet meegeteld)" % (len(f), n, len(m) - n))
    if f: print("      eerste:", [(i % V.B, i // V.B, hex(k[i]), hex(m[i])) for i in f[:6]])
    rand = sum(k[i] == 0xF81F for i in range(len(k)) if not zeker[i]); meld(not rand, "geen punten die nooit geschreven zijn")


MERK = 0x12345678
def schrijf():
    """Een merk in het voorste beeld: daar te lezen, achter niet; dan de oude inhoud terug, en hetzelfde merk achter. Het achterste beeld wordt verder niet vergeleken."""
    m = V.model()[0]; y = 5; x = 2; a = V.VEN + 0x400000 + y * 2048 + x * 2; f, b = 0, 1 << 4 | 1 << 6; oud = m[y * V.B + x + 1] << 16 | m[y * V.B + x]
    o = lambda k, w: "W M %x f %x" % (k, w)
    return [o(V.VEN + 0x114, f), o(a, MERK), "R M %x f 0" % a, o(V.VEN + 0x114, b), "R M %x f 0" % a, o(V.VEN + 0x114, f), o(a, oud), o(V.VEN + 0x114, b), o(a, MERK), o(V.VEN + 0x114, f), "R M %x f 0" % a, o(V.VEN + 0x114, b), "R M %x f 0" % a]


def niveau(z, oud=False):
    """Het textuurniveau naast de formule: log2 van de grootste echte verandering van S en T per punt + bijstelling, tussen de grenzen uit tLOD. Ook ver van S = T = 0 en op
    schuine vlakken, waar S/W vooral verandert doordat de afstand verandert. oud: zonder de bijdrage van 1/W af te trekken (zSST f0d0e79 met alleen het eerste herstel)."""
    import math, random
    sys.path.insert(0, os.path.join(R, "pc")); import zsst_herstel
    v = os.environ.get("VERILATOR", "verilator"); w = random.Random(49); regels, wil = [], []
    while len(regels) < 4000:
        k = len(regels); q = int(2 ** w.uniform(16, 30)); persp = k % 5 > 0; f = q / 2 ** 30 if persp else 1; plek = [w.choice((-1, 1)) * 2 ** w.uniform(0, 14) for _ in "ST"]
        h = [w.choice((-1, 1)) * 2 ** w.uniform(-4, 6) for _ in range(4)]; dw = [int(q * w.uniform(-.05, .05)) if k % 3 else 0 for _ in "xy"]     # S, T langs x; S, T langs y; 1/W langs x en y
        st = [round(x * f * 2 ** 18) for x in plek]; g = [round((h[2 * r + c] * f + (plek[c] * dw[r] / 2 ** 30 if persp else 0)) * 2 ** 18) for r in (0, 1) for c in (0, 1)]
        if max(map(abs, st + g)) >= 2 ** 31 or min(max(map(abs, h[:2])), max(map(abs, h[2:]))) * f * 2 ** 18 < 64: continue      # past niet in de registers, of verdwijnt in hun afronding
        bij = w.randrange(-8, 9); laag, hoog = w.choice(((0, 32), (8, 32), (0, 20)))
        regels.append("%d %d %d %d %d %d %d %d %d %x %x" % (*st, q, *g, *dw, persp, (bij & 63) << 12 | hoog << 6 | laag))
        wil.append(min(max(math.log2(max(math.hypot(*h[:2]), math.hypot(*h[2:]))) + bij / 4, laag / 4), hoog / 4))
    with tempfile.TemporaryDirectory() as d:
        n = "tmu/sst1_tmu_front_staged.sv"; open(d + "/f.sv", "w").write(zsst_herstel.herstel(n, open(os.path.join(z, n)).read())); open(d + "/in", "w").write("\n".join(regels) + "\n")
        subprocess.run([v, "--binary", "--timing", "-j", "4", "-Wno-fatal", "-Wno-lint", "-Wno-style", "--top-module", "tb_voodoo_lod", "-Mdir", d + "/obj", "-o", "tb", os.path.join(z, "generated/sst1_tmu_tables_pkg.sv"), d + "/f.sv",
                        os.path.join(R, "pc/voodoo_lod.sv"), os.path.join(R, "pc/tb_voodoo_lod.sv")], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        g = [int(x) / 256 for x in re.findall(r"OUD (\d+)" if oud else r"LOD (\d+)", subprocess.run([d + "/obj/tb", "+in=" + d + "/in"], stdout=subprocess.PIPE, text=True).stdout)]
    a = sorted(abs(x - y) for x, y in zip(g, wil)) or [99]
    meld(len(g) == len(wil) and a[-1] < .06, "het textuurniveau: %d punten naast de formule, grootste afwijking %.3f niveau, midden %.3f" % (len(g), a[-1], a[len(a) // 2]))


def chip(z):
    v = os.environ.get("VERILATOR", "verilator")
    f = [os.path.join(z, x) for x in re.findall(r"\S+\.sv", re.search(r"^RTL :=(.*?)\n\n", open(os.path.join(z, "Makefile")).read(), re.S | re.M)[1])]
    sys.path.insert(0, os.path.join(R, "pc")); import zsst_herstel
    with tempfile.TemporaryDirectory() as d:
        for n in zsst_herstel.HERSTEL:
            i = [k for k, x in enumerate(f) if x.endswith(n)][0]; t = zsst_herstel.herstel(n, open(f[i]).read()); f[i] = d + "/" + os.path.basename(n); open(f[i], "w").write(t)
        clut = [[min(255, round(255 * (min(255, 8 * k) / 255) ** (1 / g))) for g in (1.7, 1.3, 2.2)] for k in range(33)]      # drie verschillende krommen, zoals Glide ze met clutData (228) zet
        subprocess.run([v, "--binary", "--timing", "-j", "8", "-O3", "-Wno-fatal", "-Wno-lint", "-Wno-style", "--top-module", "tb_voodoo", "-Mdir", d + "/obj", "-o", "tb"] + f +
                       [os.path.join(R, "pc", x) for x in ("voodoo_lod.sv", "voodoo_host.sv", "voodoo.sv", "tb_voodoo.sv")], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        open(d + "/bus", "w").write("\n".join(V.bus() + V.lezen() + schrijf() + ["W M %x f %x" % (V.VEN + 0x228, k << 24 | r << 16 | g << 8 | b) for k, (r, g, b) in enumerate(clut)]) + "\n")
        pr = [(h, subprocess.Popen([d + "/obj/tb", "+bus=%s/bus" % d, "+uit=%s/uit%d" % (d, i), "+mem=%s/mem%d" % (d, i), "+gam=%s/gam%d" % (d, i), "+half=" + h], stdout=subprocess.PIPE, text=True)) for i, h in enumerate(("9.7", "7.1"))]
        # Wissel op de terugslag en geef meteen een driehoek, zonder opdracht die zelf al op rust wacht: het groene vlak moet ongeschonden te zien komen.
        vlak = lambda k: ["W M %x f %x" % (V.VEN + a, w) for a, w in ((0x148, k), (0x124, 0))]
        open(d + "/bus2", "w").write("\n".join(V.bus() + vlak(0x00FF00) + ["W M %x f 1" % (V.VEN + 0x128)] + ["W M %x f %x" % (V.VEN + a, w) for a, w in V.driehoek(V.KLEUR)[0]] + ["S M %x 70000380 0" % V.VEN, "Z M 0 0 2"]) + "\n")
        pr2 = subprocess.Popen([d + "/obj/tb", "+bus=%s/bus2" % d, "+uit=%s/uit9" % d, "+mem=%s/mem9" % d, "+half=9.7"], stdout=subprocess.PIPE, text=True); u = pr2.communicate()[0]
        z2 = int(re.search(r"beeld zicht (\w+)", u)[1], 16); w = [x for x in open(d + "/mem9").read().split() if x[0] not in "@/"]
        heel = collections.Counter(w[z2 >> 3:(z2 >> 3) + V.B * V.H // 4]).most_common(2)
        meld(len(heel) == 1 and heel[0][0].lower() == "07e0" * 4, "tekenen wacht op de beeldwissel: %d van de %d woorden ongeschonden" % (dict(heel).get("07e0" * 4, 0), V.B * V.H // 4))
        for i, (h, q) in enumerate(pr):
            u = q.communicate()[0]; print("      chip op %.0f MHz: %s" % (500 / float(h), " | ".join(x for x in u.split("\n") if x[:6] in ("beeld ", "klokke"))))
            meld("zicht 96000 stap 1280 breed 640 hoog 480 wissels 1 aan 1" in u, "de beeldstand klopt: tweede beeld, 640x480")
            beeld("%s/mem%d" % (d, i)); g = [int(x, 16) for x in open("%s/uit%d" % (d, i))]; m, zeker = V.model()
            # Voorste is het zichtbare beeld, ook na een wissel. zSST zelf (f0d0e79) neemt altijd beeld 0; pc/zsst_herstel.py verandert dat.
            n = len(V.PUNTEN); fout = [sum(zeker[y * V.B + x + j] and (w >> 16 * j & 0xFFFF) != m[y * V.B + x + j] for (x, y), w in zip(V.PUNTEN, h) for j in (0, 1)) for h in (g[:n], g[n:2 * n])]
            meld(len(g) == 2 * n + 4 and fout[0] == 0 and fout[1] > 0, "het venster leest het zichtbare beeld als voorste (%d punten, %d fout) en iets anders als achterste (%d anders)" % (2 * n, *fout))
            meld(g[2 * n] == g[2 * n + 3] == MERK and MERK not in g[2 * n + 1:2 * n + 3], "schrijven via het venster komt in het gekozen beeld")
            u = [int(x, 16) for x in open("%s/gam%d" % (d, i)) if x.strip() and x[0] not in "/@"]
            def kromme(k, j): t, r = divmod(k << 3 | k >> 2, 8); return (clut[t][j] * (8 - r) + clut[t + 1][j] * r) >> 3
            def groen(k): t, r = divmod(k << 2 | k >> 4, 8); return (clut[t][1] * (8 - r) + clut[t + 1][1] * r) >> 3
            meld(u == [kromme(k >> 1, 0) << 16 | groen(k) << 8 | kromme(k >> 1, 2) for k in range(64)], "de gammatabel komt over, met de tussenwaarden (64 kleuren)")


a = sys.argv[1:]
if a[:1] == ["--zsst"]: niveau(a[1]); chip(a[1])
elif a[:1] == ["--niveau"]: niveau(a[1], "oud" in a)
elif a[:1] == ["--bord"]: bord(*a[1:3])
elif a[:1] == ["--mem"]: beeld(a[1], int(a[2], 0) if len(a) > 2 else 0, a[3] if len(a) > 3 else None)
elif shutil.which("iverilog"): host()
else: print("OVERGESLAGEN: geen Icarus")
sys.exit(not goed)
