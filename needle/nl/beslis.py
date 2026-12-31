#!/usr/bin/env python3
"""Laat het Nederlandse beslismodel kiezen, met de C-versie van trit (alleen gehele getallen, zoals op de kaart).
    beslis.py model.pt "de melk is op" boodschappen="iets op het lijstje zetten" weer="de weersverwachting"
    beslis.py model.pt --proef                     de 144 vragen uit ../proef.py, met de Nederlandse omschrijvingen
    beslis.py model.pt --maak uit.trit naam=...    alleen het modelbestand met deze keuzes maken"""
import os, subprocess, sys, tempfile, time
import numpy as np, torch
HIER = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HIER)
import model, woorden
GROOT = 4                                                               # de rijen van de keuzes staan zoveel keer groter in de tabel: zelfde volgorde onderling, maar gewone woorden winnen niet meer
TRIT = os.path.join(HIER, "..", "..", "bitnet", "uit", "trit")


def laad(pad): st = torch.load(pad, map_location="cpu"); m = model.Trit(); m.load_state_dict(st["m"]); m.eval(); return m, woorden.Lijst(st["samen"])


@torch.no_grad()
def maak(m, W, keuzes, pad):                                            # rekent per keuze een rij uit en zet die in de woordtabel
    r = [m(torch.tensor([[0] + W.naar(woorden.omschrijf(k, o))[:model.CTX - 2] + [0]]))[0, -1] for k, o in keuzes.items()]; model.schrijf(m, W, pad, GROOT * m.rij(torch.stack(r)))


def vraag(pad, W, tekst, n):                                            # -> (kans per keuze, beste van de hele woordenlijst, aantal woorddelen)
    ids = [0] + W.naar(woorden.netjes(tekst))[:model.CTX - 2] + [0]; u = subprocess.run([TRIT, pad, "--logits", ",".join(map(str, ids))], capture_output=True, text=True, check=True).stdout.strip().split("\n")[-1]
    z = np.array(u.split(), float); k = z[woorden.EERSTE:woorden.EERSTE + n] / GROOT; p = np.exp(k - k.max()); return p / p.sum(), int(z.argmax()) - woorden.EERSTE, len(ids)


if __name__ == "__main__":
    m, W = laad(sys.argv[1]); a = sys.argv[2:]
    with tempfile.TemporaryDirectory() as t:
        if a[0] == "--proef":
            sys.path.insert(0, os.path.join(HIER, "..")); from proef import VRAGEN; from vast import VAST; from concurrent.futures import ThreadPoolExecutor
            tot = {}; zeker = []; zelf = 0; lang = []
            for s, (_, ks) in VAST.items():
                maak(m, W, ks, f"{t}/{s}.trit"); q = [(g, "en nl".split()[i], x[i]) for l, g, *x in VRAGEN if l == s for i in (0, 1)]
                with ThreadPoolExecutor(4) as p: r = list(p.map(lambda x: vraag(f"{t}/{s}.trit", W, x[2], len(ks)), q))
                for (g, taal, x), (k, b, n) in zip(q, r):
                    i = int(k.argmax()); ok = list(ks)[i] == g; tot.setdefault((s, taal), []).append(ok); zelf += b == i; lang.append(n)
                    if taal == "nl": zeker += [ok] * int(k[i] >= .8)
                    if not ok and taal == "nl" and "--stil" not in a: print(f"  fout: {x!r}: {list(ks)[i]} ({100 * k[i]:.0f}%), moest {g} zijn")
            print(" ".join(f"{s} {l} {sum(v)}/{len(v)}" for (s, l), v in tot.items()), f"| Nederlands, 80% of meer zeker: {sum(zeker)}/{len(zeker)} | keuze is ook het beste woord: {zelf}/{len(lang)} | gemiddeld {np.mean(lang):.1f} woorddelen")
        elif a[0] == "--maak": maak(m, W, dict(x.split("=", 1) for x in a[2:]), a[1])
        else:
            ks = dict(x.split("=", 1) if "=" in x else (x, x) for x in a[1:]); maak(m, W, ks, t + "/m.trit"); k, _, _ = vraag(t + "/m.trit", W, a[0], len(ks))
            for n, p in sorted(zip(ks, k), key=lambda x: -x[1]): print(f"{100 * p:5.1f}%  {n}")
