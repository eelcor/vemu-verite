#!/usr/bin/env python3
"""Vergelijkt het model, bge-m3 en tellen zonder taalmodel op de voorbeelden die buiten de training bleven, en op lijsten die het model nooit zag.   apart.py model.pt voorbeelden.jsonl leraar.npz"""
import sys
import numpy as np, torch
import beslis, leer, woorden
from letters import v as tel
leer.APP = "cpu"; m, W = beslis.laad(sys.argv[1]); L = woorden.lees(sys.argv[2]); z = np.load(sys.argv[3], allow_pickle=True); LV = dict(zip(z["t"], z["v"].astype(np.float32)))
for groep, namen, alles in (("huis", ["huis"], 0), ("loket", ["loket"], 0), ("nieuwe lijsten", [l for l in leer.verdeel(L)[1] if any(L[l][1].values())], 1)):
    g = np.zeros(4); n = 0
    for l in namen:
        ks = list(L[l][0]); O = [woorden.omschrijf(k, L[l][0][k]) for k in ks]; T = [(i, b) for i, k in enumerate(ks) for b in L[l][1][k] if alles or leer.apart(b)]; TR = [] if alles else [(i, b) for i, k in enumerate(ks) for b in L[l][1][k] if not leer.apart(b)]
        y = np.array([i for i, _ in T]); n += len(y); g[0] += ((leer.vectoren(m, W, [b for _, b in T]) @ m.rij(leer.vectoren(m, W, O)).detach().T).argmax(1).numpy() == y).sum(); m.eval()
        Q = np.array([LV[b] for _, b in T]); g[1] += ((Q @ np.array([LV[o] for o in O]).T).argmax(1) == y).sum()
        if TR:
            t = np.array([i for i, _ in TR]); o = np.array([np.mean([LV[b] for i, b in TR if i == k], 0) for k in range(len(ks))]); g[2] += ((Q @ (o / np.linalg.norm(o, axis=1, keepdims=True)).T).argmax(1) == y).sum()
            X = np.array([tel(b) for _, b in TR]); Y = (t[:, None] == np.arange(len(ks))) * 1.; w = X.T @ np.linalg.solve(X @ X.T + .3 * np.eye(len(X)), Y - Y.mean(0)); g[3] += ((np.array([tel(b) for _, b in T]) @ w + Y.mean(0)).argmax(1) == y).sum()
    print(f"{groep}: model {g[0]:.0f}/{n}, bge-m3 zonder leren {g[1]:.0f}/{n}" + ("" if alles else f", bge-m3 met voorbeelden {g[2]:.0f}/{n}, tellen {g[3]:.0f}/{n}"))
