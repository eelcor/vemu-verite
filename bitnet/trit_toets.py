#!/usr/bin/env python3
"""Toetst het hele model in SystemVerilog (rtl/trit_kern.sv) tegen kern.c, uitkomst voor uitkomst.  python3 bitnet/trit_toets.py          (Icarus, ongeveer een minuut)
  --kapot                                bouwt fouten in: vindt de toets ze?
  --model bitnet/model/tinystories-15m.trit [--tokens 20]    het echte model; vraagt Verilator 5 (VERILATOR=...)

De modellen maakt de toets zelf, met willekeurige gewichten en maten die nergens mooi uitkomen."""
import concurrent.futures, os, random, struct, subprocess, sys, tempfile
sys.dont_write_bytecode = True
import toets

HIER = os.path.dirname(os.path.abspath(__file__)); R = HIER + "/rtl/"
BRON = ["tb_trit.sv", "trit_kern.sv", "trit_schaal.sv", "trit_aandacht.sv", "rekenrij.sv"]
#          naam                              P  bytes koppen breedte FFN per laag   ffn  ctx  tokens
MATEN = [("drie koppen, twee lagen",         8, 7,    3,     (47, 52),              52,  40,  12),
         ("een kop, smalle FFN",             8, 7,    1,     (9, 33),               40,  9,   9),
         ("acht koppen, een laag",           8, 7,    8,     (128,),                128, 6,   4),
         ("twee koppen, P = 16",             16, 13,  2,     (65, 100),             100, 10,  5),
         ("alleen nullen",                   8, 7,    2,     (20,),                 20,  8,   3),
         ("scherpe aandacht, context vol",           8, 7,    2,     (31,),                 31,  14,  14)]
KAPOT = [("trit_kern.sv", "- 7'sd15", "- 7'sd14", "normaliseren op een bit te weinig"),
         ("trit_kern.sv", "kn6 <= vs == 1 ? 7'd40", "kn6 <= vs == 1 ? 7'd41", "afronden schuift te ver"),
         ("trit_kern.sv", "m6 <= kf5 ? (m5 + 1'b1) >> 1 : m5", "m6 <= kf5 ? m5 >> 1 : m5", "eerste schuif rondt niet af"),
         ("trit_kern.sv", "kf10 ? (p10 + 1'b1) >> 1", "kf10 ? p10 >> 1", "tweede schuif rondt niet af"),
         ("trit_kern.sv", "vs == 3 ? 36'd0 : -bron", "-bron", "kwadraat ook onder nul"),
         ("trit_kern.sv", "r8 <= ph7 ? r7a + r7b : r7a - r7b", "r8 <= ph7 ? r7a - r7b : r7a + r7b", "draait de verkeerde kant op"),
         ("trit_kern.sv", "(r9 + 35'd8192) >> 14", "r9 >> 14", "draaien rondt niet af"),
         ("trit_kern.sv", "s[6] <= s[5] ^ gg[15]", "s[6] <= s[5]", "teken van g vergeten"),
         ("trit_kern.sv", "mx[gk[4]] <= ge[4] || g4", "mx[gk[4]] <= g4", "grootste waarde begint niet opnieuw"),
         ("trit_kern.sv", "(u_adr[1:0] == 0 ? {(8*L){1'b0}} : xb)", "xb", "vector voor de rekenrij niet leeggemaakt"),
         ("trit_kern.sv", "posk <= plaats * KOPPEN", "posk <= 0", "k en v altijd op plaats 0"),
         ("trit_kern.sv", ".wa(l_rij[$clog2(CTX)-1:0])", ".wa(l_rij[$clog2(CTX)-1:0] ^ 1'b1)", "draaiing van een andere plaats"),
         ("trit_schaal.sv", "nr2 ? {1'b0, ng2[24:1]} + ng2[0]", "nr2 ? {1'b0, ng2[24:1]}", "schaal wordt niet afgerond"),
         ("trit_schaal.sv", "12'sd37 : 12'sd38", "12'sd38 : 12'sd38", "wortel bij oneven exponent"),
         ("trit_schaal.sv", "n5 <= {6'd0, som2} + som_bij", "n5 <= {6'd0, som2}", "eps vergeten"),
         ("trit_schaal.sv", "ae > be || (ae == be && am > bm)", "am > bm", "verkeerde hoogste schaal"),
         ("trit_schaal.sv", "assign       kan = !o_a &&", "assign       kan =", "wacht niet op zijn eerste getal"),
         ("trit_schaal.sv", "assign t_q[g] = r >= {", "assign t_q[g] = r > {", "deler mist gelijk"),
         ("trit_aandacht.sv", "sc_d > hoogst", "sc_wa == 0", "hoogste score is altijd de eerste"),
         ("trit_aandacht.sv", "$signed(vs[35:24]) > ve) ve", "ve == -12'sd1024) ve", "grootste exponent van v niet gezocht"),
         ("trit_aandacht.sv", "13'sd24 + ve", "13'sd25 + ve", "weging een helft"),
         ("trit_aandacht.sv", "w10r = (w10 + 1'b1) >> 1", "w10r = w10 >> 1", "weging niet afgerond"),
         ("trit_aandacht.sv", "a5 > 17 ? 17'd0 : ex", "ex", "heel kleine kans loopt rond"),
         ("trit_aandacht.sv", "if (y12 > top)", "if (y12 >= top)", "bij gelijke stand de laatste in plaats van de eerste"),
         ("trit_aandacht.sv", "m7 <= r6[24] ? r6[24:1] : r6[23:0]", "m7 <= m6[24:1]", "schaal van de score niet afgerond")]


