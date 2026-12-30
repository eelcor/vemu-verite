#!/usr/bin/env python3
"""Meet de snelheid van het DDR4 op de 1768 met het ontwerp bitnet/rtl/meting_1768.sv. Dat moet al op de kaart staan; dit programma laadt nooit zelf iets.

    python3 bitnet/meting.py [--mb 1024] [--mhz 15] [--vrtjtag fpga1768/host/linux/op_afstand.sh]

Per kanaal en met beide tegelijk: een patroon schrijven, teruglezen en vergelijken, met aanvragen van 2 tot 64 woorden van 64 bytes."""
import argparse, os, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
KLOK, NAAM = 200e6, 0x4444524D4554454E


def ontleed(st):
    """st(n) geeft een statuswoord van 64 bits. Uitkomst: {totaal, cal, bezig, kanalen: [...]}."""
    v = st(1); uit = {"totaal": v >> 32, "bezig": v & 3, "gelukt": v >> 2 & 3, "mislukt": v >> 4 & 3, "kanalen": []}
    for k in (4, 8):
        a, b, c = st(k), st(k + 1), st(k + 2)
        uit["kanalen"].append({"tijd": a >> 32, "gat": a & 0xFFFFFFFF, "fouten": b >> 32, "pariteit": b & 0xFFFFFFFF, "woorden": c >> 32, "eerste": c & 0xFFFFFFFF})
    return uit


def gb(woorden, klokslagen): return woorden * 64 * KLOK / max(klokslagen, 1) / 1e9


def opdracht(op, adres, lengte, kanalen, zaad, blok, wat): op(20, adres); op(21, lengte); op(22, kanalen << 16 | zaad << 8 | blok); op(23, wat)


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--mb", type=int, default=1024, help="hoeveelheid per kanaal, hooguit 2047"); a.add_argument("--mhz", type=float, default=15); a.add_argument("--vrtjtag"); a = a.parse_args()
    import kaart1768
    kaart = kaart1768.Kaart(a.vrtjtag, a.mhz); n = min(a.mb, 2047) * 2**20 // 64; fout = 0
    if kaart.st(0) != NAAM: raise SystemExit("het meetontwerp staat niet op de kaart")

    def wacht():
        t = time.time()
        while True:
            u = ontleed(kaart.st)
            if not u["bezig"]: return u
            if time.time() - t > 10: raise SystemExit("de meting blijft hangen: %s" % u)
            time.sleep(.02)
    t = time.time()
    while ontleed(kaart.st)["gelukt"] != 3:
        if time.time() - t > 3: raise SystemExit("de kalibratie van het DDR4 lukt niet: %s" % ontleed(kaart.st))
        time.sleep(.1)
    for kanalen in (1, 2, 3):
        namen = {1: "kanaal 1", 2: "kanaal 2", 3: "beide kanalen"}[kanalen]
        opdracht(kaart.op, 0, n, kanalen, 16 + kanalen, 5, 1); u = wacht(); print("%s, %d MB per kanaal: schrijven %.2f GB/s" % (namen, n * 64 >> 20, gb(n * bin(kanalen).count("1"), u["totaal"])))
        for blok in (1, 2, 3, 4, 5, 6):
            opdracht(kaart.op, 0, n, kanalen, 16 + kanalen, blok, 2); u = wacht(); d = [u["kanalen"][k] for k in (0, 1) if kanalen >> k & 1]
            f = sum(x["fouten"] + x["pariteit"] for x in d) + sum(x["woorden"] != n for x in d); fout += f
            print("    lezen per %2d: %.2f GB/s, eerste antwoord na %s ns, langste gat %s ns, %d fout" % (1 << blok, gb(n * len(d), u["totaal"]), "/".join("%d" % (x["eerste"] * 5) for x in d), "/".join("%d" % (x["gat"] * 5) for x in d), f))
    kaart.dicht(); print("%d fout" % fout); return bool(fout)


if __name__ == "__main__": sys.exit(main())
