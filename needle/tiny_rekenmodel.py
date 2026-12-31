#!/usr/bin/env python3
"""Rekenmodel: hoe lang doet tiny-decision-1.1b over een beslissing op de Arria 10 van de 1768?   tiny_rekenmodel.py [woorddelen]
De maten komen uit config.json en de kop van model.safetensors. De snelheid is een schatting [A]; alleen de bandbreedte van het DDR4 is gemeten [M]."""
import sys
D, FFN, LIN, VOL, VOCAB = 2048, 6144, 12, 5, 65536
ALM, DSP, M20K, DDR, MHZ = 427200, 1518, 2713, 32.7e9, 200e6            # DDR4: gemeten op de kaart, twee kanalen
ffn = 3 * D * FFN; lin = D * (6144 + 2048 + 2048 + 32); vol = D * (4096 + 512 + 512 + 2048)
stap = (LIN + VOL) * ffn + LIN * lin + VOL * vol; tabel = VOCAB * D


def som(): return stap + tabel + LIN * (6144 * 4 + 32 + 128) + VOL * 512 + 17 * 2 * D + D


def snelheid(bits, deel_alm=.45, deel_dsp=.9):
    """Vermenigvuldigingen per klokslag: een blok van 18 x 19 doet een keer 8 x 8, of twee keer 4 x 8 met dezelfde invoer. In logica kost 8 x 8 met optellen ongeveer 60 ALM's, 4 x 8 ongeveer 28, 2 x 8 ongeveer 12."""
    per = {8: (2, 60), 4: (4, 28), 2: (4, 12)}[bits]
    return DSP * deel_dsp * per[0] + ALM * deel_alm / per[1]


def tijd(n, bits, nut=.6):
    reken = n * stap / (snelheid(bits) * MHZ * nut); lees = stap * bits / 8 / DDR      # laag voor laag: de gewichten gaan een keer per beslissing langs, voor alle woorddelen samen
    staat = LIN * n * (2 * 16 * 128 * 128 / 4096 + 60) / MHZ                           # het geheugen van de lineaire aandacht: per woorddeel lezen en bijwerken, na elkaar
    return max(reken, lees) + staat, reken, lees, staat


if __name__ == "__main__":
    assert som() == 1102162304, som()                                  # klopt met het bestand
    print(f"per woorddeel {stap / 1e6:.0f} miljoen gewichten (brede lagen {17 * ffn / stap:.0%}), tabel {tabel / 1e6:.0f} miljoen")
    for n in [int(x) for x in sys.argv[1:]] or [100, 200, 500, 1000]:
        for b in (8, 4, 2):
            t, r, l, s = tijd(n, b)
            print(f"{n:5} woorddelen, {b} bits: {1e3 * t:5.0f} ms  (rekenen {1e3 * r:.0f}, gewichten lezen {1e3 * l:.0f}, staat {1e3 * s:.0f}; {snelheid(b):.0f} per klokslag; tussenstand {n * D * 2 * 8 / 20480:.0f} van {M20K} M20K)")
        print(f"      per woorddeel telkens alles lezen zou in 4 bits minstens {1e3 * n * stap / 2 / DDR:.0f} ms kosten")
