#!/usr/bin/env python3
"""Laat het taalmodel trit schrijven op de 1768 (ontwerp bitnet/rtl/trit_1768.sv). Dat moet al op de kaart staan; dit programma laadt nooit een ontwerp.

    python3 bitnet/trit1768.py laad                                  het model over de kabel naar de kaart (een keer na het aanzetten)
    python3 bitnet/trit1768.py schrijf "Once upon a time" [--tokens 200]
    python3 bitnet/trit1768.py toets [--tokens 120]                  vergelijkt elke uitkomst met de C-versie
    python3 bitnet/trit1768.py pagina [--poort 8769] [--netwerk CODE]   livepagina: typ een begin en de kaart schrijft het verhaal af
Met --netwerk is de pagina ook op andere apparaten op het eigen netwerk te openen, op http://<adres>:<poort>/CODE/. De pagina laadt het model zelf als dat nog niet op de kaart staat.
Opties: --model bitnet/model/tinystories-15m.trit   --mhz 15   --vrtjtag fpga1768/host/linux/op_afstand.sh"""
import argparse, codecs, http.server, json, os, signal, subprocess, sys, tempfile, threading, time
HIER = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HIER, "..", "tools"))
NAAM, M64 = 0x5452495431373638, (1 << 64) - 1
BEGINNEN = ("Once upon a time", "The dragon was sad because", "Tom and Lily went to the park. They saw a big")


def draai1(h): return (h << 1 | h >> 63) & M64


def stromen(hexregels):
    """De uitvoer van "pak ... hex" als {vak: woorden van 64 bits}, en het controlegetal in de volgorde van versturen."""
    v = {}
    for r in hexregels: v.setdefault(int(r[:2], 16), []).append(int(r[2:18], 16))
    h = 0
    for k in sorted(v):
        for w in v[k]: h = draai1(h) ^ w
    return {k: v[k] for k in sorted(v)}, h


def opdrachten(tokens, eind, hoogstens, alles=False, door=False):
    """Wat er over de kabel moet om na deze tokens verder te schrijven, als (opdracht, waarde)."""
    return [(21, i << 16 | t) for i, t in enumerate(tokens)] + [(22, alles << 31 | door << 30 | hoogstens << 16 | len(tokens)), (23, eind)]


def uitslag(woorden):
    """Twee woorden per token: [(beste, klokslagen, fout, controlegetal)]."""
    return [(a >> 32 & 0xFFFF, a & 0xFFFFFFFF, a >> 61, b) for a, b in zip(woorden[::2], woorden[1::2])]


def verwacht(uitvoer):
    """Hetzelfde uit "pak ... uit": per token (beste, controlegetal), of None als er geen uitkomsten gevraagd zijn."""
    r, h, i = [], 0, 0
    for s in uitvoer.splitlines():
        if s.startswith("score"): continue
        if s == "stil": r.append(None)
        elif s.startswith("beste"): _, b, _, u = s.split(); r.append((int(b), draai1(h) ^ int(u, 16))); h = i = 0
        else: h = draai1(h) ^ (i << 48 | int(s, 16)); i += 1
    return r


def bouw_pak(map):
    subprocess.run([os.environ.get("CC", "cc"), "-std=gnu99", "-O2", "-I", HIER, "-o", map + "/pak", HIER + "/rtl/pak.c", HIER + "/ref.c", "-lm"], check=True)
    return map + "/pak"


