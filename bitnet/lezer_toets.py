#!/usr/bin/env python3
"""Toets voor de lange DDR4-lezer (bitnet/rtl/langlezer.sv), de koppeling met de rekenrij en het meetontwerp voor de kaart. Nodig: Icarus Verilog en een C-compiler.

    python3 bitnet/lezer_toets.py            # alles
    python3 bitnet/lezer_toets.py --kapot    # bouwt fouten in de lezer en kijkt of de toets ze vindt
"""
import concurrent.futures, os, re, shutil, subprocess, sys, tempfile, types
HIER = os.path.dirname(os.path.abspath(__file__)); RTL = HIER + "/rtl/"; sys.path.insert(0, HIER)
import meting, rtl_toets
LEZER = RTL + "langlezer.sv"
PLAFOND = 64 / 3.75 * (1 - 90 / 2080)                                       # GB/s die het geheugenmodel per kanaal hooguit geeft


def bouw(map, top, bron, *extra):
    p = tempfile.mkdtemp(dir=map) + "/v"; subprocess.run(["iverilog", "-g2012", "-s", top, "-o", p, *extra, *bron], check=True, stderr=subprocess.DEVNULL); return p


def draai(p, *a):
    try: return subprocess.run(["vvp", "-n", p, *a], capture_output=True, text=True, timeout=110).stdout
    except subprocess.TimeoutExpired: return "FOUT: duurt te lang"


def bouw_lezer(map, lezer, log, half): return bouw(map, "tb_langlezer", [lezer, RTL + "emif_snel.sv", RTL + "tb_langlezer.sv"], "-Ptb_langlezer.LOG=%d" % log, "-Ptb_langlezer.HALF=%s" % half)


# (log van de rij, halve periode, extra)
LOS = ((9, 2.5, "+traag=0 +pauze=0"), (9, 2.5, "+traag=30 +haper=30"), (6, 2.5, "+traag=60"), (6, 2.5, "+traag=0 +haper=60 +pauze=0"), (6, 5.0, "+traag=20 +lat=90"), (7, 1.7, "+traag=0 +haper=10"), (6, 2.5, "+traag=97 +n=40"))


def los(p, i, extra):
    u = draai(p, "+zaad=%d" % (i + 1), "+n=70", *extra.split()); m = re.search(r"EIND (\d+) opdrachten, (\d+) woorden, (\d+) met een pariteitsfout, (\d+) fout", u)
    return bool(m and int(m[1]) > 20 and m[4] == "0" and "FOUT" not in u), m[0][5:] if m else u[-300:]


def snel(p, blok):
    m = re.search(r"SNEL (\d+) MB/s\nEIND .* 0 fout", draai(p, "+vol=12000", "+blok=%d" % blok)); v = int(m[1]) / 1000 if m else 0
    hoog = PLAFOND if blok > 1 else 64 * 2 / 3 / 3.75                       # een aanvraag kost de lezer drie klokslagen, dus paren zijn te klein voor vol tempo
    return v > .98 * hoog, "een kanaal, aanvragen van %d woorden: %.2f GB/s; hooguit mogelijk %.2f" % (1 << blok, v, hoog)


