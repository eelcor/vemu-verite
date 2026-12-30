#!/usr/bin/env python3
"""Toets voor bitnet/: maakt zelf een klein model (willekeurige gewichten) en heeft geen gedownload bestand nodig.  python3 bitnet/toets.py
Met de bestanden van trit erbij ook tegen het origineel:  python3 bitnet/toets.py bitnet/model/tinystories-15m.trit bitnet/model/logits.bin

Vergelijkt drie versies: een losse uitwerking hier in Python (kommagetallen), ref.c (kommagetallen) en kern.c (alleen gehele getallen)."""
import hashlib, math, os, random, struct, subprocess, sys, tempfile

HIER = os.path.dirname(os.path.abspath(__file__))
CC = os.environ.get("CC", "cc")
SOM = "f4a4343ce3756fdc"                                                    # controlegetal van de gehele uitkomst: verandert alleen als het rekenwerk verandert
fouten = 0


def meld(ok, wat):
    global fouten
    fouten += not ok
    print(("goed " if ok else "FOUT ") + wat)


def maak(seed=1, nul=False):
    """Een model met maten die nergens mooi uitkomen: d niet deelbaar door 5, een laag met een smallere FFN."""
    r = random.Random(seed).random
    f = lambda a, b: struct.unpack("<f", struct.pack("<f", a + (b - a) * r()))[0]
    m = dict(d=36, lagen=2, koppen=3, ffn=52, ctx=40, theta=10000.0, eps=struct.unpack("<f", struct.pack("<f", 1e-5))[0], eos=256)
    m["woorden"] = [bytes([i]) for i in range(256)] + [b"<|einde|>"]
    m["samen"] = []
    for a, b in (("t", "h"), ("th", "e"), (" ", "the"), ("a", "n"), ("e", "r"), ("an", "d"), (" ", "and"), ("l", "l"), ("'", "s")):
        w = m["woorden"]; m["samen"].append((w.index(a.encode()), w.index(b.encode()), len(w))); w.append((a + b).encode())
    v = len(m["woorden"])
    trits = lambda n, k: [[0 if nul else int(3 * r()) - 1 for _ in range(k)] for _ in range(n)]
    m["emb"] = [[int(255 * r()) - 127 for _ in range(m["d"])] for _ in range(v)]
    m["emb_s"] = [f(0.002, 0.012) for _ in range(v)]
    m["l"] = []
    for h in (47, 52):
        l = {n: (trits(a, b), f(0.02, 0.3)) for n, a, b in (("wq", 36, 36), ("wk", 36, 36), ("wv", 36, 36), ("wo", 36, 36), ("w_up", h, 36), ("w_down", 36, h))}
        for n, k in (("attn_norm", 36), ("attn_sub_norm", 36), ("ffn_norm", 36), ("ffn_sub_norm", h)): l[n] = [f(0.3, 2) for _ in range(k)]
        m["l"].append(l)
    m["norm"] = [f(0.5, 3) for _ in range(36)]
    return m


