#!/usr/bin/env python3
"""De RISC-V op de 1768 (ontwerp met de macro RISCV, pc/pc_rv.sv): zet programma en bestanden in het DDR4, zet hem aan en toont beeld en geluid in de browser.
Laadt zelf nooit een ontwerp op de kaart.

  rv1768.py start --vrtjtag fpga1768/host/linux/op_afstand.sh [--opdracht "-width 640 +map e1m1"]     GLQuake, met toetsen en geluid op http://localhost:8769
  rv1768.py toets --vrtjtag ..                                  draait riscv/proef_1768.c; vereist geen bestanden van derden
  rv1768.py toets2 --vrtjtag ..                                 draait riscv/proef_v2.c: Voodoo 2 en Vérité samen; vereist een ontwerp met voodoo2=
  rv1768.py meet  --vrtjtag .. [--opdracht ..]                  timedemo demo1, en laat het logboek zien
Met --voodoo tekent bij start en meet de Voodoo 2 (riscv/bouw.py bord v2; geen V2000GL.UC nodig); zet "-verite" in de opdracht om de Vérité de muren te laten omrekenen.
Voor start en meet: riscv/bouw.py bord, pak0.pak (--pak) en V2000GL.UC (--uc), beide van uzelf en niet meegeleverd.
Met --netwerk CODE is de pagina ook op andere apparaten op het eigen netwerk te openen, zoals bij dos1768.py.
"""
import argparse, os, queue, signal, struct, subprocess, sys, tempfile, threading, time
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path[:0] = [os.path.join(R, "tools"), os.path.join(R, "riscv")]
import dos1768 as D, mjpeg
RAM, REGEL, PAK, TABEL, LOG, LOGMAAT = 0x80000000, 0x85FFFE00, 0x86000000, 0x8E000000, 0x8F200000, 65536


def elf(b):
    """[(adres, bytes)] van een programma, met op 80000000 de sprong naar het begin."""
    start, ph = struct.unpack_from("<2I", b, 24); n = struct.unpack_from("<H", b, 44)[0]; uit = bytearray(); begin = start & ~0xFFFFF
    for i in range(n):
        soort, off, a, _, fs, _ = struct.unpack_from("<6I", b, ph + 32 * i)
        if soort == 1 and fs: k = a - begin; uit += bytes(max(0, k + fs - len(uit))); uit[k:k + fs] = b[off:off + fs]
    assert start & 0xFFF == 0; return [(RAM, struct.pack("<II", start | 0x2B7, 0x00028067)), (begin, bytes(uit))]     # lui t0, start; jr t0


def tel_uc():
    """riscv/tel.s als microcodebestand (ELF, big-endian)."""
    with tempfile.TemporaryDirectory() as t:
        subprocess.run([sys.executable, os.path.join(R, "tools", "vasm.py"), os.path.join(R, "riscv", "tel.s"), os.path.join(t, "t")], check=True, stderr=subprocess.DEVNULL)
        f = next(os.path.join(t, x) for x in os.listdir(t) if x.endswith(".ram.bin")); c = open(f, "rb").read()[0x100:]
    return b"\x7fELF\1\2\1".ljust(16, b"\0") + struct.pack(">HHIIIIIHHHHHH", 2, 0, 1, 0x100, 52, 0, 0, 52, 32, 1, 0, 0, 0) + struct.pack(">8I", 1, 84, 0x100, 0x100, len(c), len(c), 7, 4) + c


def blokken(programma, bestanden, regel, staart=b""):
    """[(adres, bytes)] voor de host of de testbank: programma, bestanden met hun tabel, opdrachtregel."""
    t, a, uit = struct.pack("<II", 0x54564552, len(bestanden)), PAK, []
    for n, d in bestanden: t += struct.pack("<II56s", a, len(d), n.encode()); uit.append((a, d)); a += len(d) + 127 & ~63
    if a > TABEL: raise SystemExit("de bestanden zijn samen te groot (128 MB)")
    if len(regel) > 500: raise SystemExit("de opdrachtregel is te lang")
    return [*elf(programma), (REGEL, regel.encode().ljust(512 - len(staart), b"\0") + staart), *uit, (TABEL, t), (LOG, bytes(64)), (RAM + 0xB8000, b" \x07" * 2000)]


def proef(map_=None):
    """Wat er voor de proef in het geheugen moet."""
    import bouw
    with tempfile.TemporaryDirectory() as t: p = open(bouw.bouw_proef_1768(map_ or t), "rb").read()
    d = bytes((i * i >> 3 ^ i) & 255 for i in range(5000)); s = 0
    for x in d: s = (s * 31 + x) & 0xFFFFFFFF
    return blokken(p, [("proef.bin", d), ("V2000GL.UC", tel_uc())], "proef", struct.pack("<I", s))