class Trit:
    """Een open verbinding met trit op de kaart. pak is het programma uit bouw_pak, met het model en de maten P en BYTES erachter."""
    def __init__(self, kaart, pak):
        self.kaart, self.prog = kaart, pak
        if kaart.st(0) != NAAM: kaart.dicht(); raise SystemExit("trit_1768 staat niet op de kaart")
        self.ctx, self.khz = kaart.st(2) >> 16 & 0xFFFF, kaart.st(4) & 0xFFFFFFFF
        self.woorden = [bytes.fromhex(r) for r in self.pak("woorden").split("\n")][:-1]

    def pak(self, *x): return subprocess.run([*self.prog, *map(str, x)], check=True, capture_output=True, text=True).stdout

    def geladen(self): return self.kaart.st(2) >> 32, self.kaart.st(3)

    def laad(self, alleen_nodig=False):
        """Zet het model op de kaart. Geeft (aantal woorden, klopt het, wat de kaart telde)."""
        v, h = stromen(self.pak("hex", self.ctx).split()); n = sum(map(len, v.values()))
        if alleen_nodig and self.geladen() == (n, h): return n, True, (n, h)
        self.kaart.op(25)
        for k in v:
            self.kaart.op(20, k); d = b"".join(x.to_bytes(8, "big") for x in v[k]); self.kaart.zend("f %d" % len(d), d)
        g = self.geladen(); return n, g == (n, h), g

    def tokens(self, begin): return [int(x) for x in self.pak("tokens", self.ctx, begin).split(",")]

    def schrijf(self, tokens, hoogstens):
        """tokens begint met het eindtoken. Geeft (uitslag per plaats, klokslagen samen)."""
        for o, v in opdrachten(tokens, tokens[0], hoogstens): self.kaart.op(o, v)
        t = time.time()
        while (s := self.kaart.st(1)) >> 28 & 1:
            if time.time() - t > 10: raise SystemExit("de kaart blijft bezig: %016x" % s)
        n = s >> 16 & 0x1FF; d = self.kaart.lees(0, 16 * n)
        return uitslag([int.from_bytes(d[i:i + 8], "big") for i in range(0, len(d), 8)]), s >> 32

    def anders(self, tokens, u):
        """De plaatsen waar de kaart iets anders uitrekende dan kern.c."""
        gegeven = (tokens + [x[0] for x in u[len(tokens) - 1:]])[:len(u)]
        wil = verwacht(self.pak("uit", self.ctx, ",".join(map(str, gegeven)), ",".join("%d" % (i >= len(tokens) - 1) for i in range(len(u)))))
        return [i for i, (x, y) in enumerate(zip(u, wil)) if y and (x[0], x[3]) != y]


class Verteller:
    """Wat de livepagina vraagt, een verzoek tegelijk. maak() geeft een Trit; na een fout wordt bij het volgende verzoek opnieuw verbonden."""
    RECHT = str.maketrans({"\u2018": "'", "\u2019": "'", "\u201c": '"', "\u201d": '"', "\u2026": "...", "\u2013": "-", "\u2014": "-", "\r": None, "\0": None})     # een iPad maakt kromme aanhalingstekens; het model kent alleen rechte

    def __init__(self, maak, hooguit=60): self.maak, self.hooguit, self.slot, self.trit, self.oud, self.nr = maak, hooguit, threading.Lock(), None, {}, 0

    def open(self):
        if self.trit is None:
            t = self.maak(); goed = False
            try: goed = t.laad(True)[1]
            finally:
                if not goed: t.kaart.dicht()
            if not goed: raise SystemExit("het model kwam niet goed op de kaart")
            self.trit = t
        return self.trit

    def schrijf(self, begin):
        begin = begin.translate(self.RECHT).strip()
        with self.slot:
            wacht = None
            try:
                t = self.open(); tokens = t.tokens(begin)
                if len(tokens) >= t.ctx: return {"fout": "Je begin is te lang: %d tokens, en er passen er %d op de kaart." % (len(tokens), t.ctx - 1)}
                if hasattr(t.kaart, "p"): wacht = threading.Timer(self.hooguit, t.kaart.p.terminate); wacht.daemon = True; wacht.start()     # hangt de verbinding, dan niet eeuwig wachten
                u, tijd = t.schrijf(tokens, t.ctx)
            except (SystemExit, OSError, subprocess.CalledProcessError) as f:
                if self.trit: self.trit.kaart.dicht()
                self.trit = None; print("fout:", f, file=sys.stderr, flush=True); return {"fout": "De kaart antwoordt niet: %s." % f}
            finally:
                if wacht: wacht.cancel()
            nieuw = [x[0] for x in u[len(tokens) - 1:]]; af = nieuw[-1] == tokens[0]; d = codecs.getincrementaldecoder("utf-8")("replace"); self.nr += 1
            self.oud[self.nr] = (tokens, u); self.oud.pop(self.nr - 50, None)
            stukken = [d.decode(t.woorden[k]) for k in (nieuw[:-1] if af else nieuw)]; k = sum(x[1] for x in u[len(tokens) - 1:])
            return {"nr": self.nr, "begin": begin, "stukken": stukken, "af": af, "erin": len(tokens), "geschreven": len(nieuw), "ms": tijd / t.khz, "tps": len(nieuw) * t.khz * 1000 / k, "mhz": t.khz / 1000, "ctx": t.ctx, "vlag": any(x[2] for x in u)}

    def toets(self, nr):
        with self.slot: t, w = self.trit, self.oud.get(nr)
        if not t or not w: return {"fout": "Dit verhaal is niet meer bewaard."}
        return {"anders": len(t.anders(*w)), "tokens": len(w[1]) - len(w[0]) + 1, "uitkomsten": len(t.woorden)}


