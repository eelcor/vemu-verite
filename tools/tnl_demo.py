#!/usr/bin/env python3
"""tnl_demo - transform en lighting op de kaart, met eigen microcode (microcode/tnl.s) in vemu.

Gebruik: python3 tools/tnl_demo.py uit.png|uit.gif [--beelden n] [--model knoop|ring|bol] [--delen n] [--meet]
  Het model staat in het kaartgeheugen. Per beeld gaan alleen 23 woorden naar de kaart: matrix, lichtrichting en aantallen.
  --meet: draait één beeld in de RTL (Icarus Verilog), vergelijkt die met vemu en geeft de cycli per hoekpunt en per driehoek.
Vereist Pillow en numpy; er is geen driverbestand nodig.
"""
import argparse, colorsys, os, re, struct, subprocess, sys, tempfile
import numpy as np
from PIL import Image
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(R, "tools"))
import vasm
B, H, PUNTEN, HOEKEN, UIT, ACHTER, Z, KADERS, KADER = 320, 240, 0x10000, 0x30000, 0x50000, 0x70000, 0xA0000, 0x100000, 320 * 240 * 2
MAX_PUNT, MAX_HOEK = 4096, 8192
f16 = lambda v: int(round(v * 65536)) & 0xFFFFFFFF


def buis(kromme, straal, nu, nv, rond=1):
    """Gesloten buis om een gesloten kromme; geeft plaats, normaal en kleur per hoekpunt, en driehoeken."""
    t = np.arange(nu) / nu * 2 * np.pi; h = 1e-4
    c = kromme(t); d1 = kromme(t + h) - kromme(t - h); d1 /= np.linalg.norm(d1, axis=1)[:, None]
    n = np.cross(d1, np.roll(c, 1, 0) + np.roll(c, -1, 0) - 2 * c); n /= np.linalg.norm(n, axis=1)[:, None]; b = np.cross(d1, n)
    a = np.arange(nv) / nv * 2 * np.pi
    nrm = n[:, None] * np.cos(a)[None, :, None] + b[:, None] * np.sin(a)[None, :, None]
    kl = [[tuple(int(255 * q) for q in colorsys.hsv_to_rgb((rond * i / nu) % 1, .78 if j % 4 < 2 else .45, .95)) for j in range(nv)] for i in range(nu)]
    p = (c[:, None] + straal * nrm).reshape(-1, 3)
    k = lambda i, j: i % nu * nv + j % nv
    tri = [q for i in range(nu) for j in range(nv) for q in ((k(i, j), k(i + 1, j), k(i + 1, j + 1)), (k(i, j), k(i + 1, j + 1), k(i, j + 1)))]
    return p, nrm.reshape(-1, 3), [q for r in kl for q in r], tri


