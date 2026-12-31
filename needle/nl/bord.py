#!/usr/bin/env python3
"""Laat het Nederlandse beslismodel kiezen op de 1768. Het ontwerp trit_1768 moet al op de kaart staan; dit programma laadt nooit een ontwerp, alleen het model.
    bord.py model.pt [--vrtjtag pad] [--mhz 15]                  de 144 vragen uit ../proef.py: goed of fout, gelijk aan C, en de tijd
    bord.py model.pt --vraag "de melk is op" lijstje="Iets op het lijstje zetten." weer="Het weer opvragen."
    bord.py model.pt --nep                                       zonder kaart: een nagemaakte kaart die met kern.c rekent"""
import os, sys, tempfile, time
import numpy as np
HIER = os.path.dirname(os.path.abspath(__file__)); B = os.path.join(HIER, "..", "..", "bitnet"); sys.path[:0] = [HIER, B, os.path.join(HIER, "..", "..", "tools")]
import beslis, trit1768 as T, woorden
from vast import VAST


def main():
    a = sys.argv[1:]; opt = {k: a[a.index(k) + 1] for k in ("--vrtjtag", "--mhz") if k in a}; m, W = beslis.laad(a[0]); fout = 0
    with tempfile.TemporaryDirectory() as w:
        prog = T.bouw_pak(w)
        if "--vraag" in a:
            i = a.index("--vraag"); ks = dict(x.split("=", 1) for x in a[i + 2:] if "=" in x); lijsten = {"eigen": (ks, [(None, "", a[i + 1])])}
        else:
            sys.path.insert(0, os.path.join(HIER, "..")); import importlib.util
            s = importlib.util.spec_from_file_location("needle_kies", os.path.join(HIER, "..", "kies.py")); k = importlib.util.module_from_spec(s); s.loader.exec_module(k); sys.modules["kies"] = k
            from proef import VRAGEN
            lijsten = {l: (ks, [(g, "en nl".split()[t], x[t]) for t in (0, 1) for s, g, *x in VRAGEN if s == l]) for l, (_, ks) in VAST.items()}
        kaart = None; tel = {}; klok = []; wand = []; lang = []; gelijk = n = 0
        for l, (ks, vr) in lijsten.items():
            pad = f"{w}/{l}.trit"; beslis.maak(m, W, ks, pad); pak = [prog, pad, "32", "26"]
            if "--nep" in a: from pagina_toets import NepKaart; kaart = NepKaart(pak, 256)
            elif not kaart: import kaart1768; kaart = kaart1768.Kaart(opt.get("--vrtjtag"), float(opt.get("--mhz", 15)))
            t = T.Trit(kaart, pak); b = time.time(); nw, ok, g = t.laad(); print(f"{l}: model geladen, {nw} woorden in {time.time() - b:.1f} s, controlegetal {'klopt' if ok else 'FOUT'}", flush=True)
            if not ok: kaart.dicht(); return 1
            namen = list(ks)
            for goed, taal, x in vr:
                ids = [0] + W.naar(woorden.netjes(x))[:254] + [0]; b = time.perf_counter(); u, tijd = t.schrijf(ids, len(ids)); wand.append(1e3 * (time.perf_counter() - b)); r = u[-1]; n += 1
                anders = t.anders(ids, u); gelijk += not anders and not r[2]; klok.append(tijd / t.khz); lang.append(len(ids)); i = r[0] - woorden.EERSTE; kz = namen[i] if 0 <= i < len(namen) else "(geen keuze)"
                if goed is None: print(f"{x!r} -> {kz}   {klok[-1]:.2f} ms op de kaart")
                else: tel.setdefault((l, taal), []).append(kz == goed)
        kaart.dicht()
        if tel: print(" ".join(f"{l} {t} {sum(v)}/{len(v)}" for (l, t), v in tel.items()))
        print(f"gelijk aan C, alle 4.096 uitkomsten: {gelijk}/{n}; {np.mean(lang):.1f} woorddelen; op de kaart mediaan {np.median(klok):.2f} ms (minst {min(klok):.2f}, meest {max(klok):.2f}) bij {t.khz / 1000:.0f} MHz; met de kabel erbij {np.median(wand):.1f} ms"); return gelijk != n


if __name__ == "__main__": sys.exit(main())