class Rv(D.Pc1768):
    def zoek(self):
        v = self.k.st(10); self.versie, self.geluid = v & 0xFF, bool(v >> 8 & 1)
        if v >> 16 != 0x524953435600: raise SystemExit("dit ontwerp heeft geen RISC-V (macro RISCV)")
        if self.k.ddr(2) is None: raise SystemExit("kanaal 2 van het DDR4 antwoordt niet")

    def aan(self): self.k.op(13, 1 + 2 * self.stand)

    def zet(self, bl, stop=None):
        """Alles klaarzetten. Het hele werkgeheugen eerst op nul: onbeschreven DDR4 heeft willekeurige pariteit."""
        for a in range(0, 0x05000000, D.STUK): self.k.schrijf(RAM + a, bytes(D.STUK))
        self.k.schrijf(LOG, bytes(LOGMAAT + 0x11000)); self.k.schrijf(D.RING, bytes(0x40000 + 4096)); self.begin(bl)
        for a, d in bl:
            for i in range(0, len(d), D.STUK):
                if stop and stop.is_set(): raise SystemExit("gestopt tijdens het laden")
                s = d[i:i + D.STUK]; self.k.schrijf(a + i, s + bytes(-len(s) % 64))
        self.k.schrijf(max(a + len(d) for a, d in bl if a < TABEL) + 63 & ~63, bytes(4096)); self.k.st(9); self.k.op(11)

    def begin(self, bl):
        """Wat er bij elke start opnieuw moet: het programma zelf en het scherm."""
        for a, d in bl[:2] + [x for x in bl if x[0] in (LOG, RAM + 0xB8000)]: self.k.schrijf(a, d + bytes(-len(d) % 64))
        self.gelezen = 0; self.k.st(9)

    def log(self):
        """Nieuwe letters uit het logboek."""
        n = int.from_bytes(self.k.lees(LOG, 8)[:4], "little"); m = min(n - self.gelezen, LOGMAAT)
        if m <= 0: return ""
        d = self.k.lees(LOG, LOGMAAT + 8)[4:]; b = bytes(d[i % LOGMAAT] for i in range(n - m, n)); self.gelezen = n; return b.decode("latin-1")


def spel(a, regel):
    """Wat er voor GLQuake in het geheugen moet."""
    prog = a.elf or R + "/riscv/uit/%s/glquake.elf" % ("v2" if a.voodoo else "bord")
    if not os.path.exists(prog): raise SystemExit("eerst python3 riscv/bouw.py bord" + " v2" * a.voodoo)
    uc = a.uc or next((p for p in (R + "/drv/V2000GL_snel.UC", R + "/drv/V2000GL.UC") if os.path.exists(p)), None)
    if a.voodoo: uc = None
    if not (uc or a.voodoo) or not os.path.exists(a.pak): raise SystemExit("er is een pak0.pak en een V2000GL.UC nodig, zie --pak en --uc")
    pak = [("id1/pak0.pak", open(a.pak, "rb").read())]; p1 = os.path.join(os.path.dirname(a.pak), "pak1.pak")
    if os.path.exists(p1): pak.append(("id1/pak1.pak", open(p1, "rb").read()))
    return blokken(open(prog, "rb").read(), pak + ([("V2000GL.UC", open(uc, "rb").read())] if uc else []), "glquake " + regel)


def start(kaart, a, stop):
    """Beeld en geluid naar de browser, letters van het programma naar dit scherm. Uit en aan begint opnieuw met hetzelfde programma."""
    bl = spel(a, a.opdracht); pc = Rv(kaart, a.stand); opdracht = queue.Queue(); pc.zoek(); pc.uit(); time.sleep(.01); print("%d MB klaarzetten" % (sum(len(d) for _, d in bl) >> 20), flush=True); pc.zet(bl, stop)
    klanken = D.Klanken(); pc.klank = klanken.erbij; zet = D.serveer(a.poort, kaart.toets, lambda: opdracht.put("uit"), a.netwerk, klanken); q = mjpeg.kwant(a.kwaliteit); kaart.kwant(q); pc.aan()
    open_, vers, telt, sinds, t, bps = 0, True, 0, time.time(), time.time(), 0
    while not stop.is_set():
        while open_ < 2: pc.vraag(vers); vers = False; open_ += 1
        d = pc.antwoord()[1]; open_ -= 1; weg = not opdracht.empty()
        if weg or time.time() - t > 1:                       # het logboek lezen kan pas als er niets meer onderweg is
            while open_: d = pc.antwoord()[1] or d; open_ -= 1
            print(pc.log(), end="", flush=True); t = time.time()
        if weg: opdracht.get(); pc.uit(); time.sleep(.01); pc.begin(bl); pc.aan(); vers = True
        if time.time() - sinds >= 2: bps, telt, sinds = telt / (time.time() - sinds), 0, time.time()
        if d and len(d) == 3: telt += 1; zet(mjpeg.jpeg(*d, q), 0, "RISC-V en %s - %dx%d, %.0f beelden per seconde" % ("Verite" if not a.voodoo else "Voodoo 2, Verite rekent mee" if "-verite" in a.opdracht else "Voodoo 2", d[1], d[2], bps), "j")
        elif d: zet(*d, "RISC-V")
    while open_: pc.antwoord(); open_ -= 1
    print("\nDDR4: %s" % [kaart.ddr(i) for i in (1, 2)], flush=True)


