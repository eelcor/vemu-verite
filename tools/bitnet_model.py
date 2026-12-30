#!/usr/bin/env python3
"""bitnet_model - rekenmodel: hoeveel tokens per seconde haalt een ternair taalmodel op de Catapult 1768?

    python3 tools/bitnet_model.py            # tabellen, zoals in docs/BITNET_ONDERZOEK.md
    python3 tools/bitnet_model.py --toets    # zelfcontrole, onder andere tegen gepubliceerde metingen
    python3 tools/bitnet_model.py --model bitnet-2b --context 1024 --stromen 4 --eenheden 4096 --klok 150

Alleen Python 3, geen modellen en geen andere bestanden nodig. Het is een schatting, geen simulatie: per token worden de stappen (ternaire
matrices, uitvoerlaag, attention, vaste kosten per laag) opgeteld, en elke stap duurt zo lang als het traagste van geheugen en rekenwerk.
De ternaire matrices tellen met de klokslagen die de rekenrij in simulatie nodig heeft. Verloren tijd tussen de stappen zit er niet in; echte ontwerpen halen 60 tot 80% van zo'n berekening (zie --toets). [A] = aanname.
"""
import argparse
import functools
import sys
from collections import namedtuple

# ---------------------------------------------------------------- de kaart
ALM, M20K, DSP = 427200, 2713, 1518          # [M] Quartus
M20K_BYTES = 2560                            # 20.480 bits; hooguit 40 bits breed en dan 512 diep
KANALEN = 2
PIEK72 = 266.667e6 * 72                      # bytes per seconde per kanaal over alle 72 datalijnen
PIEK64 = 266.667e6 * 64                      # zonder de 8 lijnen met pariteit
RENDEMENT = 18.3e9 / PIEK72                  # door derden gemeten op eenzelfde kaart: 18,3 GB/s per kanaal, opeenvolgend
DDR = KANALEN * PIEK64 * RENDEMENT           # wat we aanhouden
KABEL = 1.668e6                              # [M] bytes per seconde over JTAG op 15 MHz

# ---------------------------------------------------------------- het ontwerp, allemaal [A]
KLOK = 200e6
EENHEDEN = 4096                              # ternaire eenheden (kies +x, -x of 0 en tel op), samen voor alle stromen
MACS = 512                                   # vermenigvuldigers van 8x8 voor attention en uitvoerlaag, twee per DSP
VAST = 4000                                  # klokslagen per laag en per stroom: normalisatie, RoPE, activatie; de pijplijn van de rekenrij zit in matrix_klokken
ALM_PER_EENHEID = 34.5                       # [M] Quartus, bitnet/proef_quartus.py: 143.563 ALM's voor 4.160 eenheden, 35.853 voor 1.040
PRAKTIJK = (0.6, 0.8)                        # echte ontwerpen tegen deze berekening: twee metingen (0,65 en 0,79), korte context
TRIT = 1.6                                   # bits per gewicht: vijf in een byte (3^5 = 243)

# kv: breedte van sleutels en waarden samen per laag / 2. ffn_n: matrices in de FFN (3 met poort). hoofd: hoe de uitvoerlaag wordt gerekend.
Model = namedtuple("Model", "naam lagen d ffn ffn_n kv vocab hoofd schaal vast")
MODELLEN = {
    "trit-15m": Model("trit, TinyStories 15,7M", 8, 384, 1536, 2, 384, 4096, "int8", 0, 1000),
    "bitcpm-05b": Model("BitCPM4 0,5B", 24, 1024, 4096, 3, 128, 73448, "voorselectie", 0, VAST),
    "bonsai-17b": Model("Ternary Bonsai 1,7B", 28, 2048, 6144, 3, 1024, 151936, "ternair", 128, VAST),
    "falcon-e-1b": Model("Falcon-E 1B", 24, 2048, 9216, 3, 256, 32768, "int8", 0, VAST),
    "bitnet-2b": Model("BitNet b1.58 2B4T", 30, 2560, 6912, 3, 640, 128256, "voorselectie", 0, VAST),
}
RIJEN = 256                                  # voorselectie: ternaire kopie van de uitvoerlaag kiest er 256, die gaan exact met int8