def serveer(verteller, poort, netwerk=None):
    """Start de webserver: / is de pagina, /schrijf krijgt het begin als tekst, /toets het nummer van een verhaal. Met netwerk (een code) voor andere apparaten, alleen onder /code/."""
    basis = "/%s/" % netwerk if netwerk else "/"

    class Pagina(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a): pass

        def geef(self, d, soort):
            self.send_response(200); self.send_header("Content-Type", soort + "; charset=utf-8"); self.send_header("Cache-Control", "no-store"); self.send_header("Content-Length", str(len(d))); self.end_headers(); self.wfile.write(d)

        def do_GET(self):
            if self.path != basis: self.send_error(404); return
            with open(HIER + "/pagina.html", "rb") as f: self.geef(f.read(), "text/html")

        def do_POST(self):
            try: n = int(self.headers.get("Content-Length") or 0)
            except ValueError: n = -1
            if self.path not in (basis + "schrijf", basis + "toets"): self.send_error(404); return
            if not 0 <= n <= 8000: self.send_error(413); return
            d = self.rfile.read(n).decode("utf-8", "replace")
            try: r = verteller.schrijf(d) if self.path.endswith("schrijf") else verteller.toets(int(d) if d.isdecimal() else -1)
            except Exception as f: print("fout:", repr(f), file=sys.stderr, flush=True); r = {"fout": "Er ging iets mis in trit1768.py; de melding staat daar."}
            self.geef(json.dumps(r).encode(), "application/json")

    s = http.server.ThreadingHTTPServer(("0.0.0.0" if netwerk else "127.0.0.1", poort), Pagina); s.daemon_threads = True
    threading.Thread(target=s.serve_forever, daemon=True).start(); return s, "http://localhost:%d%s" % (s.server_address[1], basis)


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("wat", choices=("laad", "schrijf", "toets", "pagina")); a.add_argument("begin", nargs="?", default=BEGINNEN[0]); a.add_argument("--tokens", type=int, default=0); a.add_argument("--poort", type=int, default=8769); a.add_argument("--netwerk", metavar="CODE")
    a.add_argument("--model", default=HIER + "/model/tinystories-15m.trit"); a.add_argument("--mhz", type=float, default=15); a.add_argument("--vrtjtag"); a = a.parse_args()
    import kaart1768
    with tempfile.TemporaryDirectory() as w:
        pak = [bouw_pak(w), a.model, "32", "26"]

        def maak(): return Trit(kaart1768.Kaart(a.vrtjtag, a.mhz), pak)
        if a.wat == "pagina":
            v = Verteller(maak); v.open(); s, adres = serveer(v, a.poort, a.netwerk); signal.signal(signal.SIGTERM, lambda *_: sys.exit(0)); print("open %s - stoppen met Ctrl-C" % adres, flush=True)
            try:
                while True: time.sleep(3600)
            except KeyboardInterrupt: return 0
            finally:
                s.shutdown()
                with v.slot:
                    if v.trit: v.trit.kaart.dicht()
        t = maak()
        if a.wat == "laad":
            b = time.time(); n, goed, g = t.laad(); print("model geladen: %d woorden, %.1f s, %s" % (n, time.time() - b, "controlegetal klopt" if goed else "FOUT: de kaart telde %d woorden, controlegetal %016x" % g))
            t.kaart.dicht(); return not goed
        fout = 0
        for begin in ([a.begin] if a.wat == "schrijf" else BEGINNEN):
            tokens = t.tokens(begin); u, tijd = t.schrijf(tokens, min(t.ctx, len(tokens) + (a.tokens or (t.ctx if a.wat == "schrijf" else 120))))
            nieuw = [x[0] for x in u[len(tokens) - 1:]]; print("\n" + begin + b"".join(t.woorden[k] for k in nieuw if k != tokens[0]).decode(errors="replace")); m = len(nieuw); k = sum(x[1] for x in u[len(tokens) - 1:]) / m; vlag = any(x[2] for x in u); fout += vlag
            print("\n%d tokens erin, %d geschreven in %.1f ms bij %.1f MHz: %.0f tokens per seconde (%.0f klokslagen per token)%s" % (len(tokens), m, tijd / t.khz, t.khz / 1000, t.khz * 1000 / k, k, "; FOUTVLAG" if vlag else ""))
            if a.wat == "toets":
                f = t.anders(tokens, u); fout += len(f)
                print("vergeleken met C: %d tokens x %d uitkomsten, %s" % (m, len(t.woorden), "alles gelijk" if not f else "%d tokens anders, de eerste op plaats %d" % (len(f), f[0])))
        t.kaart.dicht(); return bool(fout)


if __name__ == "__main__": sys.exit(main())
