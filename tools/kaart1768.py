#!/usr/bin/env python3
"""Praat met het ontwerp verite_1768 op de Catapult 1768, via vrtjtag (fpga1768/host/bouw.sh). Laadt zelf nooit een ontwerp op de kaart.

  kaart1768.py stand                      naam, tellers en stand van de chip
  kaart1768.py geheugen                   alleen met DDR4: schrijft en leest per kanaal 1 MB in blokjes, verspreid over de hele 2 GB
  kaart1768.py toets [--demo landschap|water|tnl|pc]   tekent één beeld op de kaart, leest het ruw terug en vergelijkt het byte voor byte met vemu
  kaart1768.py live [--demo ..] [--poort 8768] [--kwaliteit 75]   tekent door en toont de MJPEG-stroom op http://localhost:8768
De demo pc hoort bij het ontwerp met de macro PC: daar stuurt een z86 op de kaart de Vérité aan (pc/demo.asm); de andere drie niet.
"""
import argparse, http.server, os, signal, struct, subprocess, sys, threading, time
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
import mjpeg

B, H, KADERS, KADER, STROOM = 320, 240, 0x100000, 0x40000, 0x300000     # vier kaders, en twee stukken van 256 KB voor de stroom


class Kaart:
    def __init__(self, prog=None, mhz=10):
        self.slot, self.stroomt = threading.Lock(), "linux" in (prog or "")     # de Linux-versie van vrtjtag kan zelf beelden achter elkaar sturen
        self.p = subprocess.Popen([prog or os.path.join(R, "fpga1768", "host", "vrtjtag"), str(mhz)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, start_new_session=True)     # Ctrl-C is voor ons, niet voor de kabel

    def dicht(self):
        """Eerst laten afmaken wat onderweg is; midden in een overdracht stoppen brengt de USB-chip in de war."""
        try: self.p.stdin.close(); threading.Thread(target=self.p.stdout.read, daemon=True).start(); self.p.wait(5)
        except (OSError, subprocess.TimeoutExpired): self.p.terminate()

    def zend(self, *b):
        with self.slot: self.p.stdin.write(b"".join(x if isinstance(x, bytes) else (x + "\n").encode() for x in b))

    def haal(self, n):
        self.p.stdin.flush(); d = self.p.stdout.read(n)
        if len(d) != n: raise SystemExit("vrtjtag is gestopt (zie de melding hierboven)")
        return d

    def op(self, n, arg=0): self.zend("op %d %x" % (n, arg & 0xFFFFFFFF))
    def st(self, n): self.zend("st %d" % n); return int.from_bytes(self.haal(8), "big")
    def schrijf(self, a, d): d += bytes(-len(d) % 8); self.zend("w %x %d" % (a, len(d)), d)
    def lees(self, a, n): m = (n + 7) & ~7; self.zend("r %x %d" % (a, m)); return self.haal(m)[:n]

    def toets(self, *codes):
        for c in codes: self.op(12, c)                        # toetsenbord van de pc, codes van set 1
        with self.slot: self.p.stdin.flush()

    def rij(self, woorden):
        even = len(woorden) & ~1
        if even: self.zend("f %d" % (4 * even), struct.pack(">%dI" % even, *woorden[:even]))
        if len(woorden) % 2: self.op(5, woorden[-1])

    def stand(self): v = self.st(3); return {"rij": v >> 16 & 0x1FFF, "fifo": v >> 8 & 63, "fout": v >> 3 & 1, "stil": v >> 2 & 1, "halt": v >> 1 & 1, "loopt": v & 1}

    def wacht(self, tot=10.0):
        t = time.time()
        while True:
            s = self.stand()
            if s["fout"] or s["halt"]: raise SystemExit("de chip staat stil: %s" % s)
            if s["stil"]: return
            if time.time() - t > tot: raise SystemExit("de chip blijft bezig: %s" % s)

    def ddr(self, kanaal=1):
        """Stand van een DDR4-kanaal, of None als het ontwerp dat niet heeft. Wacht op de kalibratie: eerder schrijven gaat verloren."""
        t = time.time()
        while True:
            v = self.st(5 if kanaal == 1 else 7)
            if v and v == self.st(3): return None                   # een ouder ontwerp geeft bij een onbekend nummer de stand
            if v & 2: raise SystemExit("de kalibratie van het DDR4 is mislukt")
            if v & 1: return {"pariteitsfouten": v >> 48, "missers": v >> 32 & 0xFFFF}
            if v == 0 and time.time() - t > 3: return None
            time.sleep(0.05)

    def begin(self, ram):
        self.ddr()
        self.op(3, 0); self.op(3, 0)                          # tweemaal: in het eerste ontwerp leegt alleen stoppen in stilstand de rij
        self.schrijf(0, ram); self.op(3, 1); self.wacht()

    def kwant(self, q):
        for w in mjpeg.kwant_opdrachten(q): self.op(7, w)

    def comprimeer(self, bron, doel): self.op(8, bron); self.op(9, doel); self.op(10, 2 * B << 16 | H // 16 << 8 | B // 16)

    def stroom(self, doel):
        while True:
            v = self.st(4)
            if not v & 1: break
        if v & 2: raise SystemExit("het gecomprimeerde beeld is te groot")
        return self.lees(doel, v >> 32)


class Demo:
    """Levert het geheugen en de opdrachtwoorden per beeld; vemu tekent hetzelfde beeld als controle."""
    def __init__(self, naam):
        self.naam, self.kaders, self.kader, self.stroom, self.piloot = naam, KADERS, KADER, STROOM, None
        if naam == "pc": return                               # de pc doet alles zelf
        if naam == "water":
            import water_demo as w; self.m = w; self.ram = w.geheugen()
            assert (w.KADERS, w.KADER, w.B, w.H) == (0x40000, B * H * 2, B, H)
            self.rij = lambda k, plek: [KADERS + plek * KADER] + w.opdracht(k, 240, 0)[1:]
        elif naam == "landschap":
            import landschap_demo as l; self.m = l; self.ram = l.belicht(l.geheugen(), 0); self.stroom = l.STROOM; assert (l.KADERS, l.KADER, l.B, l.H) == (KADERS, KADER, B, H)
            self.rij = lambda k, plek: l.opdracht(l.rondvlucht(k * 11), k / 3, KADERS + plek * KADER, regel=k * l.REGELS)
        else:
            import tnl_demo as t; self.m = t; p, n, kl, tri = t.model("knoop", 1.0); self.ram = t.geheugen(p, n, kl, tri, t.achtergrond())
            self.rij = lambda k, plek: [KADERS + plek * KADER] + t.opdracht(t.stand(k, 240), len(p), len(tri))[1:]
        assert naam == "landschap" or len(self.ram) <= KADERS

    def vlieg(self):
        """Voor live: de piloot vliegt in echte tijd en luistert naar toetsen(); de andere demo's tellen gewoon beelden."""
        p, l, t = self.m.Piloot(), self.m, [time.time()]

        def rij(k, plek):
            nu = time.time(); c = p.stap(nu - t[0], self.toetsen()); t[0] = nu; return l.opdracht(c, p.tijd, KADERS + plek * KADER, regel=k * l.REGELS)
        self.rij, self.piloot = rij, p

    def vemu(self, k):
        import tnl_demo; return tnl_demo.vemu(self.ram, self.rij(k, 0), 1, ((KADERS, B * H * 2),))[0]


def geheugentoets(kaart, kanaal=1, blok=4096, totaal=1 << 20):
    """Blokjes op elke macht van twee en op willekeurige plekken; samen tweemaal het tussengeheugen, dus alles gaat echt naar het DDR4 en terug."""
    import random
    if kaart.ddr(kanaal) is None: raise SystemExit("dit ontwerp heeft geen DDR4-kanaal %d" % kanaal)
    basis = kanaal - 1 << 31; r = random.Random(1767 + kanaal); plekken = [0] + [1 << k for k in range(12, 31)]
    while len(plekken) < totaal // blok:
        a = r.randrange(1 << 31) & -blok
        if a not in plekken: plekken.append(a)
    kaart.op(3, 0); data = [r.randbytes(blok) for _ in plekken]; t = time.time()
    for a in plekken: kaart.schrijf(basis + (a + blok & 0x7FFFFFFF), bytes(256))     # de brug leest een woord vooruit: ook die regel moet beschreven zijn
    for a, d in zip(plekken, data): kaart.schrijf(basis + a, d)
    kaart.ddr(kanaal); kaart.op(11); fout = 0                       # tellers op nul: nu is alles beschreven
    for a, d in zip(plekken, data):
        x = kaart.lees(basis + a, blok)
        if x != d: fout += 1; print("anders op %08x: %d bytes" % (basis + a, sum(p != q for p, q in zip(x, d))))
    s = kaart.ddr(kanaal); print("kanaal %d: %d blokjes van %d bytes, %d fout, %s, %.1f s" % (kanaal, len(plekken), blok, fout, s, time.time() - t))
    return not fout and not s["pariteitsfouten"] and s["missers"] > 0


def toets(kaart, demo, k=9):
    ddr = kaart.ddr() is not None; goed = True
    if ddr: kaart.op(3, 0); kaart.schrijf(0, bytes((4 << 20) + 256)); kaart.ddr(); kaart.op(11)     # alles eenmaal beschreven: hierna is elke pariteitsfout echt
    kaart.begin(demo.ram)
    terug = kaart.lees(0, len(demo.ram)); print("geheugen geladen en teruggelezen: %d bytes, %s" % (len(terug), "gelijk" if terug == demo.ram else "NIET gelijk")); goed &= terug == demo.ram
    kaart.rij(demo.rij(k, 0)); kaart.wacht()
    t = time.time(); beeld = kaart.lees(KADERS, B * H * 2); t = time.time() - t; ref = demo.vemu(k); n = sum(a != b for a, b in zip(beeld, ref))
    print("beeld van %s: %s vemu (%d van %d bytes anders); uitlezen %.2f s" % (demo.naam, "GELIJK aan" if not n else "NIET gelijk aan", n, len(ref), t)); goed &= n == 0
    q = mjpeg.kwant(90); kaart.kwant(q); t = time.time(); kaart.comprimeer(KADERS, demo.stroom); s = kaart.stroom(demo.stroom); t = time.time() - t
    j = mjpeg.jpeg(s, B, H, q); print("JPEG: %d bytes in %.3f s" % (len(j), t))
    try:
        import io; from PIL import Image; import jpeg_test
    except ImportError: sys.path.insert(0, os.path.join(R, "tests")); import io; from PIL import Image; import jpeg_test
    im = Image.open(io.BytesIO(j)); im.load(); px = [[beeld[2 * (y * B + x)] << 8 | beeld[2 * (y * B + x) + 1] for x in range(B)] for y in range(H)]
    if ddr: s = kaart.ddr(); print("DDR4: %s" % s); goed &= not s["pariteitsfouten"]
    d = jpeg_test.psnr(jpeg_test.rgb(px), im); print("JPEG tegen het ruwe beeld: %.1f dB" % d); return goed and d > 25


def pc_aan(kaart):
    """Zet de z86 aan (ontwerp met de macro PC) en wacht op zijn eerste beeld. Het programma zit in de ROM; er hoeft niets geladen te worden."""
    kaart.ddr(); kaart.op(3, 0); time.sleep(.01); kaart.op(3, 1); t = time.time()
    while not kaart.st(6) >> 32:
        if time.time() - t > 5: raise SystemExit("de pc laat geen beeld zien; de processor is bij %08x" % (kaart.st(6) & 0xFFFFFFFF))
        time.sleep(.01)


def pc_toets(kaart, tijd=1.5):
    """Laat de pc even draaien, zet hem stil en zoekt zijn beelden tussen de eerste 256 van QEMU met vemu.

    Stoppen wist ook het adres van het zichtbare beeld, en tussen lezen en stoppen kan het wisselen. Daarom beide buffers: de zichtbare is altijd af
    en moet dus helemaal kloppen; in de andere kan de chip nog bezig zijn geweest."""
    import pc_demo, tnl_demo
    from concurrent.futures import ThreadPoolExecutor
    n0 = pc_demo.KADER
    pc_aan(kaart); time.sleep(tijd); v = kaart.st(6); kaart.op(3, 0); a = v >> 32
    if a not in (pc_demo.KADERS, pc_demo.KADERS + n0): print("onverwacht beeldadres %08x" % a); return False
    buffers = [kaart.lees(pc_demo.KADERS + p * n0, n0) for p in (0, 1)]; ram, f = pc_demo.qemu(256)
    def anders(k): return sum(x != y for x, y in zip(buffers[k & 1], tnl_demo.vemu(ram, f[k], 1, ((pc_demo.KADERS + (k & 1) * n0, n0),))[0])), k
    with ThreadPoolExecutor(4) as e: r = list(e.map(anders, range(256)))
    print("pc: processor bij %08x, beeldadres vlak voor het stoppen %08x" % (v & 0xFFFFFFFF, a)); beste = [min(r[p::2]) for p in (0, 1)]
    for p, (n, k) in enumerate(beste): print("  buffer %d: beeld %d, %s QEMU en vemu (%d van %d bytes anders)" % (p, k, "GELIJK aan" if not n else "niet gelijk aan", n, n0))
    return min(beste)[0] == 0


def pc_beelden(kaart, doel, q):
    pc_aan(kaart); kaart.kwant(q); k = 0
    if kaart.stroomt:                                         # het ophalen gebeurt naast de kabel; hier alleen lezen wat er komt
        kaart.zend("b ffffffff %x %x" % (doel, 2 * B << 16 | H // 16 << 8 | B // 16))
        while True:
            n = int.from_bytes(kaart.haal(4), "big"); s = kaart.haal(n); yield mjpeg.jpeg(s, B, H, q)
    kaart.comprimeer(0xFFFFFFFF, doel)      # bron alles 1: het beeld dat de pc nu laat zien
    while True:
        s = kaart.stroom(doel + (k & 1) * 0x40000); k += 1; kaart.comprimeer(0xFFFFFFFF, doel + (k & 1) * 0x40000); yield mjpeg.jpeg(s, B, H, q)


def beelden(kaart, demo, q):
    """Eindeloze reeks JPEG's. Terwijl een beeld over de kabel gaat, tekent de chip het volgende en comprimeert de encoder het vorige."""
    kaart.begin(demo.ram); kaart.kwant(q); kaart.rij(demo.rij(0, 0)); kaart.wacht(); kaart.comprimeer(KADERS, demo.stroom); k = 1
    while True:
        kaart.rij(demo.rij(k, k & 1)); s = kaart.stroom(demo.stroom + (k - 1 & 1) * 0x40000)
        kaart.wacht(); kaart.comprimeer(KADERS + (k & 1) * KADER, demo.stroom + (k & 1) * 0x40000); k += 1
        yield mjpeg.jpeg(s, B, H, q)


BESTURING = """<p id=uitleg style="position:fixed;left:0;right:0;bottom:0;margin:0;padding:.6em;text-align:center;font:15px system-ui;color:#fff;background:#0008;transition:opacity 1s">
Pijltjes: sturen, stijgen en dalen &nbsp; W / S: sneller en langzamer &nbsp; T vasthouden: de zon versnellen &nbsp; Laat los en hij vliegt na 8 seconden zelf verder</p><script>
const K={ArrowLeft:'links',ArrowRight:'rechts',ArrowUp:'op',ArrowDown:'neer',KeyA:'links',KeyD:'rechts',KeyW:'sneller',KeyS:'trager',KeyT:'tijd'},in_=new Set();
const meld=()=>fetch('/toetsen',{method:'POST',body:[...in_].join(' ')}).catch(()=>{});
addEventListener('keydown',e=>{const k=K[e.code];if(!k||e.metaKey||e.ctrlKey)return;e.preventDefault();if(!in_.has(k)){in_.add(k);meld();document.getElementById('uitleg').style.opacity=0}});
addEventListener('keyup',e=>{const k=K[e.code];if(k&&in_.delete(k))meld()});addEventListener('blur',()=>{in_.clear();meld()});setInterval(()=>in_.size&&meld(),300);
</script>"""


CODES = {"links": 0x4B, "rechts": 0x4D, "op": 0x48, "neer": 0x50, "sneller": 0x11, "trager": 0x1F}


def pc_toetsen(kaart, oud, nieuw):
    """Stuurt het verschil als codes: E0 voor een pijltje, bit 7 aan bij loslaten."""
    c = []
    for namen, los in ((oud - nieuw, 0x80), (nieuw - oud, 0)):
        for t in sorted(namen & set(CODES)): c += [0xE0] * (CODES[t] > 0x40) + [CODES[t] | los]
    if c: kaart.toets(*c)


def live(kaart, demo, poort, kwaliteit):
    slot = threading.Condition(); laatste = [None, 0]; druk = [(), 0.0]    # toetsen die nu ingedrukt zijn, en wanneer de browser dat meldde
    uitleg, neer, slot2 = BESTURING if demo.naam == "landschap" else "", set(), threading.Lock()
    if demo.naam == "pc": uitleg = BESTURING.replace(BESTURING[BESTURING.index("Pijltjes"):BESTURING.index("</p>")], "Pijltjes: de ring draaien &nbsp; S / W: verder weg en terug &nbsp; Laat los en hij draait na 8 seconden vanzelf verder")

    def naar_pc(nieuw):                                       # meteen doorsturen, niet pas bij het volgende beeld
        with slot2: pc_toetsen(kaart, neer, nieuw); neer.clear(); neer.update(nieuw)
    if demo.naam == "landschap": demo.toetsen = lambda: druk[0] if time.time() - druk[1] < 1 else (); demo.vlieg()

    class Pagina(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a): pass

        def do_POST(self):                                    # de pagina meldt welke toetsen ingedrukt zijn
            d = self.rfile.read(min(200, int(self.headers.get("Content-Length") or 0))).decode("ascii", "replace")
            if self.path == "/toetsen": druk[:] = [tuple(q for q in d.split() if q in ("links", "rechts", "op", "neer", "sneller", "trager", "tijd")), time.time()]
            if demo.naam == "pc" and self.path == "/toetsen": naar_pc(set(druk[0]))
            self.send_response(204); self.end_headers()

        def do_GET(self):
            if self.path != "/stroom":
                d = ("<!doctype html><meta charset=utf-8><title>Vérité op de 1768</title><style>body{margin:0;background:#111;display:grid;place-items:center;height:100vh}"
                     "img{width:min(100vw,133vh);image-rendering:pixelated}</style><img src=/stroom>" + uitleg).encode()
                self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(d))); self.end_headers(); self.wfile.write(d); return
            self.send_response(200); self.send_header("Content-Type", "multipart/x-mixed-replace; boundary=beeld"); self.end_headers(); gezien = 0
            try:
                while True:
                    with slot: slot.wait_for(lambda: laatste[1] > gezien); d, gezien = laatste
                    self.wfile.write(b"--beeld\r\nContent-Type: image/jpeg\r\nContent-Length: %d\r\n\r\n" % len(d) + d + b"\r\n")
            except OSError: pass

    s = http.server.ThreadingHTTPServer(("127.0.0.1", poort), Pagina); s.daemon_threads = True; threading.Thread(target=s.serve_forever, daemon=True).start()
    print("open http://localhost:%d - stoppen met Ctrl-C" % poort, flush=True); t, n, b = time.time(), 0, 0
    for d in (pc_beelden(kaart, demo.stroom, mjpeg.kwant(kwaliteit)) if demo.naam == "pc" else beelden(kaart, demo, mjpeg.kwant(kwaliteit))):
        with slot: laatste[:] = [d, laatste[1] + 1]; slot.notify_all()
        if neer and time.time() - druk[1] > 1: naar_pc(set())    # de browser is weg: alles loslaten
        n += 1; b += len(d)
        if time.time() - t > 2: print("%.1f beelden/s, %.1f KB per beeld" % (n / (time.time() - t), b / n / 1000), flush=True); t, n, b = time.time(), 0, 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("wat", choices=("stand", "geheugen", "toets", "live")); ap.add_argument("--demo", default="water", choices=("landschap", "water", "tnl", "pc")); ap.add_argument("--poort", type=int, default=8768)
    ap.add_argument("--kwaliteit", type=int, default=75); ap.add_argument("--mhz", type=float, default=10); ap.add_argument("--vrtjtag"); a = ap.parse_args()
    signal.signal(signal.SIGTERM, signal.default_int_handler); signal.signal(signal.SIGINT, signal.default_int_handler)   # ook op de achtergrond netjes stoppen
    kaart = Kaart(a.vrtjtag, a.mhz)
    if a.wat == "stand": print("naam %016x, tellers %016x, instructies/halt %016x, %s" % (kaart.st(0), kaart.st(1), kaart.st(2), kaart.stand()), "ddr4:", kaart.ddr(), kaart.ddr(2))
    elif a.wat == "geheugen": sys.exit(not all([geheugentoets(kaart, k) for k in (1, 2) if k == 1 or kaart.ddr(k) is not None]))
    elif a.wat == "toets": sys.exit(not (pc_toets(kaart) if a.demo == "pc" else toets(kaart, Demo(a.demo))))
    else:
        try: live(kaart, Demo(a.demo), a.poort, a.kwaliteit)
        except KeyboardInterrupt: kaart.dicht()


if __name__ == "__main__":
    main()