def trits(m):
    """Ternaire gewichten in de lagen."""
    return m.lagen * (2 * m.d * m.d + 2 * m.d * m.kv + m.ffn_n * m.d * m.ffn)


def bits(m):
    return TRIT + (16.0 / m.schaal if m.schaal else 0)          # bij Bonsai een schaal van 16 bits per groep


def matrix_klokken(rij, kol, banen, bytes_):
    """Klokslagen van bitnet/rtl/rekenrij.sv voor een matrix, van start tot de laatste uitkomst. [M] gelijk aan de simulatie (bitnet/rtl_toets.py)."""
    n = 5 * bytes_
    return -(-rij // banen) * -(-kol // n) + (n - 1).bit_length() + 4


def maten(m):
    """(rij, kol) van de ternaire matrices in een laag: q, k, v, o en de FFN. Een laag met weggesneden neuronen telt als een volle."""
    return [(m.d, m.d), (m.kv, m.d), (m.kv, m.d), (m.d, m.d)] + [(m.ffn, m.d)] * (m.ffn_n - 1) + [(m.d, m.ffn)]


@functools.lru_cache(None)
def indeling(m, eenheden):
    """Beste verdeling van de eenheden: (klokslagen per laag, banen, bytes per baan). Rijen en kolommen die niet precies passen kosten tijd.
    Een baan is minstens 4 bytes breed [A]: bij smallere banen kosten de sommen en de uitvoer te veel ruimte."""
    return min((sum(matrix_klokken(r, k, eenheden // (5 * b), b) for r, k in maten(m)), eenheden // (5 * b), b) for b in range(min(4, eenheden // 5), min(eenheden // 5, 256) + 1))


def hoofd(m, soort=None):
    """(bytes uit het geheugen, ternaire bewerkingen, vermenigvuldigingen) van de uitvoerlaag voor een token."""
    n, s = m.vocab * m.d, soort or m.hoofd
    if s == "bf16": return 2 * n, 0, n
    if s == "int8": return n, 0, n
    if s == "ternair": return n * bits(m) / 8, n, 0
    if s == "voorselectie": return n * TRIT / 8 + RIJEN * m.d, n, RIJEN * m.d
    raise ValueError(s)


def kv_bytes(m, context):
    return 2 * m.kv * m.lagen * context                         # int8 [A]


def opslag(m, context):
    """Bytes in het geheugen: lagen, embedding (met wat de uitvoerlaag extra nodig heeft) en KV-cache."""
    n = m.vocab * m.d
    emb = {"int8": n, "ternair": n * bits(m) / 8, "voorselectie": n + n * TRIT / 8, "bf16": 2 * n}[m.hoofd]
    if m.naam.startswith("Falcon"): emb *= 2                    # embedding en uitvoerlaag zijn daar los van elkaar
    return trits(m) * bits(m) / 8, emb, kv_bytes(m, context)


def blokken(m, context):
    """M20K's als alles op de chip staat; een woord van 40 bits houdt 25 trits."""
    op = lambda b: -int(-b // M20K_BYTES)
    return tuple(op(x) for x in opslag(m, context))


def reken(m, context=512, stromen=1, eenheden=EENHEDEN, klok=KLOK, band=DDR, kvband=None, macs=MACS, soort=None):
    """Tijd (s) per stap voor een doorgang die voor elke stroom een token geeft. De gewichten komen een keer langs, de rest per stroom."""
    s, kvband = stromen, kvband or band
    hb, ht, hm = hoofd(m, soort)
    stap = {
        "lagen": (trits(m) * bits(m) / 8 / band, s * m.lagen * indeling(m, eenheden)[0] / klok),
        "uitvoer": (hb / band, s * (ht / (eenheden * klok) + hm / (macs * klok))),
        # elke query (d breed) langs alle sleutels, en alle waarden gewogen opgeteld
        "attention": (s * kv_bytes(m, context) / kvband, s * 2 * m.d * m.lagen * context / (macs * klok)),
        "vast": (0.0, s * m.lagen * m.vast / klok),
    }
    tijd = {k: max(v) for k, v in stap.items()}
    totaal = sum(tijd.values())
    return {"stap": stap, "tijd": tijd, "totaal": totaal, "tps": s / totaal, "per_stroom": 1 / totaal,
            "geheugen": sum(v[0] for v in stap.values()), "rekenen": sum(v[1] for v in stap.values())}


def rem(r):
    k = max(r["tijd"], key=r["tijd"].get)
    g, c = r["stap"][k]
    return "%s (%s)" % (k, "geheugen" if g >= c else "rekenwerk")


def nl(x, n=1):
    return ("{:,.%df}" % n).format(x).replace(",", "_").replace(".", ",").replace("_", ".")


def tabel(kop, rijen):
    print("| " + " | ".join(kop) + " |\n|" + "---|" * len(kop))
    for r in rijen: print("| " + " | ".join(map(str, r)) + " |")
    print()


def tabellen():
    print("DDR4: piek %s GB/s per kanaal (72 lijnen) of %s (64 lijnen); aangehouden %s GB/s voor twee kanalen samen\n" %
          (nl(PIEK72 / 1e9), nl(PIEK64 / 1e9), nl(DDR / 1e9)))
    print("Grootte (MB) en laadtijd over de kabel, context 2048 (trit: 512)")
    rij = []
    for m in MODELLEN.values():
        a, e, k = opslag(m, 512 if m.vocab == 4096 else 2048)
        rij.append((m.naam, nl(trits(m) / 1e6), nl(a / 1e6), nl(e / 1e6), nl(k / 1e6), nl((a + e) / KABEL / 60)))
    tabel(("Model", "trits (miljoen)", "lagen", "embedding en uitvoer", "KV-cache", "laden (min)"), rij)

    print("Uit DDR4, een gesprek, %d eenheden, %d MHz" % (EENHEDEN, KLOK / 1e6))
    rij = []
    for m in list(MODELLEN.values())[1:]:
        for c in (128, 2048):
            r = reken(m, c)
            rij.append((m.naam, c) + tuple(nl(r["tijd"][k] * 1e3) for k in ("lagen", "uitvoer", "attention", "vast")) +
                       (nl(r["tps"], 0), "%s tot %s" % tuple(nl(r["tps"] * p, 0) for p in PRAKTIJK) if c < 512 else "niet geijkt", rem(r)))
    tabel(("Model", "context", "lagen (ms)", "uitvoer", "attention", "vast", "tokens/s berekend", "in de praktijk [A]", "rem"), rij)

    m = MODELLEN["bitnet-2b"]
    print("BitNet 2B4T, context 512: hoe de uitvoerlaag wordt gerekend")
    tabel(("uitvoerlaag", "MB per token", "tokens/s"), [(s, nl((trits(m) * TRIT / 8 + hoofd(m, s)[0]) / 1e6), nl(reken(m, 512, soort=s)["tps"], 0))
                                                        for s in ("bf16", "int8", "voorselectie")])
    print("BitNet 2B4T, context 512: tokens/s bij aantal eenheden en bandbreedte")
    banden = (("64-bits poort, 0,8 GB/s", 0.8e9), ("1 kanaal", DDR / 2), ("2 kanalen", DDR))
    tabel(("eenheden", "ALM's") + tuple(b[0] for b in banden),
          [(n, nl(n * ALM_PER_EENHEID, 0)) + tuple(nl(reken(m, 512, eenheden=n, band=b)["tps"]) for _, b in banden) for n in (128, 512, 1024, 4096, 8192)])
    print("BitNet 2B4T, context 512: meer gesprekken tegelijk")
    tabel(("gesprekken", "samen, tokens/s", "per gesprek", "rem"),
          [(s, nl(r["tps"], 0), nl(r["per_stroom"], 0), rem(r)) for s in (1, 2, 4, 8, 16) for r in (reken(m, 512, s),)])
    print("Snelheid tegen modelgrootte: alles ternair met 1,725 bits per gewicht, alleen het lezen van de gewichten")
    tabel(("miljard gewichten", "GB", "tokens/s, hooguit"), [(nl(g), nl(g * 1.725 / 8, 2), nl(DDR / (g * 1e9 * 1.725 / 8), 0)) for g in (0.5, 1.0, 2.0, 4.0, 8.2)])

    m = MODELLEN["trit-15m"]
    print("trit 15,7M in blok-RAM: M20K's (van %d)" % M20K)
    tabel(("context", "lagen", "embedding", "KV-cache", "samen"), [(c,) + b + ("%d (%s%%)" % (sum(b), nl(100 * sum(b) / M20K, 0)),) for c in (128, 256, 512) for b in (blokken(m, c),)])
    b = blokken(m, 128)
    print("trit 15,7M: snelheid")
    rij = []
    for naam, c, kvb in (("alles op de chip", 128, b[2] * 5 * KLOK), ("KV-cache in DDR4", 512, DDR)):
        for n in (1040, 4160):                              # 16 en 64 banen van 13 bytes: passen goed bij 384 breed
            r = chip(m, c, n, kvb)
            rij.append((naam, c, "%d (%d x %d bytes)" % ((n,) + indeling(m, n)[1:]), nl(r["totaal"] * 1e6), nl(r["tps"], 0), "%s tot %s" % tuple(nl(r["tps"] * p, 0) for p in PRAKTIJK), rem(r)))
    tabel(("opzet", "context", "eenheden", "us per token", "tokens/s berekend", "in de praktijk [A]", "rem"), rij)


def chip(m, context, eenheden, kvband):
    """Gewichten in blok-RAM: elk blok geeft 5 bytes per klokslag, dus het geheugen is daar nooit de rem."""
    b = blokken(m, context)
    return reken(m, context, eenheden=eenheden, band=min(b[0], b[1]) * 5 * KLOK, kvband=kvband)


def toets():
    fout = 0

    def klopt(wat, x, doel, marge=0.01):
        nonlocal fout
        ok = abs(x - doel) <= marge * abs(doel)
        fout += not ok
        print("%-4s %-74s %14.6g  verwacht %.6g" % ("goed" if ok else "FOUT", wat, x, doel))

    b, q, t = MODELLEN["bitnet-2b"], MODELLEN["bonsai-17b"], MODELLEN["trit-15m"]
    klopt("2B4T: ternaire gewichten (PENSA: 2,084 miljard)", trits(b), 2.084e9, 0.001)
    klopt("2B4T: ternaire bytes (PENSA: 416,8 MB)", trits(b) * TRIT / 8, 416.8e6, 0.001)
    klopt("2B4T: lagen op 2 bits + embedding bf16 = bestand van 1,18 GB", trits(b) / 4 + 2 * b.vocab * b.d, 1.18e9)
    klopt("Bonsai 1,7B: alle gewichten (kaart: 1,72 miljard)", trits(q) + q.vocab * q.d, 1.72e9)
    klopt("Bonsai 1,7B: 2,125 bits per gewicht (kaart: 436 MiB)", (trits(q) + q.vocab * q.d) * 2.125 / 8 / 2**20, 436)
    klopt("trit: ternaire gewichten (README: 14,2 miljoen)", trits(t), 14.2e6)
    klopt("trit: alle gewichten (README: 15,7 miljoen)", trits(t) + t.vocab * t.d, 15.7e6)
    klopt("DDR4: 72 lijnen op 2133 MT/s, GB/s", PIEK72 / 1e9, 19.2)
    # gemeten op een KV260: 417,5 MB in 32,80 ms met 12,73 GB/s; 1312 bytes KV-cache per plaats en laag
    klopt("KV260: gewichten van 2B4T op 12,73 GB/s, ms (gemeten 32,80)", trits(b) * TRIT / 8 / 12.73e9 * 1e3, 32.80)
    klopt("KV260: KV-cache per plaats en laag (daar 1312 bytes)", kv_bytes(b, 1) / b.lagen, 1312, 0.03)
    klopt("KV260: ternaire kopie van de uitvoerlaag (daar 65.667.072 bytes)", b.vocab * b.d * TRIT / 8, 65667072, 0.0001)
    # hele tokens: gemeten tegen berekend moet tussen de grenzen van PRAKTIJK liggen. Alleen bij korte context; bij 2048 zakt PENSA verder weg.
    pensa = reken(b, 128, eenheden=2560, klok=104.1e6, band=53.3e9, macs=2048, soort="bf16")["tps"]
    kria = reken(b, 128, eenheden=320, klok=250e6, band=12.73e9)["tps"]
    for wat, gemeten, x in (("PENSA, Alveo U50, context 128", 37.15, pensa), ("KV260, korte context", 16.78, kria)):
        ok = PRAKTIJK[0] <= gemeten / x <= PRAKTIJK[1]; fout += not ok
        print("%-4s %s: gemeten %.2f, berekend %.2f, deel %.2f" % ("goed" if ok else "FOUT", wat, gemeten, x, gemeten / x))
    # de rekenrij, tegen klokslagen uit de simulatie (python3 bitnet/rtl_toets.py)
    for a, doel in (((1, 1, 4, 13), 12), ((5, 66, 4, 13), 15), ((384, 384, 4, 13), 587), ((100, 1536, 4, 13), 611)):
        klopt("rekenrij: matrix %dx%d op %d banen van %d bytes, klokslagen" % a, matrix_klokken(*a), doel, 0)
    klopt("maten per laag tellen op tot alle ternaire gewichten", max(abs(x.lagen * sum(r * k for r, k in maten(x)) / trits(x) - 1) for x in MODELLEN.values()), 0, 0)
    # eigenschappen van het rekenmodel zelf
    r = reken(b)
    klopt("stappen tellen op tot het totaal", sum(r["tijd"].values()), r["totaal"], 1e-12)
    for wat, a, z in (("meer bandbreedte is niet trager", reken(b, band=DDR / 2), r), ("meer eenheden is niet trager", reken(b, eenheden=256), r),
                      ("langere context is niet sneller", reken(b, 4096), r), ("meer stromen geven samen niet minder", r, reken(b, stromen=4))):
        ok = a["tps"] <= z["tps"] * (1 + 1e-12); fout += not ok
        print("%-4s %s" % ("goed" if ok else "FOUT", wat))
    print("%d fout" % fout)
    return fout


def main():
    a = argparse.ArgumentParser(description="tokens per seconde van een ternair taalmodel op de 1768")
    a.add_argument("--toets", action="store_true")
    a.add_argument("--model", choices=MODELLEN)
    a.add_argument("--context", type=int, default=512)
    a.add_argument("--stromen", type=int, default=1)
    a.add_argument("--eenheden", type=int, default=EENHEDEN)
    a.add_argument("--klok", type=float, default=KLOK / 1e6, help="MHz")
    a.add_argument("--band", type=float, default=DDR / 1e9, help="GB/s")
    a.add_argument("--uitvoer", choices=("bf16", "int8", "ternair", "voorselectie"))
    o = a.parse_args()
    if o.toets: sys.exit(1 if toets() else 0)
    if not o.model: return tabellen()
    if min(o.context, o.stromen, o.eenheden, o.klok, o.band) <= 0: a.error("alle getallen moeten groter dan nul zijn")
    r = reken(MODELLEN[o.model], o.context, o.stromen, o.eenheden, o.klok * 1e6, o.band * 1e9, soort=o.uitvoer)
    for k, v in r["stap"].items(): print("%-10s geheugen %9.3f ms   rekenwerk %9.3f ms" % (k, v[0] * 1e3, v[1] * 1e3))
    print("%s tokens/s samen, %s per gesprek; rem: %s" % (nl(r["tps"]), nl(r["per_stroom"]), rem(r)))


if __name__ == "__main__": main()
