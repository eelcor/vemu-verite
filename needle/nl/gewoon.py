#!/usr/bin/env python3
"""Zet gewone zinnen klaar en vraagt bge-m3 (via ollama) om hun vectoren.   gewoon.py zinnen.tsv voorbeelden.jsonl uit
Maakt uit.txt (een zin per regel) en uit.npy (halve precisie). Kan na afbreken verder. De teksten van lijsten buiten de training en de apart gehouden berichten doen niet mee."""
import os, re, sys, time
import numpy as np
import leer, woorden
from leraar import vec
from voegtoe import V, kaal, difflib


def lijkt(t):                                                           # als in voegtoe.py, maar eerst een snelle zeef
    s = set(kaal(t)); z = " ".join(kaal(t))
    for a, b in V:
        o = len(s & a) / max(1, len(s | a))
        if o >= .6 or o >= .2 and difflib.SequenceMatcher(None, z, b).ratio() >= .8: return True
    return False


if __name__ == "__main__":
    uit = sys.argv[3]
    if not os.path.exists(uit + ".txt"):
        Z = {}
        for r in open(sys.argv[1]):
            t = woorden.netjes(r.split("\t")[2])
            if 2 <= len(t.split()) <= 40: Z.setdefault(" ".join(kaal(t)), t)
        n = len(Z); T = [t for t in Z.values() if not lijkt(t)]; L = woorden.lees(sys.argv[2]); oud, _ = leer.verdeel(L); m = len(T)
        for l in oud + list(leer.VAST): T += [woorden.omschrijf(k, o) for k, o in L[l][0].items()] + [b for x in L[l][1].values() for b in x if not leer.apart(b)]
        T = sorted(set(T), key=lambda t: (len(t), t)); print(n, "verschillende zinnen,", n - m, "weg (lijken op een toetsvraag),", len(T), "met de voorbeelden erbij", flush=True); open(uit + ".txt", "w").write("\n".join(T) + "\n")
    T = open(uit + ".txt").read().split("\n")[:-1]; f = np.lib.format.open_memmap(uit + ".npy", "r+" if os.path.exists(uit + ".npy") else "w+", np.float16, (len(T), 1024)); a = time.time(); B = 64; gedaan = 0             # met 256 tegelijk breekt ollama de verbinding af
    for i in range(0, len(T), B):
        if f[min(i + B, len(T)) - 1].any(): continue
        f[i:i + B] = vec(T[i:i + B], B); gedaan += 1
        if gedaan % 500 == 1: print(i, "van", len(T), round(time.time() - a), "s", flush=True)
    f.flush(); print("klaar", len(T), round(time.time() - a), "s", flush=True)
