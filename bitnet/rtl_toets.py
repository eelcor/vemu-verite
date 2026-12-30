#!/usr/bin/env python3
"""Toets voor de ternaire rekenrij bitnet/rtl/rekenrij.sv: bit voor bit tegen maal() uit bitnet/kern.c. Nodig: Icarus Verilog en een C-compiler.

    python3 bitnet/rtl_toets.py            # willekeurige matrices en randgevallen; ook echte lagen als bitnet/model/tinystories-15m.trit er staat
    python3 bitnet/rtl_toets.py --kapot    # bouwt fouten in de RTL en kijkt of de toets ze allemaal vindt
    python3 bitnet/rtl_toets.py --ruimte   # schatting van de ruimte per eenheid met Yosys [A]
"""
import array, concurrent.futures, os, random, re, shutil, struct, subprocess, sys, tempfile, threading, time

HIER = os.path.dirname(os.path.abspath(__file__))
RTL, MODEL = os.path.join(HIER, "rtl", "rekenrij.sv"), os.path.join(HIER, "model", "tinystories-15m.trit")
sys.path.insert(0, os.path.join(HIER, "..", "tools"))
import bitnet_model
CC = os.environ.get("CC", "cc")
TIJD, SIM = [], threading.BoundedSemaphore(8)                               # hooguit acht simulaties tegelijk
NUL = 121                                                                   # vijf keer gewicht 0


class Bouw:
    """Een maat van de rekenrij, vertaald met Icarus."""
    def __init__(s, map, banen, bytes_, maxkol, maxrij, logf=4, rtl=RTL):
        s.banen, s.bytes, s.maxkol, s.maxrij, s.logf, s.L = banen, bytes_, maxkol, maxrij, logf, 5 * bytes_
        s.naam = "%dx%d" % (banen, bytes_); s.map = tempfile.mkdtemp(dir=map); s.prog = s.map + "/v"
        s.sb = (maxkol * 128).bit_length() + 1
        subprocess.run(["iverilog", "-g2012", "-s", "tb_rekenrij", "-o", s.prog] + ["-Ptb_rekenrij.%s=%d" % x for x in
                       (("BANEN", banen), ("BYTES", bytes_), ("MAXKOL", maxkol), ("MAXRIJ", maxrij), ("LOGF", logf))] + [rtl, HIER + "/rtl/tb_rekenrij.sv"], check=True)


class Geval:
    """rijen: per rij ceil(kol/5) bytes, zoals in het .trit-bestand. x None: de vector van het vorige geval. slecht: groepen rijen met een ongeldige byte.
    zelfde: de nieuwe vector komt in de bank die net gebruikt is, dus het laden moet daarop wachten."""
    def __init__(s, rij, kol, rijen, x, y, rommel=None, slecht=()): s.rij, s.kol, s.rijen, s.x, s.y, s.rommel, s.slecht = rij, kol, rijen, x, y, rommel, set(slecht); s.zelfde = bool(rommel) and rommel.random() < .3