def keten(map, p, naam, gevallen):
    """Gewichten uit twee DDR4-kanalen door de rekenrij; de sommen komen van maal() uit kern.c."""
    b = types.SimpleNamespace(banen=8, bytes=32, L=160); d = tempfile.mkdtemp(dir=map); x = None; verwacht = []; woorden = 0
    with open(d + "/g", "w") as fg, open(d + "/x", "w") as fx, open(d + "/w", "w") as fw:
        for nr, g in enumerate(gevallen):
            n = -(-g.kol // 160); v = bytes(i & 255 for i in g.x[:g.kol]); v += bytes(-len(v) % 160); fg.write("%d %d %d %d\n" % (g.rij, g.kol, n, nr & 1))
            for i in range(n): fx.write(v[160 * i:160 * i + 160][::-1].hex() + "\n")
            for w in rtl_toets.woorden(b, g): fw.write(w + "\n"); woorden += 1
            for r in range(0, g.rij, 8):
                y = list(g.y[r:r + 8]); k = len(y); y += [0] * (8 - k); verwacht.append((nr, r, (1 << k) - 1, r + 8 >= g.rij, r // 8 in g.slecht, y))
    u = draai(p, "+map=" + d); uit = []
    for r in u.splitlines():
        v = r.split()
        if v[0] == "U": s = int(v[6], 16); uit.append((int(v[1]), int(v[2]), int(v[3], 16), v[4] == "1", v[5] == "1", [((s >> 19 * i & 0x7FFFF) ^ 0x40000) - 0x40000 for i in range(8)]))
    m = re.search(r"EIND (\d+) matrices, (\d+) klokslagen, (\d+) wachten, 0 pariteit, 0 paren over", u)
    return bool(m) and uit == verwacht and "X:" not in u and "FOUT" not in u, "keten, %s: %d matrices, %d woorden van 256 bytes, %s" % (naam, len(gevallen), woorden, "%s klokslagen, dat is %.1f GB/s uit het DDR4" % (m[2], woorden * 256 * .2 / int(m[2])) if m else u[-200:])


def ketens(map, p, pool):
    b = types.SimpleNamespace(banen=8, bytes=32, L=160, maxkol=1536, maxrij=1536); x, uit = None, []
    for g in rtl_toets.maak(rtl_toets.ref_c(map), b, 5):
        x = g.x if g.x is not None else x
        if g.y is None: continue
        g.x = x; uit.append(g)
    r = [pool.submit(keten, map, p, "willekeurig", uit)]
    if os.path.exists(rtl_toets.MODEL):
        d = tempfile.mkdtemp(dir=map); e, n = rtl_toets.echt(d, 1); v = -(-n // 4); r += [pool.submit(keten, map, p, "trit, matrix %d tot %d van een token" % (i, min(i + v, n) - 1), [g for _, g in e[i:min(i + v, n)]]) for i in range(0, n, v)]
    r = [f.result() for f in r]
    if not os.path.exists(rtl_toets.MODEL): r.append((True, "OVERGESLAGEN: echte lagen, want bitnet/model/tinystories-15m.trit ontbreekt"))
    return r


def bord(map):
    """Het meetontwerp via JTAG: schrijven, lezen, fouten vinden, en geen oude gegevens goedkeuren."""
    p = bouw(map, "tb_meting", [LEZER, RTL + "emif_snel.sv", RTL + "meting_1768.sv", RTL + "tb_meting.sv", HIER + "/../fpga1768/jtag_brug.sv"]); r = []; blokken = []
    def meet(adres, lengte, kanalen, zaad, blok, wat): meting.opdracht(lambda o, x: r.append("o %d %x" % (o, x)), adres, lengte, kanalen, zaad, blok, wat); r.append("w")
    def toon(naam): r.append("s"); blokken.append(naam)
    meet(0x1F00000, 6000, 3, 5, 5, 1); toon("schrijven"); meet(0x1F00000, 6000, 3, 5, 5, 2); toon("lezen")
    r += ["k 1 100 7", "k 1 101 300", "k 2 5999 575"]; meet(0x1F00000, 6000, 3, 5, 6, 2); toon("kapot"); meet(0x1F00000, 999, 2, 6, 3, 2); toon("ander zaad"); meet(0x1F00001, 51, 1, 5, 2, 2); toon("oneven")
    f = tempfile.mkdtemp(dir=map) + "/f"; open(f, "w").write("\n".join(r) + "\n"); u = draai(p, "+f=" + f); w = [(int(a), int(b, 16)) for a, b in re.findall(r"st (\d+) ([0-9a-f]{16})", u)]
    if "EIND" not in u or "HANGT" in u or len(w) != 11 * len(blokken): return [(False, "bord: " + u[-300:])]
    s = {n: dict(w[11 * i:11 * i + 11]) for i, n in enumerate(blokken)}; m = {n: meting.ontleed(d.get) for n, d in s.items()}
    k = lambda n, i, *v: tuple(m[n]["kanalen"][i][x] for x in v); tel = ("fouten", "pariteit", "woorden"); v = meting.gb(12000, m["lezen"]["totaal"]); sch = meting.gb(12000, m["schrijven"]["totaal"])
    return [(s["lezen"][0] == meting.NAAM and m["lezen"]["gelukt"] == 3, "bord: naam en kalibratie"),
            (k("lezen", 0, *tel) == (0, 0, 6000) and k("lezen", 1, *tel) == (0, 0, 6000) and v > .96 * 2 * PLAFOND, "bord: beide kanalen lezen %.1f GB/s, schrijven %.1f, 0 fout" % (v, sch)),
            (k("kapot", 0, *tel) == (2, 1, 6000) and k("kapot", 1, *tel) == (0, 1, 6000), "bord: drie omgezette bits gevonden"),
            (k("ander zaad", 1, *tel) == (999, 0, 999), "bord: oude gegevens met een ander zaad worden afgekeurd"), (k("oneven", 0, *tel) == (0, 0, 51), "bord: oneven begin en aantal")]


KAPOT = (                                                                   # (wat er kapot gaat, oude tekst, nieuwe tekst)
    ("wacht niet op plaats in de rij", "KIJK: if (vrij >= paren)", "KIJK: if (1)"), ("adres telt niet door", "adr <= adr + {18'd0, n}", "adr <= adr + {18'd0, blok ^ 7'd2}"),
    ("oneven aantal: plaats vergeten", "+ {{LOG{1'b0}}, n[0]}", ""), ("laatste stuk een te lang", "? rest[6:0] : blok; st", "? rest[6:0] + 7'd1 : blok; st"),
    ("paar niet afgesloten bij het einde", "duw <= v3 && (boven || l3)", "duw <= v3 && boven"), ("helften verwisseld", "l3, d3, laag}", "l3, laag, d3}"),
    ("pariteit van het eerste woord vergeten", "{mis3 || mis_laag, 1'b0", "{mis3, 1'b0"), ("pariteit kijkt een byte niet na", "k < 64; k = k + 1) m2", "k < 63; k = k + 1) m2"),
    ("half niet gemeld", "{mis3, 1'b1, l3, 512'd0", "{mis3, 1'b0, l3, 512'd0"), ("aanvraag wacht niet op ready", "VRAAG: if (a_ready)", "VRAAG: if (1)"),
    ("lengterij loopt over", "len_plek <= lw - lr != 3'd4", "len_plek <= 1"), ("uitvoer blijft niet staan", "en2 = !v2 || klaar", "en2 = 1"),
    ("rij leest voorbij het einde", "haal = en1 && wg2 != rg", "haal = en1"), ("opdracht te vroeg klaar", "start_klaar = c_t == c_a2;", "start_klaar = 1;"), ("blok 0 niet opgevangen", "start_blok == 0 ? 3'd1 : ", ""))


def kapot(map, pool):
    t = open(LEZER).read(); gemist = 0
    def een(k):
        wat, oud, nieuw = k; assert t.count(oud) == 1, wat; f = tempfile.mkdtemp(dir=map) + "/l.sv"; open(f, "w").write(t.replace(oud, nieuw))
        return wat, next((i + 1 for i, (l, h, e) in enumerate(LOS) if not los(bouw_lezer(map, f, l, h), i, e)[0]), 0)     # stopt bij de eerste proef die het ziet
    for wat, n in pool.map(een, KAPOT): gemist += n == 0; print("%s ingebouwd: %-42s %s" % ("goed" if n else "FOUT", wat, "gevonden in proef %d" % n if n else "NIET gevonden"), flush=True)
    print("%d van %d fouten gemist" % (gemist, len(KAPOT))); return gemist


def main():
    if not shutil.which("iverilog"): print("OVERGESLAGEN: iverilog ontbreekt"); return 0
    fouten = 0
    with tempfile.TemporaryDirectory() as map, concurrent.futures.ThreadPoolExecutor(8) as pool, concurrent.futures.ThreadPoolExecutor(1) as los_:
        if "--kapot" in sys.argv: return kapot(map, pool)
        progs = {(l, h): bouw_lezer(map, LEZER, l, h) for l, h, _ in LOS}
        pk = bouw(map, "tb_keten", [LEZER, RTL + "rekenrij.sv", RTL + "emif_snel.sv", RTL + "tb_keten.sv"])
        def een(i, l, h, e): g, t = los(progs[l, h], i, e); return [(g, "lezer, rij van %d paren, %d MHz, %s: %s" % (1 << l, round(500 / h), e, t))]
        delen = [los_.submit(ketens, map, pk, pool), pool.submit(bord, map)] + [pool.submit(een, i, *x) for i, x in enumerate(LOS)] + [pool.submit(lambda b: [snel(progs[9, 2.5], b)], b) for b in (1, 2, 5, 6)]
        for f in delen:
            for g, t in f.result(): fouten += not g; print(("goed " if g else "FOUT ") + t, flush=True)
    print("%d fout" % fouten); return fouten


if __name__ == "__main__": sys.exit(1 if main() else 0)
