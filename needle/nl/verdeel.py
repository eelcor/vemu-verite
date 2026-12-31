#!/usr/bin/env python3
"""Verdeelt de lijsten zonder berichten over een aantal schrijvers.   verdeel.py voorbeelden.jsonl map aantal | verdeel.py --terug voorbeelden.jsonl map uit.jsonl"""
import glob, json, os, re, sys
import leer, woorden
from vast import VAST
if sys.argv[1] == "--terug":
    from voegtoe import lijkt
    L = woorden.lees(sys.argv[2]); nr = json.load(open(sys.argv[3] + "/nummers.json")); weg = n = 0; mis = []
    for p in sorted(glob.glob(sys.argv[3] + "/uit_*.txt")):
        for r in open(p):
            m = re.match(r"(\d+)\|(.+)", r.strip())
            if not m or m[1] not in nr: mis.append(r[:60]); continue
            l, k = nr[m[1]]; t = woorden.netjes(m[2])
            if lijkt(t): weg += 1
            else: L[l][1][k].append(t); n += 1
    with open(sys.argv[4], "w") as f:
        for l, (ks, bs) in L.items():
            f.write(json.dumps(dict(lijst=l, keuzes=ks), ensure_ascii=False) + "\n")
            for k, b in bs.items():
                if b: f.write(json.dumps(dict(lijst=l, keuze=k, beurt=0, berichten=list(dict.fromkeys(b))), ensure_ascii=False) + "\n")
    print(n, "erbij;", weg, "weg (lijken op een toetsvraag);", len(mis), "onleesbaar", mis[:3])
else:
    L = woorden.lees(sys.argv[1]); N = int(sys.argv[3]); namen = [l for l in L if l.endswith("/ 0") and not any(L[l][1].values())]; nr = {}; stukken = [[] for _ in range(N)]
    for i, l in enumerate(namen):
        r = [f"## {l[:-4]}"]
        for k, o in L[l][0].items(): nr[str(len(nr) + 1)] = (l, k); r.append(f"{len(nr)} {k.replace('_', ' ')}: {o}")
        stukken[i % N].append("\n".join(r))
    for i, s in enumerate(stukken): open(f"{sys.argv[2]}/opdracht_{i + 1}.txt", "w").write("\n\n".join(s) + "\n")
    json.dump(nr, open(sys.argv[2] + "/nummers.json", "w")); _, nieuw = leer.verdeel(L); print(len(namen), "lijsten,", len(nr), "keuzes; buiten de training:", [l for l in namen if l in nieuw])
