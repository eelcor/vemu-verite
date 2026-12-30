#!/usr/bin/env python3
"""Toetst het bordontwerp van trit (rtl/trit_1768.sv) via de JTAG-kant, met een klein zelfgemaakt model:  python3 bitnet/bord_toets.py   (Icarus, drie minuten)
Laden, tweemaal zelf laten doorschrijven, en elke uitkomst via het controlegetal vergelijken met kern.c."""
import os, sys, tempfile
sys.dont_write_bytecode = True
from trit_toets import HIER, R, BRON, MATEN, doe, klaarzetten
import trit1768


def main():
    with tempfile.TemporaryDirectory() as w:
        prog = trit1768.bouw_pak(w); fout = 0
        t, opties, _ = klaarzetten(w, 5); naam, P, by, _, _, _, ctx, _ = MATEN[5]; pak = [prog, t + ".trit", P, by]
        v, h = trit1768.stromen(open(t + ".hex").read().split()); r = ["o 25 0"]; n = 0
        for k, x in v.items():
            open("%s/v%d" % (w, k), "w").write("".join("%016x\n" % y for y in x)); r += ["o 20 %x" % k, "f %s/v%d %d" % (w, k, len(x))]; n += len(x)
        r += ["s 0", "s 2", "s 3"]; proeven = [([3, 200, 17, 9], 6, True), ([3, 77], 4, False), ([3], ctx, False)]
        for tok, hoog, alles in proeven: r += ["o %d %x" % x for x in trit1768.opdrachten(tok, 9999, hoog, alles, True)] + ["w", "s 1", "r 0 %d" % (2 * hoog)]
        open(w + "/f", "w").write("\n".join(r) + "\n")
        bron = [R + "tb_bord.sv", R + "trit_1768.sv", HIER + "/../fpga1768/jtag_brug.sv"] + [R + b for b in BRON if b != "tb_trit.sv"]
        doe("iverilog", "-g2012", "-o", w + "/b", "-s", "tb_bord", *[o.replace("tb_trit", "tb_bord") for o in opties], *bron)
        s = doe("vvp", w + "/b", "+f=" + w + "/f", timeout=1500).splitlines(); st = {}; blok = [[]]
        for x in s:
            d = x.split()
            if d[0] == "s" and d[1] == "1": blok.append([int(d[2], 16)])
            elif d[0] == "s": st[int(d[1])] = int(d[2], 16)
            elif d[0] == "r": blok[-1].append(int(d[1], 16))
        goed = st.get(0) == trit1768.NAAM and st.get(3) == h and st.get(2, 0) >> 32 == n and "HANGT" not in s and s[-1] == "EIND"
        fout += not goed; print(("goed " if goed else "FOUT ") + "laden: %d woorden, controlegetal" % n)
        for (tok, hoog, alles), b in zip(proeven, blok[1:] + [[0]] * 9):
            u = trit1768.uitslag(b[1:]); m = b[0] >> 16 & 0x1FF; goed = m == hoog == len(u)
            if goed:
                erin = (tok + [x[0] for x in u[len(tok) - 1:]])[:hoog]; wv = [int(alles or i >= len(tok) - 1) for i in range(hoog)]
                wil = trit1768.verwacht(doe(*pak, "uit", ctx, ",".join(map(str, erin)), ",".join(map(str, wv))))
                goed = len(wil) == hoog and all(y is None or (x[0], x[3]) == y for x, y in zip(u, wil)) and not any(x[2] for x in u) and all(x[1] > 100 for x in u)
            fout += not goed; print(("goed " if goed else "FOUT ") + "%d tokens erin, tot plaats %d%s" % (len(tok), hoog, ", met alle uitkomsten" if alles else ""))
    print("%d fout" % fout); return bool(fout)


if __name__ == "__main__": sys.exit(main())