def loop(kaart, stand, bl, tijd, toets=False):
    """Zet bl neer, draait het en geeft (klaar, uitgangscode, letters)."""
    pc = Rv(kaart, stand); pc.zoek(); pc.uit(); time.sleep(.01); pc.zet(bl); pc.aan(); t, u, v = time.time(), "", 0
    while not v >> 1 & 1 and time.time() - t < tijd:
        time.sleep(.05); n = pc.log(); u += n; print(n, end="", flush=True); v = kaart.st(9)
        if toets and "wacht op een toets" in u: kaart.toets(0x1E, 0x9E); toets = False
    n = pc.log(); print(n, end="", flush=True); return pc, v >> 1 & 1, v >> 8 & 255, u + n


def toets(kaart, a):
    pc, klaar, code, u = loop(kaart, a.stand, proef(), 20, True); goed = klaar and code == 0 and "KLAAR" in u and u.count("OK    ") == 10
    if not klaar: print("stand %016x %016x" % (kaart.st(8), kaart.st(9)))
    v = kaart.st(15); ok = v == 100 << 32 | 100; goed &= ok; w = kaart.lees(D.RING, 6400); ok2 = all(int.from_bytes(w[4 * i:4 * i + 4], "little") == i * 0x10001 for i in range(1600)); goed &= ok2
    print(("OK    " if ok and ok2 else "FOUT  ") + "de host leest 100 regels geluid"); goed &= D.beeldtoets(kaart); pc.uit(); d = [kaart.ddr(i) for i in (1, 2)]; print("DDR4:", d); return bool(goed) and not d[1]["pariteitsfouten"]


def proef2():
    import bouw
    with tempfile.TemporaryDirectory() as t: return blokken(open(bouw.bouw_proef_v2(t), "rb").read(), [], "proef")


def toets2(kaart, a):
    pc, klaar, code, u = loop(kaart, a.stand, proef2(), 20); goed = klaar and code == 0 and "KLAAR" in u and u.count("OK    ") == 4
    if not klaar: print("stand %016x %016x" % (kaart.st(8), kaart.st(9)))
    q = mjpeg.kwant(80); kaart.kwant(q); pc.vraag(True); d = pc.antwoord()[1]; ok = bool(d) and len(d) == 3 and d[1:] == (512, 384); print(("OK    " if ok else "FOUT  ") + "beeld van 512x384 via de encoder")
    if ok and a.foto: open(a.foto, "wb").write(mjpeg.jpeg(*d, q))
    pc.uit(); d = [kaart.ddr(i) for i in (1, 2)]; print("DDR4:", d); return bool(goed and ok) and not d[1]["pariteitsfouten"]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter); ap.add_argument("wat", choices=("start", "toets", "toets2", "meet")); ap.add_argument("--voodoo", action="store_true", help="GLQuake op de Voodoo 2"); ap.add_argument("--vrtjtag", required=True)
    ap.add_argument("--opdracht", default="-width 640", help="opdrachtregel van GLQuake"); ap.add_argument("--elf", help="ander programma"); ap.add_argument("--pak", default=R + "/riscv/uit/pak0.pak"); ap.add_argument("--uc")
    ap.add_argument("--stand", type=int, choices=range(4), default=0, help="klok: 0 = getoetst door Quartus, 1 tot 3 = 10/9, 10/8 en 10/7 keer zo snel, op eigen risico")
    ap.add_argument("--poort", type=int, default=8769); ap.add_argument("--mhz", type=float, default=10); ap.add_argument("--netwerk", metavar="CODE"); ap.add_argument("--kwaliteit", type=int, default=80); ap.add_argument("--foto", help="toets2: het beeld als JPEG bewaren"); a = ap.parse_args(); stop = threading.Event()
    if a.wat == "start":
        for s in (signal.SIGTERM, signal.SIGINT): signal.signal(s, lambda *_: stop.set())
    from kaart1768 import Kaart
    kaart = Kaart(a.vrtjtag, a.mhz)
    try:
        if a.wat == "toets": sys.exit(not toets(kaart, a))
        if a.wat == "toets2": sys.exit(not toets2(kaart, a))
        if a.wat == "meet": sys.exit(not loop(kaart, a.stand, spel(a, a.opdracht + " -stop +timedemo demo1"), 300)[1])
        start(kaart, a, stop)
    finally: kaart.dicht()


if __name__ == "__main__": main()
