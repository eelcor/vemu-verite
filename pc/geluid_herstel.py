#!/usr/bin/env python3
"""Zet de geluidsbron van z86_pc klaar zonder hem te wijzigen of mee te leveren: geluid_herstel.py <map z86_pc> <uitvoermap> [quartus]

De OPL3 rekent op 24,576 MHz; wij geven hem 25 MHz (een kwart van de klok van de kaart). Met 503 in plaats van 494 klokken per monster
wordt dat 49701,8 Hz, 0,03% onder de echte; ook zijn twee tijdtellers kloppen dan. sound.v krijgt drie uitgangen erbij: de monsters van de
DSP in de klok van de pc, en het seintje dat er een nieuw monster van de OPL3 is. Met `quartus` ook de aanwijzingen voor geheugen vertaald.
"""
import glob, os, re, sys
SOUND = (("	output     [15:0] sample_opl_r,\n", "	output     [15:0] sample_opl_r,\n	output            opl_v,\n	output     [15:0] dsp_l,\n	output     [15:0] dsp_r,\n"),
         ("	.sample_valid(),\n", "	.sample_valid(opl_v),\n"),
         ("cdc_vector_handshake_continuous #(\n", "assign dsp_l = dsp_value_l;\nassign dsp_r = dsp_value_r;\n\ncdc_vector_handshake_continuous #(\n"))
def pas_aan(naam, t, quartus=False):
    if os.path.basename(naam) == "opl3_pkg.sv":
        for oud, nieuw in (("CLK_FREQ = 24.576e6;", "CLK_FREQ = 25.0e6;"), ("CLK_DIV_COUNT = 494;", "CLK_DIV_COUNT = 503;")):
            if t.count(oud) != 1: raise SystemExit("geluid_herstel: opl3_pkg.sv ziet er anders uit dan verwacht")
            t = t.replace(oud, nieuw)
    if os.path.basename(naam) == "sound.v":
        for oud, nieuw in SOUND:
            if t.count(oud) != 1: raise SystemExit("geluid_herstel: sound.v ziet er anders uit dan verwacht")
            t = t.replace(oud, nieuw)
    if os.path.basename(naam) == "host_if.sv":               # het antwoord hoorde bij het adres van een klok eerder: de eerste lezing van 388 na een schrijf naar 389 gaf FF
        if t.count("dout = address_p1 == 0 ?") != 1: raise SystemExit("geluid_herstel: host_if.sv ziet er anders uit dan verwacht")
        t = t.replace("dout = address_p1 == 0 ?", "dout = address == 0 ?")
    if quartus: t = t.replace('ram_style = "block"', 'ramstyle = "M20K"')
    return t
def bronnen(bron, uit, quartus=False):
    """Schrijft de aangepaste bestanden en geeft hun namen terug, met het pakket voorop."""
    p = os.path.join(bron, "rtl", "pc"); os.makedirs(uit, exist_ok=True); namen = []
    opl = sorted(glob.glob(p + "/soc/sound/opl3/*.sv") + glob.glob(p + "/soc/sound/opl3/*.v"), key=lambda n: (not n.endswith("_pkg.sv"), n))
    if not opl: raise SystemExit("geluid_herstel: geen sound/opl3 in " + p)
    for f in opl + [p + "/soc/sound/sound_dsp.v", p + "/soc/sound/sound.v", p + "/soc/dma.v", p + "/common/synchronizer.sv", p + "/common/cdc_vector_handshake_continuous.sv"]:
        n = "gel_" + re.sub(r"\.v$", ".sv", os.path.basename(f)); open(os.path.join(uit, n), "w").write(pas_aan(f, open(f).read(), quartus)); namen.append(n)
    return namen
if __name__ == "__main__": print("\n".join(bronnen(*sys.argv[1:3], "quartus" in sys.argv[3:])))
