#!/usr/bin/env python3
"""Voegt geschreven voorbeelden (keuze|bericht) toe en haalt alles weg wat op een vraag uit ../proef.py lijkt.   voegtoe.py in.jsonl uit.jsonl huis=a.txt loket=b.txt"""
import collections, difflib, json, re, sys
import woorden
from vast import VAST
from proef_tekst import verboden
kaal = lambda t: re.sub(r"[^\w ]", "", t.lower()).split()
V = [(set(kaal(v)), " ".join(kaal(v))) for v in verboden()]
def lijkt(t):
    s = set(kaal(t)); z = " ".join(kaal(t)); return any(len(s & a) / max(1, len(s | a)) >= .6 or difflib.SequenceMatcher(None, z, b).ratio() >= .8 for a, b in V)
if __name__ == "__main__":
    L = woorden.lees(sys.argv[1]); f = open(sys.argv[2], "w"); weg = 0; ex = []
    for a in sys.argv[3:]:
        l, pad = a.split("=", 1); L.setdefault(l, (VAST[l][1], {k: [] for k in VAST[l][1]}))
        for r in open(pad):
            k, t = r.rstrip("\n").split("|", 1); L[l][1][k].append(woorden.netjes(t))
    for l, (ks, bs) in L.items():
        f.write(json.dumps(dict(lijst=l, keuzes=ks), ensure_ascii=False) + "\n")
        for k, b in bs.items():
            b = list(dict.fromkeys(b)); g = [t for t in b if not lijkt(t)]; ex += [t for t in b if t not in set(g)]
            if g: f.write(json.dumps(dict(lijst=l, keuze=k, beurt=0, berichten=g), ensure_ascii=False) + "\n")
    print("weg omdat ze op een toetsvraag lijken:", len(ex), ex[:12])