def schrijf(m, naam):
    t = [("embed.weight", 1, (len(m["emb"]), m["d"]), 1.0, b"".join(struct.pack("%db" % m["d"], *x) for x in m["emb"])), ("embed.scale", 0, (len(m["emb_s"]),), 1.0, struct.pack("<%df" % len(m["emb_s"]), *m["emb_s"]))]
    for i, l in enumerate(m["l"]):
        for n, x in l.items():
            n = "layers.%d.%s" % (i, n)
            if isinstance(x, list): t.append((n, 0, (len(x),), 1.0, struct.pack("<%df" % len(x), *x))); continue
            w, g = x
            b = bytearray()
            for rij in w:
                rij = rij + [0] * (-len(rij) % 5)
                b += bytes(sum((rij[j + k] + 1) * 3**k for k in range(5)) for j in range(0, len(rij), 5))
            t.append((n, 2, (len(w), len(w[0])), g, bytes(b)))
    t.append(("norm", 0, (m["d"],), 1.0, struct.pack("<%df" % m["d"], *m["norm"])))
    kop = struct.pack("<4s9I2f3I", b"TRIT", 2, len(m["woorden"]), m["d"], m["lagen"], m["koppen"], m["ffn"], m["ctx"], 0, 0, m["theta"], m["eps"], m["eos"], len(m["samen"]), len(t)).ljust(64, b"\0")
    kop += b"".join(bytes([len(w)]) + w for w in m["woorden"]) + b"".join(struct.pack("<3H", *x) for x in m["samen"])
    p = len(kop) + sum(1 + len(n) + 2 + 4 * len(v) + 20 for n, _, v, _, _ in t)
    tabel, data = b"", b""
    for n, s, v, g, b in t:
        data += b"\0" * (-(p + len(data)) % 64)
        tabel += bytes([len(n)]) + n.encode() + bytes([s, len(v)]) + struct.pack("<%dI" % len(v), *v) + struct.pack("<fQQ", g, p + len(data), len(b)); data += b
    open(naam, "wb").write(kop + tabel + data)


