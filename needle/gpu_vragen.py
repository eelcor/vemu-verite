#!/usr/bin/env python3
"""Maakt vragen.json voor gpu.py uit de proef: de woorddelen per vraag, en wat de C-versie koos.   gpu_vragen.py > needle/uit/vragen.json"""
import json
from kies import Kern, NEUTRAAL
from proef import HUIS, LOKET, VRAGEN
from ref import vraag
from concurrent.futures import ThreadPoolExecutor

def maak(deel):
    k = Kern(); uit = []
    for lijst, tekst, goed in deel:
        ks = HUIS if lijst == "huis" else LOKET; g = [{"name": n, "description": b, "parameters": {"type": "object", "properties": {}}} for n, b in ks.items()]
        ids = [2] + k.w.naar(vraag(tekst, g)) + k.w.naar('<tool_call>[{"name":"'); s = k.punten(tekst, ks, False)
        uit.append(dict(lijst=lijst, goed=None if goed is None else list(ks).index(goed), ids=ids, keuzes=[k.w.naar(n + '"') for n in ks], ruw_c=max(range(len(ks)), key=lambda i: s[list(ks)[i]])))
    return uit

if __name__ == "__main__":
    v = [(s, t[l], g) for l in (0, 1) for s, g, *t in VRAGEN] + [(s, t, None) for s in ("huis", "loket") for t in NEUTRAAL]
    with ThreadPoolExecutor(4) as p: r = sum(p.map(maak, [[x for x in v if x[0] == s][i::2] for s in ("huis", "loket") for i in (0, 1)]), [])
    for s in ("huis", "loket"):
        a = [x for x in r if x["lijst"] == s]; n = 0
        while all(x["ids"][n] == a[0]["ids"][n] for x in a): n += 1
        for x in a: x["kop"], x["rest"] = x["ids"][:n], x["ids"][n:]; del x["ids"]
    print(json.dumps(r))