def woorden(b, g):
    """Van bestandsvolgorde naar de volgorde van de rekenrij. Plaatsen zonder gewicht krijgen NUL, of rommel als het geval dat vraagt."""
    vul = (lambda: g.rommel.choice((0, 7, 242, 243, 255))) if g.rommel else (lambda: NUL)
    n = -(-g.kol // b.L)
    for r in range(0, g.rij, b.banen):
        for k in range(n):
            w = bytearray()
            for baan in range(r, r + b.banen):
                d = g.rijen[baan][k * b.bytes:(k + 1) * b.bytes] if baan < g.rij else b""
                w += d + bytes(vul() for _ in range(b.bytes - len(d)))
            yield bytes(reversed(w)).hex()


def draai(b, gevallen, hin=0, huit=0, hx=0):
    """Geeft (fouten, klokslagen per matrix van start tot de laatste uitkomst)."""
    d = tempfile.mkdtemp(dir=b.map); bank = 1
    max_ = 5000 + 60 * sum(-(-g.kol // b.L) * (2 + -(-g.rij // b.banen)) for g in gevallen) + 60 * sum(-(-g.rij // b.banen) for g in gevallen)     # ruim: een hangende rij stopt vanzelf
    with open(d + "/g", "w") as fg, open(d + "/x", "w") as fx, open(d + "/w", "w") as fw:
        for g in gevallen:
            nx = 0
            if g.x is not None:
                bank ^= not g.zelfde; r = g.rommel or random.Random(0)
                x = bytes(v & 255 for v in g.x); x += bytes(r.randrange(256) for _ in range(-len(x) % b.L)); nx = len(x) // b.L
                for i in range(nx): fx.write(bytes(reversed(x[i * b.L:(i + 1) * b.L])).hex() + "\n")
            fg.write("%d %d %d %d\n" % (g.rij, g.kol, nx, int(bank)))
            if g.y is not None: fw.writelines(w + "\n" for w in woorden(b, g))
    with SIM: t0 = time.time(); p = subprocess.run(["vvp", "-n", b.prog, "+map=" + d, "+in=%d" % hin, "+uit=%d" % huit, "+xh=%d" % hx, "+max=%d" % max_], capture_output=True, text=True)
    TIJD.append((round(time.time() - t0, 1), b.naam, len(gevallen), hin, huit))
    fout, start, weiger, uit = [], {}, set(), []
    if p.returncode or "EIND" not in p.stdout: fout.append("simulatie stopte te vroeg: " + (p.stdout + p.stderr)[-200:])
    for r in p.stdout.splitlines():
        v = r.split()
        if v[0] == "S": start[int(v[1])] = int(v[2])
        elif v[0] == "M": weiger.add(int(v[1]))
        elif v[0] == "U": uit.append(v[1:])
        elif v[0] != "EIND": fout.append(r)
    verwacht, wie = [], []
    for nr, g in enumerate(gevallen):
        if (g.y is None) != (nr in weiger): fout.append("matrix %d: weigeren klopt niet" % nr)
        for r in range(0, g.rij if g.y is not None else 0, b.banen):
            y = list(g.y[r:r + b.banen]); n = len(y); y += [0] * (b.banen - n)
            verwacht.append((r, (1 << n) - 1, r + b.banen >= g.rij, r // b.banen in g.slecht, y)); wie.append(nr)
    if len(uit) != len(verwacht): fout.append("%d groepen rijen in plaats van %d" % (len(uit), len(verwacht)))
    klok = [0] * len(gevallen)
    for v, (r, m, l, f, y), nr in zip(uit, verwacht, wie):
        klok[nr] = int(v[1]) - start.get(nr, 0)
        if "x" in v[6].lower(): fout.append("matrix %d rij %d: onbekende bits" % (nr, r)); continue
        s = int(v[6], 16); s = [(s >> b.sb * i) & (1 << b.sb) - 1 for i in range(b.banen)]; s = [a - (a >> b.sb - 1 << b.sb) for a in s]
        if (int(v[2]), int(v[3], 16), v[4] == "1", v[5] == "1", s) != (r, m, l, f, y):
            fout.append("matrix %d (%dx%d) rij %d: %s in plaats van %s" % (nr, gevallen[nr].rij, gevallen[nr].kol, r, (v[2:6], s[:4]), (r, m, l, f, y[:4])))
    shutil.rmtree(d)
    return fout, klok


def ref_c(map):
    subprocess.run([CC, "-std=c99", "-O2", "-Wall", "-Wno-unused-function", "-o", map + "/ref", HIER + "/rtl/ref_maal.c"], check=True); return map + "/ref"


def maak(ref, b, zaad):
    """Willekeurige matrices en randgevallen voor deze maat; C rekent de goede uitkomst uit."""
    z = random.Random(zaad); L, B, K, R = b.L, b.banen, b.maxkol, b.maxrij
    t = lambda: z.randrange(-1, 2)
    maten = [(1, 1), (B, L), (B + 1, L + 1), (max(B - 1, 1), max(L - 1, 1)), (2 * B, 2 * L), (3 * B - 1, 2 * L - 3), (2 * B + 1, 5 * (B + 2) + 1), (1, K), (R, 1), (B + 1, K - 1)]
    maten += [(z.randint(1, min(R, 4 * B)), z.randint(1, K)) for _ in range(12)]
    ruw = []
    for rij, kol in maten:
        rij, kol = min(rij, R), min(kol, K)
        ruw.append((rij, kol, [[t() for _ in range(kol)] for _ in range(rij)], [z.randint(-128, 127) for _ in range(kol)], ()))
        if z.random() < .4: ruw.append((rij, kol, [[t() for _ in range(kol)] for _ in range(rij)], None, ()))       # zelfde vector, zoals bij q, k en v
    for w, x in ((1, 127), (1, -128), (-1, 127), (-1, -128), (1, -127), (-1, -127), (0, -128)):                     # uiterste sommen over de volle breedte
        ruw.append((B + 1, K, [[w] * K] * (B + 1), [x] * K, ()))
    ruw.append((B, K, [[1, -1] * (K // 2) + [1] * (K % 2)] * B, [z.choice((-128, 127)) for _ in range(K)], ()))
    for v in range(243, 256):                                                                                      # ongeldige bytes, op een willekeurige plaats
        rij, kol = z.randint(1, min(R, 3 * B)), z.randint(1, K); r, k = z.randrange(rij), z.randrange((kol + 4) // 5)
        w = [[t() for _ in range(kol)] for _ in range(rij)]
        for j in range(5 * k, min(5 * k + 5, kol)): w[r][j] = 0
        ruw.append((rij, kol, w, [z.randint(-128, 127) for _ in range(kol)], ((r, k, v),)))
    z.shuffle(ruw)
    if ruw[0][3] is None: ruw[0] = ruw[0][:3] + ([1] * ruw[0][1],) + ruw[0][4:]
    invoer, uit, x = b"", [], None
    for i, (rij, kol, w, nx, slecht) in enumerate(ruw):
        if nx is None and len(x) < kol: nx = [z.randint(-128, 127) for _ in range(kol)]
        x = nx if nx is not None else x
        invoer += struct.pack("<2i", rij, kol) + b"".join(struct.pack("%db" % kol, *r) for r in w) + struct.pack("%db" % kol, *x[:kol])
        rijen = []
        for r in w:
            r = r + [t() for _ in range(-kol % 5)]                          # de opvulling in de laatste byte is hier met opzet niet nul
            rijen.append(bytearray(sum((r[j + k] + 1) * 3**k for k in range(5)) for j in range(0, len(r), 5)))
        for r, k, v in slecht: rijen[r][k] = v
        uit.append(Geval(rij, kol, rijen, nx, None, z, [r // B for r, _, _ in slecht]))
    y = array.array("i", subprocess.run([ref], input=invoer, capture_output=True, check=True).stdout)
    for g in uit: g.y = y[:g.rij]; y = y[g.rij:]
    assert not y
    past = lambda n, m: n < 1 << m.bit_length()
    for rij, kol in ((0, 5), (3, 0), (R + 1, 5), (3, K + 1)):               # maten die niet mogen: geweigerd, en daarna gaat het gewoon door
        if past(rij, R) and past(kol, K): uit.insert(z.randrange(1, len(uit)), Geval(rij, kol, [], [0], None))
    for i, g in enumerate(uit):                                             # een geweigerd geval laadde de andere bank; daarna dus altijd zelf laden
        if g.x is None and uit[i - 1].y is None: j = next(q for q in range(i - 1, -1, -1) if uit[q].y is not None and uit[q].x is not None); g.x = uit[j].x
    return uit


# ---------------------------------------------------------------- echte lagen
def echt(map, tokens):
    """Laat bitnet/trit.c schrijven en vangt elke aanroep van maal() op: per aanroep (naam, rij, kol, bytes uit het bestand, x, y)."""
    kern = open(HIER + "/kern.c").read(); kop = "static void maal(const Matrix *w, const int16_t *x, int64_t *y, int plek) {"
    assert kern.count(kop) == 1
    haak = """#include <stdio.h>
static void maal_echt(const Matrix *w, const int16_t *x, int64_t *y, int plek);
static void maal(const Matrix *w, const int16_t *x, int64_t *y, int plek) {
    static FILE *f; int32_t n[2] = {w->rij, w->kol};
    if (!f) f = fopen("%s", "wb");
    maal_echt(w, x, y, plek); fwrite(n, 4, 2, f); fwrite(x, 2, w->kol, f); fwrite(y, 8, w->rij, f); fflush(f);
}
""" % (map + "/maal")
    open(map + "/kern.c", "w").write(kern.replace(kop, haak + kop.replace("maal(", "maal_echt(")))
    subprocess.run([CC, "-std=c99", "-O2", "-I" + HIER, "-o", map + "/trit", map + "/kern.c", HIER + "/trit.c", HIER + "/ref.c", "-lm"], check=True)
    subprocess.run([map + "/trit", MODEL, "--begin", "Once upon a time", "--tokens", str(tokens), "--temp", "0"], check=True, capture_output=True)
    m = open(MODEL, "rb").read(); v, _, lagen = struct.unpack_from("<3I", m, 8); ns, nt = struct.unpack_from("<2I", m, 52); p = 64; plek = {}
    for _ in range(v): p += 1 + m[p]
    p += 6 * ns
    for _ in range(nt):
        n = m[p]; naam = m[p + 1:p + 1 + n].decode(); dim = m[p + 2 + n]; p += 3 + n + 4 * dim + 4; plek[naam] = struct.unpack_from("<QQ", m, p); p += 16
    d, p, uit = open(map + "/maal", "rb").read(), 0, []
    while p < len(d):
        naam = "layers.%d.%s" % (len(uit) // 6 % lagen, ("wq", "wk", "wv", "wo", "w_up", "w_down")[len(uit) % 6])
        rij, kol = struct.unpack_from("<2i", d, p); p += 8
        x = struct.unpack_from("<%dh" % kol, d, p); p += 2 * kol; y = struct.unpack_from("<%dq" % rij, d, p); p += 8 * rij
        s, n = plek[naam]; b = -(-kol // 5); assert n == rij * b
        uit.append((naam, Geval(rij, kol, [m[s + i * b:s + (i + 1) * b] for i in range(rij)], x, y)))
    return uit, 6 * lagen


# ---------------------------------------------------------------- toetsen
MATEN = ((1, 1, 37, 20, 4), (3, 2, 64, 30, 1), (4, 13, 1536, 1536, 4), (7, 3, 128, 60, 2), (32, 26, 1536, 1536, 4))
HAPER = ((0, 0, 0), (40, 0, 0), (0, 60, 0), (35, 35, 30), (0, 97, 0))                              # het laatste geval laat de uitvoerrij vollopen


def uitslag(f, regel): return not f, regel + "".join("\n     " + x for x in f[:4])


def los(map, ref, maat, zaad):
    b = Bouw(map, *maat); g = maak(ref, b, zaad + maat[0])
    with concurrent.futures.ThreadPoolExecutor(len(HAPER)) as pool: r = list(pool.map(lambda h: draai(b, g, h[0], min(h[1], 97 if b.banen * b.L < 1000 else 90), h[2])[0], HAPER))
    return [uitslag(f, "%5s, %4d eenheden, haperen in/uit/vector %2d/%2d/%2d%%: %d matrices" % (b.naam, b.banen * b.L, *h, len(g))) for h, f in zip(HAPER, r)]


def klokken(b, rij, kol):
    """Een matrix los, zonder haperen: (goed, gemeten, volgens het rekenmodel). Het aantal hangt alleen van de maten af, dus de inhoud is nul."""
    f, t = draai(b, [Geval(rij, kol, [bytes([NUL]) * -(-kol // 5)] * rij, [0] * kol, [0] * rij)]); v = bitnet_model.matrix_klokken(rij, kol, b.banen, b.bytes)
    return not f and t[0] == v, t[0], v


def proefklok(map):
    b = Bouw(map, 4, 13, 1536, 1536); uit = []
    for r, k in ((1, 1), (4, 65), (5, 66), (384, 384), (100, 1536)):
        ok, t, v = klokken(b, r, k); uit.append((ok, "klokslagen %4dx%-4d op %s: gemeten %d, rekenmodel %d" % (r, k, b.naam, t, v)))
    return uit


def model(map, pool):
    if not os.path.exists(MODEL): return [(True, "OVERGESLAGEN: echte lagen, want bitnet/model/tinystories-15m.trit staat er niet")]
    lagen, n = echt(map, 3); eind = [g for _, g in lagen[-n:]]                       # het laatste token
    groot, klein = pool.map(lambda m: Bouw(map, *m, 1536, 1536), ((32, 26), (4, 13)))
    werk = [("alle %d matrices van token %d op %s, %d tot %d" % (n, len(lagen) // n, groot.naam, i, i + 11), pool.submit(draai, groot, eind[i:i + 12])) for i in range(0, n, 12)]
    werk += [("laag 1 (FFN 1502), haperend, op %s" % klein.naam, pool.submit(draai, klein, eind[6:12], 20, 20, 20))]
    werk += [("eerste token, laag 0, haperend, op %s" % groot.naam, pool.submit(draai, groot, [g for _, g in lagen[:6]], 20, 50, 20))]
    maten = sorted({(g.rij, g.kol) for g in eind}); per = dict(zip(maten, pool.map(lambda m: klokken(groot, *m), maten)))
    uit = [uitslag(f.result()[0], "echt model: " + wat) for wat, f in werk]
    som = [sum(per[g.rij, g.kol][i] for g in eind) for i in (1, 2)]; ideaal = sum(g.rij * g.kol for g in eind) / (groot.banen * groot.L)
    uit.append((all(p[0] for p in per.values()), "alle ternaire lagen, een matrix tegelijk op %s (%d eenheden): %d klokslagen gemeten, %d volgens het rekenmodel, %.0f als elke eenheid altijd werk had" % (groot.naam, groot.banen * groot.L, *som, ideaal)))
    return uit


KAPOT = (                                                                   # (wat er kapot gaat, oude tekst, nieuwe tekst)
    ("cijfer 0 is +1 in plaats van -1", "r % 3 == 0;", "r % 3 == 2;"),
    ("de cijfers in omgekeerde volgorde", "r = v;", "r = (v%3)*81 + (v/3%3)*27 + (v/9%3)*9 + (v/27%3)*3 + v/81;"),
    ("de laatste +1 van de ontkenning vergeten", " + {{(SB-1){1'b0}}, laag[K].r};", ";"),
    ("som een bit te smal", "$clog2(MAXKOL * 128 + 1) + 1", "$clog2(MAXKOL * 128 + 1)"),
    ("kolom na de laatste telt mee", "rest_kol > g", "rest_kol >= g"),
    ("rij na de laatste telt mee", "rest_rij > g", "rest_rij >= g"),
    ("som niet leeg bij een nieuwe rij", "eerste ? {SB{1'b0}} : som", "1'b0 ? {SB{1'b0}} : som"),
    ("groep te veel als de breedte precies past", "rest_kol <= L,", "rest_kol < L,"),
    ("geen rem op de invoer", "laadt && !onderweg[LOGF]", "laadt"),
    ("laatste groep neemt geen plaats in", "onderweg + {{LOGF{1'b0}}, sluit}", "onderweg + {{LOGF{1'b0}}, sluit && !rij_l}"),
    ("ongeldige byte niet gemeld", "mis <= (aan & fout) != 0", "mis <= 0"),
    ("ongeldige byte ook in de opvulling gemeld", " && m[5*b +: 5] != 0;", ";"),
    ("byte 243 telt als geldig", "v < 243;", "v < 244;"),
    ("melding blijft hangen", "!pe[K+1] && fout", "fout"),
    ("verkeerde bank van de vector", "adr0 <= {bank, groep}", "adr0 <= {1'b0, groep}"),
    ("vector een klokslag te laat", "x1 <= xmem[adr0];", "x2 <= xmem[adr0]; x1 <= x2;"),
    ("bank te vroeg vrij", "(laadt && bank) || (pv[0] && adr0[AG]), (laadt && !bank) || (pv[0] && !adr0[AG])", "2'b00"),
    ("overdracht verkeerd om", "vr[2*i]}; r[i] <= vr[2*i + 1]", "vr[2*i]}; r[i] <= vr[2*i]"),
    ("te brede matrix niet geweigerd", " && start_kol <= MAXKOL", ""),
)


def kapot(map, ref, pool):
    tekst, gemist = open(RTL).read(), 0
    def een(i, wat, oud, nieuw):
        assert tekst.count(oud) == 1, wat
        t = tekst.replace(oud, nieuw).replace("x1;\n    always", "x1, x2;\n    always"); p = "%s/kapot%d.sv" % (map, i); open(p, "w").write(t); n = 0
        for m in ((3, 2, 64, 30, 1), (4, 3, 37, 20, 2)):
            b = Bouw(map, *m, rtl=p); g = maak(ref, b, 5)
            n += sum(bool(draai(b, g, *h)[0]) for h in HAPER)
        return n
    for (wat, _, _), f in [(k, pool.submit(een, i, *k)) for i, k in enumerate((("(niets, ter controle)", "", ""),) + KAPOT) if i]:
        n = f.result(); gemist += n == 0; print("%s ingebouwd: %-48s %s" % ("goed" if n else "FOUT", wat, "gevonden in %d van 10 proeven" % n if n else "NIET gevonden"))
    print("%d van %d fouten gemist" % (gemist, len(KAPOT))); return gemist


def ruimte():
    """Schatting met Yosys voor Cyclone V: dezelfde soort ALM als Arria 10, maar geen Quartus en geen plaatsing. [A]"""
    import json
    if not shutil.which("yosys"): print("OVERGESLAGEN: yosys ontbreekt"); return 0
    rijen = [("een baan", "rekenbaan", dict(BYTES=b, SB=19), 5 * b) for b in (4, 13, 26)] + [("hele rekenrij", "rekenrij", dict(BANEN=n, BYTES=b), 5 * n * b) for n, b in ((4, 13), (16, 13), (64, 13), (32, 26))]

    def een(r):
        wat, top, par, n = r
        with tempfile.TemporaryDirectory() as d:
            p = "read_verilog -sv %s; chparam %s %s; synth_intel_alm -top %s -noflatten -noiopad -noclkbuf; tee -q -o %s/s stat -json" % (RTL, " ".join("-set %s %d" % x for x in par.items()), top, top, d)
            subprocess.run(["yosys", "-q", "-p", p], check=True, capture_output=True); s = open(d + "/s").read(); s = json.loads(s[s.index("{"):s.rindex("}") + 1])
        c = s["design"]["num_cells_by_type"]; lut = {i: c.get("MISTRAL_ALUT%d" % i, 0) for i in range(2, 7)}; lut[1] = c.get("MISTRAL_NOT", 0); telt = c.get("MISTRAL_ALUT_ARITH", 0); klein = sum(lut[i] for i in range(1, 6))
        mlab = c.get("MISTRAL_MLAB", 0)                                     # een bit van 32 diep; 20 daarvan zijn een MLAB van 10 ALM's
        vol, los_ = lut[6] + klein / 2 + telt / 2 + mlab / 2, lut[6] + klein + telt / 2 + mlab / 2
        return "%-14s %-26s %5d eenheden: %6d LUT's, %6d optelbits, %6d registers, %5d MLAB-bits, %3d blok-RAM's; %6.0f tot %6.0f ALM's, %.1f tot %.1f per eenheid" % (
            wat, " ".join("%s=%d" % x for x in par.items()), n, klein + lut[6], telt, c.get("MISTRAL_FF", 0), mlab, sum(v for k, v in c.items() if "M10K" in k), vol, los_, vol / n, los_ / n)
    print("Laagste getal: kleine LUT's passen altijd met twee in een ALM. Hoogste: nooit. Schatting [A].")
    with concurrent.futures.ThreadPoolExecutor(7) as pool:
        for regel in pool.map(een, rijen): print(regel)
    return 0


def main():
    if "--ruimte" in sys.argv: return ruimte()
    if not shutil.which("iverilog"): print("OVERGESLAGEN: iverilog ontbreekt"); return 0
    fouten = 0
    with tempfile.TemporaryDirectory() as map, concurrent.futures.ThreadPoolExecutor(32) as pool:  # wachtende draden kosten niets; SIM begrenst wat er tegelijk rekent
        ref = ref_c(map)
        if "--kapot" in sys.argv: return kapot(map, ref, pool)
        delen = [pool.submit(los, map, ref, m, z) for m in MATEN for z in (100,)] + [pool.submit(proefklok, map), pool.submit(model, map, pool)]
        for f in delen:
            for ok, regel in f.result(): fouten += not ok; print(("goed " if ok else "FOUT ") + regel, flush=True)
    if "--tijd" in sys.argv: print(sorted(TIJD, reverse=True)[:12])
    print("%d fout" % fouten); return fouten


if __name__ == "__main__": sys.exit(1 if main() else 0)