def maak(seed, d, koppen, hs, ffn, ctx, nul=False, scherp=1):
    r = random.Random(seed).random; m = toets.maak(seed); v = len(m["woorden"])
    f = lambda a, b: struct.unpack("<f", struct.pack("<f", a + (b - a) * r()))[0]
    trits = lambda n, k: [[0 if nul else int(3 * r()) - 1 for _ in range(k)] for _ in range(n)]
    m.update(d=d, koppen=koppen, ffn=ffn, ctx=ctx, lagen=len(hs), l=[], emb=[[int(255 * r()) - 127 for _ in range(d)] for _ in range(v)], norm=[f(-3, 3) for _ in range(d)])
    if scherp > 1:                                                          # elk woord twee keer: de grootste uitkomst komt dan ook twee keer voor
        for i in range(v // 2): m["emb"][v // 2 + i] = m["emb"][i]; m["emb_s"][v // 2 + i] = m["emb_s"][i]
    for h in hs:
        l = {n: (trits(a, b), f(0.02, 0.3)) for n, a, b in (("wq", d, d), ("wk", d, d), ("wv", d, d), ("wo", d, d), ("w_up", h, d), ("w_down", d, h))}
        for n in ("wq", "wk"): l[n] = (l[n][0], struct.unpack("<f", struct.pack("<f", l[n][1] * scherp))[0])       # hoe groter, hoe verder de scores uit elkaar
        for n, k in (("attn_norm", d), ("attn_sub_norm", d), ("ffn_norm", d), ("ffn_sub_norm", h)): l[n] = [f(-2, 2) for _ in range(k)]
        m["l"].append(l)
    return m


def doe(*a, **k):
    p = subprocess.run(list(map(str, a)), capture_output=True, text=True, **k)
    if p.returncode: raise RuntimeError(" ".join(map(str, a))[:200] + "\n" + (p.stdout + p.stderr)[-1500:])
    return p.stdout


def vergelijk(uit, wil):
    a, b = open(uit).read().splitlines(), wil.splitlines()
    if a == b: return ""
    i = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
    return "regel %d van %d: %s in plaats van %s" % (i + 1, len(b), (a + ["niets"])[i], (b + ["niets"])[i])


def klaarzetten(w, i, seed=1):
    """Model, geheugens, tokens en de verwachte uitkomst van een van de MATEN."""
    naam, P, by, kop, hs, ffn, ctx, n = MATEN[i]; t = "%s/%d_%d" % (w, i, seed); r = random.Random(seed + i)
    m = maak(seed + i, 2 * P * kop, kop, hs, ffn, ctx, naam == "alleen nullen", 60 if naam.startswith("scherp") else 1); toets.schrijf(m, t + ".trit")
    toks = [m["eos"]] + [int(r.random() * len(m["woorden"])) for _ in range(n - 1)]; wil = [int(j % 3 != 1 or j == n - 1) for j in range(n)]
    open(t + ".tok", "w").write("".join("%d %d\n" % x for x in zip(toks, wil)))
    pak = [w + "/pak", t + ".trit", P, by]
    open(t + ".hex", "w").write(doe(*pak, "hex", ctx))
    return t, ["-Ptb_trit.%s" % x for x in ["P=%d" % P, "BYTES=%d" % by] + doe(*pak, "maten", ctx).split()], doe(*pak, "uit", ctx, ",".join(map(str, toks)), ",".join(map(str, wil)))


def icarus(t, opties, bron, naam=""):
    doe("iverilog", "-g2012", "-o", t + naam + ".vvp", "-s", "tb_trit", *opties, *bron)
    return doe("vvp", t + naam + ".vvp", "+laad=%s.hex" % t, "+tok=%s.tok" % t, "+uit=%s%s.uit" % (t, naam), timeout=200)


def schalen(w, bron, naam=""):
    """Alleen trit_schaal, tegen s_van, s_maal, s_deel en s_1wortel, met veel randgevallen."""
    doe("iverilog", "-g2012", "-o", w + "/s" + naam, "-s", "tb_schaal", R + "tb_schaal.sv", *[b for b in bron if "tb_trit" not in b])
    return doe("vvp", w + "/s" + naam, "+in=" + w + "/schaal.txt", timeout=100)


def main():
    fout = 0
    with tempfile.TemporaryDirectory() as w, concurrent.futures.ThreadPoolExecutor(6) as ex:
        doe(os.environ.get("CC", "cc"), "-std=gnu99", "-O2", "-I", HIER, "-o", w + "/pak", R + "pak.c", HIER + "/ref.c", "-lm")
        bron = [R + b for b in BRON]
        doe(os.environ.get("CC", "cc"), "-std=gnu99", "-O2", "-I", HIER, "-o", w + "/ref_schaal", R + "ref_schaal.c"); open(w + "/schaal.txt", "w").write(doe(w + "/ref_schaal"))
        if "--model" in sys.argv:
            model = sys.argv[sys.argv.index("--model") + 1]; n = int(sys.argv[sys.argv.index("--tokens") + 1]) if "--tokens" in sys.argv else 20
            pak = [w + "/pak", model, 32, 26]; maten = doe(*pak, "maten", 256).split()
            open(w + "/hex", "w").write(doe(*pak, "hex", 256))
            toks = doe(*pak, "schrijf", 256, n, "The dragon was sad because").strip().split(",")[:n]
            open(w + "/tok", "w").write("".join(t + " 1\n" for t in toks))
            wil = ex.submit(doe, *pak, "uit", 256, ",".join(toks), ",".join("1" * n))
            doe(os.environ.get("VERILATOR", "verilator"), "--binary", "--timing", "-O3", "-j", 8, "--threads", 4, "--Mdir", w + "/obj", "--no-assert", "-Wno-fatal", "-Wno-lint", "-Wno-TIMESCALEMOD", "--x-initial", "fast",
                "--x-assign", "fast", "--top-module", "tb_trit", "-GP=32", "-GBYTES=26", *["-G" + x for x in maten], "-CFLAGS", "-O2", "-o", "draai", *bron)
            s = doe(w + "/obj/draai", "+laad=%s/hex" % w, "+tok=%s/tok" % w, "+uit=%s/uit" % w); f = vergelijk(w + "/uit", wil.result()); fout += f != ""
            print(("FOUT " + f if f else "goed") + " echte model, %d tokens met alle uitkomsten; klokslagen per token: %s" % (n, ", ".join(r.split()[5] for r in s.splitlines() if r.startswith("plaats"))))
        elif "--kapot" in sys.argv:
            alleen = sys.argv[sys.argv.index("--kapot") + 1:]                   # eventueel: alleen deze nummers
            zetten = [klaarzetten(w, i) for i in (0, 5)]
            def proef(j):
                b, oud, nieuw, wat = KAPOT[j]; t = open(R + b).read()
                if t.count(oud) != 1: return "staat er niet een keer in: " + oud
                open("%s/k%d.sv" % (w, j), "w").write(t.replace(oud, nieuw)); bk = ["%s/k%d.sv" % (w, j) if x.endswith("/" + b) else x for x in bron]
                if b == "trit_schaal.sv":
                    try: s = schalen(w, bk, "k%d" % j)
                    except (RuntimeError, subprocess.TimeoutExpired): return ""
                    if " 0 fout" not in s: return ""
                for t, o, wil in zetten:
                    try: icarus(t, o, bk, "k%d" % j)
                    except (RuntimeError, subprocess.TimeoutExpired): return ""
                    if vergelijk("%sk%d.uit" % (t, j), wil): return ""
                return "niet gevonden"
            for (b, _, _, wat), f in zip([k for j, k in enumerate(KAPOT) if not alleen or str(j) in alleen], ex.map(proef, [j for j in range(len(KAPOT)) if not alleen or str(j) in alleen])): fout += f != ""; print(("FOUT " + f + ": " if f else "gevonden ") + wat, flush=True)
        else:
            s = ex.submit(schalen, w, bron)
            def proef(i): t, o, wil = klaarzetten(w, i); icarus(t, o, bron); return vergelijk(t + ".uit", wil)
            for m, f in zip(MATEN, ex.map(proef, range(len(MATEN)))): fout += f != ""; print(("FOUT " + f + ": " if f else "goed ") + "%s: %d tokens" % (m[0], m[-1]), flush=True)
            s = s.result(); goed = ", 0 fout" in s; fout += not goed; print(("goed " if goed else "FOUT ") + "schalen los: " + next(r for r in s.splitlines() if "FOUT" in r or "vergeleken" in r))
    print("%d fout" % fout)
    return 1 if fout else 0


if __name__ == "__main__": sys.exit(main())