def reken(m, tokens):
    """Hetzelfde model, los van de C-versies opgeschreven."""
    d, hd = m["d"], m["d"] // m["koppen"]

    def norm(x, g, n=None):
        s = 1 / math.sqrt(sum(a * a for a in x) / (n or len(x)) + m["eps"])
        return [a * s * b for a, b in zip(x, g)]

    def maal(w, x):
        s = 127 / max(max(map(abs, x)), 1e-5)
        q = [round(a * s) for a in x]
        return [sum(a * b for a, b in zip(rij, q)) * w[1] / s for rij in w[0]]

    def draai(x, pos):
        y = list(x)
        for h in range(m["koppen"]):
            for i in range(hd // 2):
                w, a, b = pos * m["theta"] ** (-2 * i / hd), h * hd + i, h * hd + i + hd // 2
                y[a], y[b] = x[a] * math.cos(w) - x[b] * math.sin(w), x[a] * math.sin(w) + x[b] * math.cos(w)
        return y

    kv, uit = [([], []) for _ in m["l"]], []
    for pos, t in enumerate(tokens):
        x = [a * m["emb_s"][t] for a in m["emb"][t]]
        for l, (ks, vs) in zip(m["l"], kv):
            h = norm(x, l["attn_norm"])
            q = draai(maal(l["wq"], h), pos); ks.append(draai(maal(l["wk"], h), pos)); vs.append(maal(l["wv"], h))
            a = []
            for k in range(0, d, hd):
                z = [math.exp(sum(q[j] * y[j] for j in range(k, k + hd)) / math.sqrt(hd)) for y in ks]
                a += [sum(p * v[j] for p, v in zip(z, vs)) / sum(z) for j in range(k, k + hd)]
            x = [a + b for a, b in zip(x, maal(l["wo"], norm(a, l["attn_sub_norm"])))]
            u = [max(a, 0) ** 2 for a in maal(l["w_up"], norm(x, l["ffn_norm"]))]
            x = [a + b for a, b in zip(x, maal(l["w_down"], norm(u, l["ffn_sub_norm"], m["ffn"])))]
        h = norm(x, m["norm"])
        uit.append([sum(a * b for a, b in zip(h, e)) * s for e, s in zip(m["emb"], m["emb_s"])])
    return uit


SCHAAL = r"""
#include "kern.h"
#include <math.h>
#include <stdio.h>
static uint64_t z = 1;
static uint64_t t(void) { z ^= z << 13; z ^= z >> 7; z ^= z << 17; return z; }
static double w(Schaal s) { return ldexp(s.m, s.e); }
int main(void) {
    double e = 0;
    for (int i = 0; i < 200000; i++) {
        uint64_t a = t() >> (2 + t() % 60), b = t() >> (2 + t() % 60); int ea = (int)(t() % 40) - 60, eb = (int)(t() % 40) - 60;
        if (!a || !b) continue;
        Schaal p = s_van(a, ea), q = s_van(b, eb); double x = ldexp((double)a, ea), y = ldexp((double)b, eb), f[4];
        f[0] = w(p) / x - 1; f[1] = w(s_maal(p, q)) / (x * y) - 1; f[2] = w(s_deel(p, q)) / (x / y) - 1; f[3] = w(s_1wortel(p)) * sqrt(x) - 1;
        for (int j = 0; j < 4; j++) if (fabs(f[j]) > e) e = fabs(f[j]);
        int br = 10; double v = (double)a * y * 1024;
        if (v < 9e17) { double g = (double)s_pas((int64_t)a, q, br); if (fabs(g - v) > 0.5 + v * 2e-7 || s_pas(-(int64_t)a, q, br) != -s_pas((int64_t)a, q, br)) { printf("s_pas %llu %g: %g in plaats van %g", (unsigned long long)a, y, g, v); return 1; } }
    }
    printf("(grootste fout %.1e)", e); return e > 3e-7;
}
"""


def draai(prog, *a): return subprocess.run([prog, *map(str, a)], capture_output=True)


def getallen(p): return [[float(x) for x in r.split()] for r in p.stdout.decode().splitlines()]


def afstand(a, b): return max(max(abs(x - y) for x, y in zip(p, q)) / (max(q) - min(q)) for p, q in zip(a, b))


def origineel(prog, model, bekend):
    """Tegen de uitkomsten die de maker van trit meelevert (tests/fixtures/logits.bin): n, woorden, n tokens, n x woorden uitkomsten."""
    b = open(bekend, "rb").read(); n, v = struct.unpack_from("<2I", b)
    toks = struct.unpack_from("<%dI" % n, b, 8); doel = [struct.unpack_from("<%df" % v, b, 8 + 4 * n + 4 * v * i) for i in range(n)]
    for naam, opties, grens in (("ref.c", ["--komma"], 1e-5), ("gehele versie", [], 0.03)):
        g = getallen(draai(prog, model, "--logits", ",".join(map(str, toks)), *opties))
        gelijk = sum(a.index(max(a)) == d.index(max(d)) for a, d in zip(g, doel))
        meld(len(g) == n and afstand(g, doel) < grens and gelijk == n, "%s tegen het origineel: %d tokens, zelfde eerste keus %d, verschil hooguit %.2e van het bereik" % (naam, n, gelijk, afstand(g, doel)))


def main():
    with tempfile.TemporaryDirectory() as w:
        prog, model = os.path.join(w, "trit"), os.path.join(w, "proef.trit")
        bron = [os.path.join(HIER, f) for f in ("trit.c", "kern.c", "ref.c")]
        r = subprocess.run([CC, "-std=c99", "-O1", "-g", "-fsanitize=address,undefined", "-fno-sanitize-recover=all", "-Wall", "-Wextra", "-Werror", "-o", prog, *bron, "-lm"], capture_output=True)
        meld(r.returncode == 0, "bouwen zonder waarschuwingen, met bewaking van geheugen en overloop" + r.stderr.decode()[:500])
        if r.returncode: return 1
        r = subprocess.run([CC, "-std=c99", "-mgeneral-regs-only", "-c", bron[1], "-o", os.path.join(w, "k.o")], capture_output=True)
        meld(r.returncode == 0, "kern.c vertaalt zonder kommaregisters: het rekenwerk is helemaal geheel")

        open(os.path.join(w, "s.c"), "w").write(SCHAAL)
        r = subprocess.run([CC, "-std=c99", "-fsanitize=address,undefined", "-fno-sanitize-recover=all", "-I", HIER, "-o", os.path.join(w, "s"), os.path.join(w, "s.c"), bron[1], "-lm"], capture_output=True)
        r = draai(os.path.join(w, "s")) if r.returncode == 0 else r
        meld(r.returncode == 0, "maal, deel, wortel en toepassen van een schaal, getallen tot 62 bits " + (r.stdout + r.stderr).decode()[:300].strip())

        m = maak(); schrijf(m, model)
        rr = random.Random(2); toks = [m["eos"]] + [int(rr.random() * len(m["woorden"])) for _ in range(m["ctx"] - 1)]
        lijst = ",".join(map(str, toks))
        py, c = reken(m, toks), getallen(draai(prog, model, "--logits", lijst, "--komma"))
        meld(len(c) == len(py) and afstand(c, py) < 1e-9, "ref.c gelijk aan de losse uitwerking in Python (verschil %.1e van het bereik)" % afstand(c, py))
        p = draai(prog, model, "--logits", lijst); g = getallen(p)
        gelijk = sum(a.index(max(a)) == b.index(max(b)) for a, b in zip(g, py))
        meld(len(g) == len(py) and afstand(g, py) < 0.02 and gelijk >= len(py) - 4, "gehele versie: verschil hooguit %.2f%% van het bereik, zelfde eerste keus %d van %d" % (100 * afstand(g, py), gelijk, len(py)))
        fijn = getallen(draai(prog, model, "--logits", lijst, "--kv", 12))
        meld(afstand(fijn, py) < 0.02, "idem met 12 bits voor q, k en v: %.2f%%" % (100 * afstand(fijn, py)))
        som = hashlib.sha256(p.stdout).hexdigest()[:16]
        meld(som == SOM, "controlegetal van de gehele uitkomst: %s" % som)
        meld(draai(prog, model, "--logits", lijst + ",1").returncode == 1, "een token te veel wordt geweigerd")

        # woorden: heen en terug, met de hand nagerekend
        for tekst, stukken in (("the and", ["the", " and"]), ("bother's", ["b", "o", "the", "r", "'s"]), ("ll  the", ["ll", " ", " ", "the"])):
            ids = [m["woorden"].index(s.encode()) for s in stukken]
            uit = draai(prog, model, "--begin", tekst, "--tokens", 0, "--woorden", 1).stdout.decode().split()
            meld(uit == [str(i) for i in ids], "woorden van %r" % tekst)
        a = [draai(prog, model, "--begin", "the", "--seed", s, "--tokens", 20).stdout for s in (5, 5, 6)]
        meld(a[0] == a[1] != a[2], "schrijven: zelfde startgetal geeft dezelfde tekst, een ander niet")

        # breedtes: wat er gemeten wordt moet onder het theoretische maximum blijven
        t = {r[:28].strip(): int(r[28:49]) for r in draai(prog, model, "--logits", lijst, "--meet").stderr.decode().splitlines()}
        grens = {"som ternaire rij, attention": 36 * 127, "som ternaire rij, FFN": 52 * 127, "ReLU in het kwadraat": (36 * 127) ** 2, "q . k": 12 * 127**2, "som van de kansen": 40 * 65536, "weging van v": 1 << 17}
        meld(all(0 < t[k] <= g for k, g in grens.items()), "gemeten breedtes blijven onder het maximum")

        n = maak(3, nul=True); schrijf(n, model)
        meld(afstand(getallen(draai(prog, model, "--logits", "256,1,2")), reken(n, [256, 1, 2])) < 1e-3, "model met alleen nullen: geen deling door nul")

        schrijf(m, model); goed = open(model, "rb").read(); stuk = 0; rr = random.Random(4)
        for i in range(60):
            b = bytearray(goed)
            if i % 2: b = b[:int(rr.random() * len(b))]
            else: b[int(rr.random() * 3500)] ^= 1 << int(rr.random() * 8)
            open(model, "wb").write(b); r = draai(prog, model, "--logits", "256,1")
            stuk += r.returncode not in (0, 1) or b"Sanitizer" in r.stderr or b"runtime error" in r.stderr or (i % 2 and r.returncode != 1)
        meld(stuk == 0, "60 beschadigde bestanden: netjes geweigerd of gewoon gelezen, nooit buiten het geheugen")
        if len(sys.argv) == 3: origineel(prog, sys.argv[1], sys.argv[2])
    print("%d fout" % fouten)
    return 1 if fouten else 0


if __name__ == "__main__": sys.exit(main())
