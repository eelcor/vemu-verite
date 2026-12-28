#!/usr/bin/env python3
"""Toetst het tussengeheugen voor het DDR4 (fpga1768/ddr4_mem.sv) met willekeurige aanvragen tegen een eenvoudig geheugen, met een DDR4-regelaar die
wisselend lang doet over een antwoord. Een proef zet daarna in elk DDR4-woord een bit om: dan moet de foutteller oplopen."""
import os, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
F = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "fpga1768")


def proef(sim, soort, zaad, *extra):
    u = subprocess.run(["vvp", "-N", sim, "+zaad=%d" % zaad, "+soort=%d" % soort, "+n=5000", *extra], capture_output=True, text=True, timeout=300).stdout
    m = re.search(r"klaar: (\d+) gelezen, 0 open, (\d+) fout, (\d+) pariteitsfouten, (\d+) missers", u)
    if not m: return False, "ddr4, soort %d: %s" % (soort, u[-400:])
    gelezen, fout, par, missers = map(int, m.groups())
    goed = gelezen > 2000 and missers > 100 and ((fout > 0 and par > 0) if extra else (fout == 0 and par == 0))
    return goed, "ddr4, soort %d, zaad %d%s: %d gelezen, %d fout, %d pariteitsfouten, %d missers" % (soort, zaad, " met omgezette bits" if extra else "", *map(int, m.groups()))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as d:
        for logr in (9, 7):                                   # kanaal 1 en het kleinere tussengeheugen van kanaal 2
            subprocess.run(["iverilog", "-g2012", "-s", "tb_ddr4", "-Ptb_ddr4.LOGR=%d" % logr, "-o", os.path.join(d, str(logr))] +
                           [os.path.join(F, f) for f in ("tb_ddr4.sv", "ddr4_mem.sv", "emif_model.sv", "jtag_brug.sv")], check=True)
        with ThreadPoolExecutor(4) as e: u = list(e.map(lambda p: proef(os.path.join(d, str(p[0])), *p[1:]), ((9, 0, 1), (9, 1, 2), (9, 2, 3), (9, 0, 4), (9, 1, 5, "+kapot"), (7, 0, 6), (7, 1, 7), (7, 2, 8))))
    for g, t in u: print("OK   " if g else "FOUT ", t)
    sys.exit(not all(g for g, _ in u))
