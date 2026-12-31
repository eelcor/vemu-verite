#!/usr/bin/env python3
"""Vectoren van bge-m3 (via ollama op deze computer) voor alle teksten, als leraar en als vergelijking.   leraar.py voorbeelden.jsonl leraar.npz | leraar.py --proef voorbeelden.jsonl"""
import json, os, sys, time, urllib.request
import numpy as np
import woorden

def vec(teksten, n=64):
    r = []
    for i in range(0, len(teksten), n):
        q = urllib.request.Request("http://localhost:11434/api/embed", json.dumps(dict(model="bge-m3", input=teksten[i:i + n], keep_alive="2m")).encode()); r += json.load(urllib.request.urlopen(q, timeout=120))["embeddings"]
        if i % 6400 == 0 and i: print(i, "van", len(teksten), flush=True)
    r = np.array(r, np.float32); return r / np.linalg.norm(r, axis=1, keepdims=True)

if __name__ == "__main__":
    if sys.argv[1] == "--proef":
        from vast import VAST; sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")); from proef import VRAGEN; uit = []
        for s, (_, ks) in VAST.items():
            o = vec([woorden.omschrijf(k, t) for k, t in ks.items()])
            for i in (0, 1): q = [(v[1], v[2 + i]) for v in VRAGEN if v[0] == s]; uit.append(f"{s} {'en nl'.split()[i]} {sum(list(ks)[j] == g for (g, _), j in zip(q, (vec([x for _, x in q]) @ o.T).argmax(1)))}/{len(q)}")
        print("bge-m3, zonder leren:", *uit)
        if len(sys.argv) > 2:                                           # en met leren: per keuze het gemiddelde van de voorbeelden erbij
            L = woorden.lees(sys.argv[2]); uit = []
            for s, (_, ks) in VAST.items():
                o = np.array([vec(L[s][1][k]).mean(0) for k in ks]); o /= np.linalg.norm(o, axis=1, keepdims=True)
                for i in (0, 1): q = [(v[1], v[2 + i]) for v in VRAGEN if v[0] == s]; uit.append(f"{s} {'en nl'.split()[i]} {sum(list(ks)[j] == g for (g, _), j in zip(q, (vec([x for _, x in q]) @ o.T).argmax(1)))}/{len(q)}")
            print("bge-m3, gemiddelde van de voorbeelden:", *uit)
    else:
        a = time.time(); T = sorted({t for ks, bs in woorden.lees(sys.argv[1]).values() for t in [woorden.omschrijf(k, o) for k, o in ks.items()] + [b for x in bs.values() for b in x]}, key=len); np.savez(sys.argv[2], t=np.array(T, object), v=vec(T).astype(np.float16)); print(len(T), "teksten", round(time.time() - a), "s")
