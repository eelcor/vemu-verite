#!/usr/bin/env python3
"""Toetst de livepagina van trit1768.py zonder kaart:  python3 bitnet/pagina_toets.py   (alleen Python 3 en een C-compiler, een paar seconden)
Een nagemaakte kaart krijgt dezelfde opdrachten als de echte en rekent met kern.c."""
import json, os, sys, tempfile, urllib.error, urllib.request
sys.dont_write_bytecode = True
from trit_toets import MATEN, klaarzetten
import trit1768 as T


class NepKaart:
    """trit_1768 voor de bediening: laden met controlegetal, een begin aannemen, schrijven tot het eindtoken of tot het maximum."""
    alle = []

    def __init__(self, pak, ctx, naam=T.NAAM): self.pak, self.ctx, self.naam, self.n, self.h, self.beg, self.uit, self.kapot, self.open, self.weg = pak, ctx, naam, 0, 0, {}, [], None, True, False; self.alle.append(self)
    def dicht(self): self.open = False

    def zend(self, kop, d):
        assert kop == "f %d" % len(d)
        for i in range(0, len(d), 8): self.h = T.draai1(self.h) ^ int.from_bytes(d[i:i + 8], "big"); self.n += 1

    def st(self, i):
        if self.weg: raise SystemExit("vrtjtag is gestopt")
        return [self.naam, len(self.uit) * 1000 << 32 | len(self.uit) << 16, self.n << 32 | self.ctx << 16, self.h, 180000][i]

    def op(self, o, v=0):
        if o == 25: self.n = self.h = 0
        elif o == 21: self.beg[v >> 16] = v & 0xFFFF
        elif o == 22: self.begin, self.hoog = v & 0x1FF, v >> 16 & 0x1FF
        elif o == 23:
            t = [self.beg[i] for i in range(self.begin)]; pl = T.subprocess.run
            while True:
                s = pl([*self.pak, "uit", str(self.ctx), ",".join(map(str, t)), ",".join("%d" % (i >= self.begin - 1) for i in range(len(t)))], check=True, capture_output=True, text=True).stdout
                self.uit = [x or (0, 0) for x in T.verwacht(s)]
                if self.uit[-1][0] == v or len(t) == self.hoog: break
                t.append(self.uit[-1][0])

    def lees(self, a, n):
        d = b"".join((b << 32 | 1000).to_bytes(8, "big") + (h ^ (i == self.kapot)).to_bytes(8, "big") for i, (b, h) in enumerate(self.uit)); assert a == 0 and len(d) == n; return d


def main():
    fout = 0

    def goed(naam, ok):
        nonlocal fout; fout += not ok; print(("goed " if ok else "FOUT ") + naam)
    with tempfile.TemporaryDirectory() as w:
        prog = T.bouw_pak(w); t, _, _ = klaarzetten(w, 0); P, by, ctx = MATEN[0][1], MATEN[0][2], MATEN[0][6]; pak = [prog, t + ".trit", str(P), str(by)]
        v = T.Verteller(lambda: T.Trit(NepKaart(pak, ctx), pak)); v.open(); k = NepKaart.alle[0]; n, h = k.n, k.h
        goed("model laden: %d woorden, controlegetal" % n, n > 100 and v.trit.laad(True)[1] and (k.n, k.h) == (n, h))
        s, adres = T.serveer(v, 0, "geheim")

        def haal(pad, d=None):
            try:
                with urllib.request.urlopen(adres + pad, None if d is None else d.encode(), timeout=60) as r: return r.status, r.read().decode()
            except urllib.error.HTTPError as f: return f.code, ""
        c, p = haal(""); goed("de pagina, met de code in het adres", c == 200 and "<textarea" in p)
        kaal = adres.replace("geheim/", ""); echt = adres; adres = kaal; goed("zonder de code niets", haal("")[0] == haal("schrijf", "a")[0] == 404); adres = echt
        c, d = haal("schrijf", "ab \u201cba\u201d"); r = json.loads(d); wil = T.subprocess.run([*pak, "schrijf", str(ctx), str(ctx), 'ab "ba"'], check=True, capture_output=True, text=True).stdout.strip().split(","); toks = v.trit.tokens('ab "ba"')
        m = r.get("geschreven", 0); goed("een verhaal: %d tokens, zelfde als C, met rechte aanhalingstekens" % m, c == 200 and r["begin"] == 'ab "ba"' and m > 0 and [x[0] for x in v.oud[r["nr"]][1][len(toks) - 1:]] == [int(x) for x in wil[len(toks):len(toks) + m]])
        goed("cijfers en stukken tekst", len(r["stukken"]) == m - r["af"] and abs(r["tps"] - 180000) < 1 and r["ctx"] == ctx)
        x = json.loads(haal("toets", str(r["nr"]))[1]); goed("vergelijken met C", x == {"anders": 0, "tokens": m, "uitkomsten": len(v.trit.woorden)})
        k.kapot = len(toks) - 1; r = json.loads(haal("schrijf", "ab")[1]); k.kapot = r["erin"] - 1; r = json.loads(haal("schrijf", "ab")[1]); x = json.loads(haal("toets", str(r["nr"]))[1]); k.kapot = None; goed("een verkeerde uitkomst valt op", x["anders"] == 1)
        goed("leeg begin", json.loads(haal("schrijf", " ")[1])["erin"] == 1)
        goed("te lang begin", "te lang" in json.loads(haal("schrijf", "a b " * 100)[1])["fout"] and haal("schrijf", "a" * 9000)[0] == 413)
        goed("onbekend verhaal", all("fout" in json.loads(haal("toets", q)[1]) for q in ("999", "x", "\u00b2")))
        k.weg = True; r = json.loads(haal("schrijf", "ab")[1]); goed("kaart weg: melding", "antwoordt niet" in r.get("fout", "") and not k.open)
        r = json.loads(haal("schrijf", "ab")[1]); goed("daarna opnieuw verbinden en laden", "fout" not in r and len(NepKaart.alle) == 2 and NepKaart.alle[1].n == n); s.shutdown()
        try: T.Trit(NepKaart(pak, ctx, 5), pak); ok = False
        except SystemExit: ok = not NepKaart.alle[-1].open
        goed("een ander ontwerp op de kaart wordt geweigerd", ok)
    print("%d fout" % fout); return bool(fout)


if __name__ == "__main__": sys.exit(main())
