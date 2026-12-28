#!/usr/bin/env python3
"""Laat vQuake 1.06 (met -nodma) de FIFO van de Vérité via het geheugen vullen in plaats van via een I/O-poort. Gebruik: vquake_snel.py bestand

Ook vervangt het de routine die ruimte in de opdrachtbuffer reserveert door een kortere (pc/vquake_ruimte.asm).

Het bestand is een eigen kopie van VQUAKE.EXE, of een schijf (.img) waar het op staat: er verandert geen byte van plaats. De nieuwe routine is
pc/vquake_fifo.asm (yasm nodig); die zoekt het geheugenvenster van de kaart zelf op.
Het programma is van derden: alleen de lokale kopie aanpassen, niet meeleveren."""
import hashlib, os, subprocess, sys, tempfile
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
# de hele oude routine op 65B1E als (lengte, SHA-256): zo staat er geen code van derden in dit bestand; en de melding op 6599B waar de nieuwe komt (202 bytes, met de nul)
ROUTINE = 49, "1f40f5045360a0eb6f097ebdd50d3594b523f6295ba7beaba5c5adc0794a03d1"
MELDING, LENGTE = b"DMA has been disabled by the\nSpeedy3D_DMA", 202
VAN, NAAR = 0x65B1E, 0x6599C


# het begin van de reserveerroutine op 6A800, en de melding op 65919 (130 bytes, met de nul) waar de korte komt
RESERVEER = 95, "b2232dbfd4cec549388d37df6ef04e2cd58dccafeccc26cd52a31047895cc641"
GEHEUGEN, G_LENGTE = b"DMA has been disabled due to low\nmemory.", 130
VAN2, NAAR2 = 0x6A800, 0x6591A


def _vertaal(bron, kop, lengte):
    with tempfile.TemporaryDirectory() as t:
        u = os.path.join(t, "u"); subprocess.run(["yasm", "-f", "bin", "-o", u, os.path.join(R, "pc", bron)], check=True); c = open(u, "rb").read()[kop:]
    if len(c) != lengte: raise SystemExit("de nieuwe routine is %d bytes, geen %d" % (len(c), lengte))
    return c


def nieuw(): return _vertaal("vquake_fifo.asm", 3, LENGTE)
def nieuw2(): return _vertaal("vquake_ruimte.asm", 1, G_LENGTE)


def _vervang(exe, code, routine, melding, lengte, van, naar):
    d = bytearray(exe); n = 0; m = d.find(melding)
    while m >= 0:                                            # vanaf de melding ligt de routine altijd op dezelfde afstand
        p = m + van - naar + 1
        if d[m + lengte - 1:m + lengte] == b"\0" and hashlib.sha256(d[p:p + routine[0]]).hexdigest() == routine[1]:
            d[m:m + lengte] = code; d[p:p + 5] = b"\xe9" + (naar - van - 5).to_bytes(4, "little", signed=True); n += 1
        m = d.find(melding, m + 1)
    return bytes(d), n


def pas_aan(exe, code):
    """Geeft (bestand, aantal aangepaste programma's) terug. De twee plekken horen bij elkaar: ze liggen altijd even ver uiteen."""
    return _vervang(exe, code, ROUTINE, MELDING, LENGTE, VAN, NAAR)


def pas_ruimte_aan(exe, code): return _vervang(exe, code, RESERVEER, GEHEUGEN, G_LENGTE, VAN2, NAAR2)


if __name__ == "__main__":
    if len(sys.argv) < 2: raise SystemExit(__doc__)
    d, n = pas_aan(open(sys.argv[1], "rb").read(), nieuw())
    d, k = pas_ruimte_aan(d, nieuw2())
    if n or k: open(sys.argv[1], "wb").write(d)
    print("FIFO-routine in %d en reserveerroutine in %d programma('s) aangepast in %s" % (n, k, sys.argv[1])); sys.exit(not (n or k))
