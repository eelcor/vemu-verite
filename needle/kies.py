#!/usr/bin/env python3
"""Laat Needle 3 (de C-versie) kiezen uit een lijst.   kies.py "zet het licht aan" lamp="Turn a lamp on or off" muziek="Play music"
Elke keuze krijgt een kans; er wordt geen tekst geschreven. --denk: eerst een regel uitleg laten schrijven, zoals Needle zelf doet. --ijk: trek de voorkeur zonder vraag eraf."""
import json, math, os, subprocess, sys
import numpy as np
from ref import Bestand, Woorden, vraag

HIER = os.path.dirname(os.path.abspath(__file__))
NEUTRAAL = ["Hello", "I have a question", "Can you help me?"]
MODEL = os.path.join(HIER, "model", "needle3.cact")


class Kern:
    def __init__(self, *opties, prog=None, model=MODEL):
        self.p = subprocess.Popen([prog or os.path.join(HIER, "uit", "needle"), model, *map(str, opties)], stdin=-1, stdout=-1, text=True)
        self.w = Woorden(Bestand(model).t[-1]); self.ids = []; self.nul = {}

    def _(self, regel):
        self.p.stdin.write(regel + "\n"); self.p.stdin.flush(); r = self.p.stdout.readline()
        if not r: raise RuntimeError("needle is gestopt")
        return r.split()

    def naar(self, ids):                                                # alleen verwerken wat nieuw is
        n = 0
        while n < min(len(ids), len(self.ids)) and ids[n] == self.ids[n]: n += 1
        n = min(n, len(ids) - 1); self._(f"b {n}")
        r = self._("t " + " ".join(map(str, ids[n:])))
        if int(r[0]) != len(ids) - n: raise ValueError("de tekst is te lang")
        self.ids = list(ids); self.nieuw = len(ids) - n

    def log(self): z = np.array(self._("a"), float); z -= z.max(); return z - math.log(np.exp(z).sum())

    def kies(self, tekst, keuzes, denk=False, ijk=False):               # keuzes: naam -> beschrijving; geeft naam -> kans
        s = self.punten(tekst, keuzes, denk)
        if ijk:                                                         # de voorkeur die hij zonder echte vraag al heeft, gaat eraf
            sl = json.dumps(keuzes)
            if sl not in self.nul:
                r = [self.punten(t, keuzes, False) for t in NEUTRAAL]; self.nul[sl] = {n: sum(a[n] for a in r) / len(r) for n in keuzes}
            teller = self.teller; s = {n: v - self.nul[sl][n] for n, v in s.items()}; self.teller = teller
        m = max(s.values()); t = sum(math.exp(v - m) for v in s.values())
        return {n: math.exp(v - m) / t for n, v in s.items()}

    def punten(self, tekst, keuzes, denk):
        gereedschap = [{"name": n, "description": b, "parameters": {"type": "object", "properties": {}}} for n, b in keuzes.items()]
        basis = [2] + self.w.naar(vraag(tekst, gereedschap)); self.nieuw = 0
        self.naar(basis); teller = self.nieuw
        if denk:
            t = self._("g 60"); t = [int(i) for i in t]
            if 7 in t: basis += t[:t.index(7) + 1] + self.w.naar("\n")
            self.ids = []
        basis += self.w.naar('<tool_call>[{"name":"'); self.naar(basis); teller += self.nieuw
        start = self.log(); s = {}
        for n in keuzes:
            i = self.w.naar(n + '"'); l = start[i[0]]
            for j in range(1, len(i)): self.naar(basis + i[:j]); teller += self.nieuw; l += self.log()[i[j]]
            s[n] = l
        self.teller = teller
        return s


if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if x not in ("--denk", "--ijk")]
    if len(a) < 3: sys.exit(__doc__)
    r = Kern().kies(a[0], dict(x.split("=", 1) if "=" in x else (x, x) for x in a[1:]), "--denk" in sys.argv, "--ijk" in sys.argv)
    for n, k in sorted(r.items(), key=lambda t: -t[1]): print(f"{100 * k:5.1f}%  {n}")
