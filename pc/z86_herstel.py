#!/usr/bin/env python3
"""Herstelt een fout in de z86 zonder de bron van z86 te wijzigen of mee te leveren.

Gebruik: python3 pc/z86_herstel.py <map z86> <uitvoermap>   schrijft <uitvoermap>/ieu.sv en l1_dcache.sv (de herstelde versies)
quartus.py, bouw.sh en bouw_dos.sh doen dit zelf.

De fout: een deling (fdiv, fsqrt, div) die op een verkeerd voorspelde weg is gestart, rekent na het annuleren door en
meldt haar uitslag tot zo'n 70 klokken later alsnog. Het reservation station vergelijkt bij NR=16 maar 5 bits van het
volgnummer en gaat ervan uit dat nummers minder dan 32 uit elkaar liggen. Bij precies 32 (of 64) nummers verschil neemt een
wachtende opdracht de dode uitslag over als haar eigen invoer. In vQuake kreeg `flds (%edi)` zo adres 0 in plaats van 305DE0.
Het herstel: op rat_clear is het hele instructievenster leeg, dus maak dan (een klok later, om de timing te sparen)
ook de delers en de vermenigvuldiger leeg. Een nieuwe opdracht kan daar op zijn vroegst twee klokken later aankomen.

In l1_dcache.sv zit geen fout, maar wel het traagste pad van de hele pc: de teller van de vuile regels telt per weg drie bits
na elkaar op, bij vier wegen dus twaalf keer. Hier worden eerst de bits geteld en is er nog een optelling over; de uitkomst
is elke klok dezelfde (zie de toets in tests/dos_test.py).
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
CACHE = "memory/l1_dcache.sv"
TELLER = [
    ("                logic [9:0] dirty_next;\n                dirty_next = dirty_line_count_q;\n",
     "                logic [WAYS-1:0] erbij, eraf, weg;                 // herstel: eerst de bits tellen, dan een keer optellen\n                logic [3:0] verschil;                              // -8 tot en met 4\n"),
    ("                    dirty_next = dirty_next + 10'(new_v && new_d) - 10'(old_d);\n                    if (invalidate_valid",
     "                    erbij[w] = new_v && new_d; eraf[w] = old_d;\n                    weg[w] = (invalidate_valid"),
    ("                        valid[inv_set][w] && dirty_inv_rd[w])\n                        dirty_next = dirty_next - 10'd1;\n",
     "                        valid[inv_set][w] && dirty_inv_rd[w]);\n"),
    ("                dirty_line_count_q <= dirty_next;\n",
     "                verschil = 4'(aantal_bits(4'(erbij))) - 4'(aantal_bits(4'(eraf))) - 4'(aantal_bits(4'(weg)));\n"
     "                dirty_line_count_q <= dirty_line_count_q + {{6{verschil[3]}}, verschil};\n"),
    ("    logic [9:0]      dirty_line_count_q;\n",
     "    logic [9:0]      dirty_line_count_q;\n    function automatic logic [2:0] aantal_bits(input logic [3:0] b);\n        case (b)\n"
     "            4'd0: return 3'd0; 4'd1, 4'd2, 4'd4, 4'd8: return 3'd1; 4'd7, 4'd11, 4'd13, 4'd14: return 3'd3; 4'd15: return 3'd4;\n"
     "            default: return 3'd2;\n        endcase\n    endfunction\n"),
]
PER = {NAAM: PAREN, CACHE: TELLER}
def herstel(naam, tekst):
    """Geeft de tekst van een z86-bestand terug, aangepast als het ieu.sv of l1_dcache.sv is."""
    naam = next((n for n in PER if naam.replace(os.sep, "/").endswith(n)), None)
    if not naam: return tekst
    for oud, nieuw in PER[naam]:
        if tekst.count(oud) != 1: raise SystemExit("z86_herstel: %s ziet er anders uit dan verwacht; kijk of dit daar al hersteld is" % naam)
        tekst = tekst.replace(oud, nieuw)
    return tekst
if __name__ == "__main__":
    z, uit = sys.argv[1:3]; os.makedirs(uit, exist_ok=True)
    for n in PER:
        with open(f"{z}/rtl/{n}") as f: t = herstel(n, f.read())
        with open(f"{uit}/{os.path.basename(n)}", "w") as f: f.write(t)