def model(naam, delen=1.0):
    n = lambda v: max(3, int(round(v * delen)))
    if naam == "knoop":
        return buis(lambda t: np.stack([(2 + np.cos(3 * t)) * np.cos(2 * t), (2 + np.cos(3 * t)) * np.sin(2 * t), 1.25 * np.sin(3 * t)], -1) * .47, .23, n(128), n(12), 2)
    if naam == "ring":
        return buis(lambda t: np.stack([np.cos(t), np.sin(t), 0 * t], -1), .45, n(48), n(24))
    nu, nv = n(48), n(24); p = []                              # bol
    for j in range(nv + 1):
        for i in range(nu):
            a, b = i / nu * 2 * np.pi, j / nv * np.pi; p.append((np.sin(b) * np.cos(a), np.cos(b), np.sin(b) * np.sin(a)))
    p = np.array(p); k = lambda i, j: j * nu + i % nu
    kl = [(235, 60, 50) if (i * 12 // nu + j * 8 // nv) % 2 else (240, 235, 225) for j in range(nv + 1) for i in range(nu)]
    return p * 1.35, p, kl, [q for j in range(nv) for i in range(nu) for q in ((k(i, j), k(i, j + 1), k(i + 1, j + 1)), (k(i, j), k(i + 1, j + 1), k(i + 1, j)))]


def b565(a):
    a = a.astype(np.uint16); return ((a[..., 0] >> 3) << 11 | (a[..., 1] >> 2) << 5 | a[..., 2] >> 3).astype(">u2").tobytes()


def achtergrond():
    y, x = np.mgrid[0:H, 0:B]; d = np.hypot((x - B / 2) / 190, (y - H / 2) / 150)
    a = np.clip(1 - d, 0, 1)[..., None] * np.array([44, 58, 96]) + np.array([10, 12, 24])
    r = np.random.default_rng(2).random((H, B, 1)) * 8         # ruis tegen strepen in 565
    return b565(np.clip(a + r - 4, 0, 255))


def geheugen(p, n, kleur, tri, achter):
    assert len(p) <= MAX_PUNT and len(tri) <= MAX_HOEK, "model te groot voor de tabellen"
    woorden, _ = vasm.assemble(open(os.path.join(R, "microcode", "tnl.s")).read())
    ram = bytearray(Z)
    for a, w in woorden.items():
        ram[a:a + 4] = w.to_bytes(4, "big")
    zet = lambda a, b: ram.__setitem__(slice(a, a + len(b)), b)
    zet(PUNTEN, b"".join(struct.pack(">8I", f16(q[0]), f16(q[1]), f16(q[2]), f16(m[2]), f16(m[0]), f16(m[1]), k[0] << 16 | k[1] << 8 | k[2], 0) for q, m, k in zip(p, n, kleur)))
    zet(HOEKEN, b"".join(struct.pack(">4I", *(UIT + 32 * i for i in t), 0) for t in tri))
    zet(ACHTER, achter)
    return bytes(ram)


def draai(a, b, c):
    """Draaimatrix (rijen = x naar rechts, y omlaag, z van de kijker af)."""
    s, k = np.sin([a, b, c]), np.cos([a, b, c])
    return np.array([[k[2], -s[2], 0], [s[2], k[2], 0], [0, 0, 1]]) @ np.array([[1, 0, 0], [0, k[0], -s[0]], [0, s[0], k[0]]]) @ np.array([[k[1], 0, s[1]], [0, 1, 0], [-s[1], 0, k[1]]])


def opdracht(m, np_, nt, licht=(-.5, -.75, -.55), afstand=4.6, brand=290, plek=0):
    """De 23 woorden van één beeld. Licht en glansrichting worden teruggedraaid naar de assen van het model."""
    l = np.array(licht) / np.linalg.norm(licht); h = l + (0, 0, -1); h /= np.linalg.norm(h)
    lo, ho, s = m.T @ l, m.T @ h, brand / 16
    g = [m[0, 0] * s, m[1, 0] * s, m[0, 1] * s, m[1, 1] * s, m[0, 2] * s, m[1, 2] * s, 0, 0, *m[2], afstand, *lo, *ho, .22, .85]
    return [KADERS + plek * KADER, np_, nt] + [f16(v) for v in g]


def stand(k, n):
    h = 2 * np.pi * k / n
    return draai(.5 + .35 * np.sin(h), h, .25 * np.sin(h + 1))


def vemu(ram, fifo, beelden=1, uit=((KADERS, KADER),)):
    with tempfile.TemporaryDirectory() as d:
        p = lambda q: os.path.join(d, q)
        open(p("ram.bin"), "wb").write(ram); open(p("f.hex"), "w").write("\n".join("%08x" % w for w in fifo))
        a, n = uit[0][0], uit[0][1] * beelden
        r = subprocess.run([os.path.join(R, "vemu"), "--load", p("ram.bin") + "@0", "--start", "0x100", "--fifo-file", p("f.hex"), "--strict", "--max", "200000000",
                            "--memdump", "%s@0x%x,%d" % (p("m.bin"), a, n)], capture_output=True, text=True)
        if "wacht op invoer-FIFO" not in r.stdout:
            sys.exit(r.stdout + r.stderr)
        return open(p("m.bin"), "rb").read(), r.stdout


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("uit", nargs="?"); ap.add_argument("--beelden", type=int, default=60); ap.add_argument("--model", default="knoop", choices=("knoop", "ring", "bol"))
    ap.add_argument("--delen", type=float, default=1.0, help="fijnheid van het model"); ap.add_argument("--meet", action="store_true")
    ap.add_argument("--geheugen", type=int, default=1, help="voor --meet: 0 = zonder wachttijd, 1 = blok-RAM, 2 = SDRAM")
    a = ap.parse_args(); p, n, kl, tri = model(a.model, a.delen); ram = geheugen(p, n, kl, tri, achtergrond())
    print("%s: %d hoekpunten, %d driehoeken" % (a.model, len(p), len(tri)))
    if a.uit:
        lus = a.uit.endswith(".gif"); ks = [(k, a.beelden) for k in range(a.beelden)] if lus else [(7, 60)]; beelden = []
        for i in range(0, len(ks), 16):
            deel = ks[i:i + 16]
            m, tekst = vemu(ram, [w for j, k in enumerate(deel) for w in opdracht(stand(*k), len(p), len(tri), plek=j)], len(deel))
            q = np.frombuffer(m, ">u2").reshape(-1, H, B).astype(np.uint32)
            beelden += [Image.fromarray(z).resize((2 * B, 2 * H), Image.NEAREST) for z in np.stack([(q >> 11) * 255 // 31, (q >> 5 & 63) * 255 // 63, (q & 31) * 255 // 31], -1).astype(np.uint8)]
        if lus:
            beelden[0].save(a.uit, save_all=True, append_images=beelden[1:], duration=50, loop=0)
        else:
            beelden[0].save(a.uit)
        print(re.search(r"status.*", tekst).group(0)); print(re.search(r"draws=.*", tekst).group(0)); print("%d beeld(en) -> %s" % (len(beelden), a.uit))
    if a.meet:
        import rtl_cmp
        from concurrent.futures import ThreadPoolExecutor
        rtl_cmp.bouw(); m = stand(7, 60); V, T = len(p), len(tri)
        def doe(v, t):
            goed, x = rtl_cmp.vergelijk(ram, start=0x100, fifo=opdracht(m, v, t), geheugen=a.geheugen); return goed, x, int(re.search(r"(\d+) cycli", x).group(1))
        with ThreadPoolExecutor(3) as pool:                    # verschillen geven de kosten per hoekpunt en per driehoek
            alles, geenhoek, half = pool.map(lambda q: doe(*q), ((V, T), (V, 1), (V // 2, 1)))
        hp, dr = (geenhoek[2] - half[2]) / (V - V // 2), (alles[2] - geenhoek[2]) / (T - 1)
        goed = alles[0] and geenhoek[0] and half[0]
        print("RTL %s aan vemu: %s" % ("gelijk" if goed else "NIET gelijk", alles[1]))
        print("per hoekpunt %.1f cycli; per driehoek gemiddeld %.1f cycli (achterkanten meegeteld, met tekenen)" % (hp, dr))
        sys.exit(not goed)


if __name__ == "__main__":
    main()
