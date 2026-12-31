#!/usr/bin/env python3
"""Eerlijke vergelijking: dezelfde voorbeelden, maar zonder taalmodel. Losse woorden en groepjes letters, met een rechte scheiding.   letters.py voorbeelden.jsonl"""
import sys, zlib, os
import numpy as np
import woorden
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")); from proef import VRAGEN
N = 1 << 14
def v(t):
    x = np.zeros(N, np.float32); t = " " + t.lower() + " "
    for w in t.split() + [t[i:i + n] for n in (3, 4, 5) for i in range(len(t) - n + 1)]: x[zlib.crc32(w.encode()) % N] = 1
    return x / np.linalg.norm(x)
if __name__ == "__main__":
    L = woorden.lees(sys.argv[1]); uit = []
    for s in ("huis", "loket"):
        ks = list(L[s][0]); X = np.array([v(t) for k in ks for t in L[s][1][k]]); y = np.array([i for i, k in enumerate(ks) for _ in L[s][1][k]]); Y = (y[:, None] == np.arange(len(ks))) * 1.; W = X.T @ np.linalg.solve(X @ X.T + .3 * np.eye(len(X)), Y - Y.mean(0))
        for t in (0, 1): q = [x for x in VRAGEN if x[0] == s]; uit.append(f"{s} {'en nl'.split()[t]} {sum(ks[int((v(x[2 + t]) @ W + Y.mean(0)).argmax())] == x[1] for x in q)}/{len(q)}")
    print("zonder taalmodel:", *uit)
