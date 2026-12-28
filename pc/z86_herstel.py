#!/usr/bin/env python3
"""Herstelt een fout in de z86 zonder de bron van z86 te wijzigen of mee te leveren.

Gebruik: python3 pc/z86_herstel.py <map z86> <uitvoermap>   schrijft <uitvoermap>/ieu.sv (de herstelde versie)
quartus.py, bouw.sh en bouw_dos.sh doen dit zelf.

De fout: een deling (fdiv, fsqrt, div) die op een verkeerd voorspelde weg is gestart, rekent na het annuleren door en
meldt haar uitslag tot zo'n 70 klokken later alsnog. Het reservation station vergelijkt bij NR=16 maar 5 bits van het
volgnummer en gaat ervan uit dat nummers minder dan 32 uit elkaar liggen. Bij precies 32 (of 64) nummers verschil neemt een
wachtende opdracht de dode uitslag over als haar eigen invoer. In vQuake kreeg `flds (%edi)` zo adres 0 in plaats van 305DE0.
Het herstel: op rat_clear is het hele instructievenster leeg, dus maak dan (een klok later, om de timing te sparen)
ook de delers en de vermenigvuldiger leeg. Een nieuwe opdracht kan daar op zijn vroegst twee klokken later aankomen.
"""
import os, sys
NAAM = "execution/ieu.sv"
PAREN = [
    ("    logic md_lane0_ready;\n",
     "    logic md_lane0_ready;\n    logic dood_q;                                  // herstel: het venster is net geleegd\n"
     "    always_ff @(posedge clk) dood_q <= rat_clear && reset_n;\n"),
    ("    execute_muldiv muldiv_unit (\n        .clk,\n        .reset_n,\n",
     "    execute_muldiv muldiv_unit (\n        .clk,\n        .reset_n          (reset_n && !dood_q),\n"),
    ("        .clear              (init_valid),\n        .execute_valid      (p0_wake_live && !rat_clear),\n",
     "        .clear              (init_valid || dood_q),\n        .execute_valid      (p0_wake_live && !rat_clear),\n"),
]
def herstel(naam, tekst):
    """Geeft de tekst van een z86-bestand terug, hersteld als het ieu.sv is."""
    if not naam.replace(os.sep, "/").endswith(NAAM): return tekst
    for oud, nieuw in PAREN:
        if tekst.count(oud) != 1: raise SystemExit("z86_herstel: %s ziet er anders uit dan verwacht; kijk of de fout daar al hersteld is" % NAAM)
        tekst = tekst.replace(oud, nieuw)
    return tekst
if __name__ == "__main__":
    z, uit = sys.argv[1:3]; os.makedirs(uit, exist_ok=True)
    with open(f"{z}/rtl/{NAAM}") as f: t = herstel(NAAM, f.read())
    with open(f"{uit}/ieu.sv", "w") as f: f.write(t)
