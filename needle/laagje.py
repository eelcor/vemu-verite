#!/usr/bin/env python3
"""Een klein beslislaagje op Needle 3, geleerd uit een paar voorbeelden per keuze. Needle leest alleen de zin zelf (een tiental woorden), er komt geen lijst met keuzes in.
Toets: telkens een vraag weglaten, samen met de vertaling ervan, en leren van de rest (per keuze 3 vragen, in twee talen).   laagje.py [opties voor needle]"""
import sys, zlib
import numpy as np
from kies import Kern
from proef import VRAGEN


def kenmerk(kern, tekst):                                               # gemiddelde over de zin van de laatste laag
    kern._("b 0"); kern.ids = []; r = []
    for i in kern.w.naar(tekst): kern._(f"t {i}"); r.append(np.array(kern._("v"), float))
    r = np.array(r); r /= np.sqrt((r ** 2).mean(1, keepdims=True)); return r.mean(0)


def letters(tekst, n=4096):                                             # vergelijking zonder taalmodel: losse woorden en groepjes van drie letters
    v = np.zeros(n); t = tekst.lower(); w = t.split()
    for x in w + [t[i:i + 3] for i in range(len(t) - 2)]: v[zlib.crc32(x.encode()) % n] += 1
    return np.sqrt(v) / np.linalg.norm(np.sqrt(v))


def leer(X, y):                                                         # per keuze het gemiddelde van de voorbeelden; elke keuze telt even zwaar
    m, s = X.mean(0), X.std(0) + 1e-3 * X.std(); Z = (X - m) / s; Z /= np.linalg.norm(Z, axis=1, keepdims=True)
    W = np.array([Z[y == k].mean(0) for k in range(y.max() + 1)]); return m, s, (W / np.linalg.norm(W, axis=1, keepdims=True)).T


def toets(F):                                                 # F[taal][vraag]
    uit = {}
    for set_ in ("huis", "loket"):
        nr = [i for i, v in enumerate(VRAGEN) if v[0] == set_]; ks = sorted({VRAGEN[i][1] for i in nr}); y = np.array([ks.index(VRAGEN[i][1]) for i in nr])
        for leertaal in ("beide", "en"):
            for t in (0, 1): uit[set_, leertaal, "en nl".split()[t]] = 0
            for a, i in enumerate(nr):
                rest = [b for b in range(len(nr)) if b != a]; talen = (0, 1) if leertaal == "beide" else (0,)
                X = np.concatenate([F[t][[nr[b] for b in rest]] for t in talen]); m, s, W = leer(X, np.tile(y[rest], len(talen)))
                for t in (0, 1): uit[set_, leertaal, "en nl".split()[t]] += int(((F[t][i] - m) / s @ W).argmax() == y[a])
    return uit


def toon(naam, u): print(f"{naam:14}", "  ".join(f"{s} {t} {v}/{40 if s == 'huis' else 32}{' (alleen Engels geleerd)' if l == 'en' else ''}" for (s, l, t), v in u.items()), flush=True)


if __name__ == "__main__":
    F = [np.array([letters(v[2 + t]) for v in VRAGEN]) for t in (0, 1)]; toon("zonder model", toets(F))
    k = Kern(*sys.argv[1:]); F = [np.array([kenmerk(k, v[2 + t]) for v in VRAGEN]) for t in (0, 1)]
    toon(" ".join(sys.argv[1:]) or "20 lagen", toets(F))
