#!/usr/bin/env python3
"""Toetst pc/vga.sv tegen de VGA van QEMU: dezelfde poort- en geheugenopdrachten voor beide, dan moeten gelezen bytes en beelden gelijk zijn.

  vga_test.py [stand ...]     zonder argumenten alles; vereist Icarus en qemu-system-i386 (anders overgeslagen)
QEMU draait zonder processor (qtest). De registers per beeldstand zijn de gewone waarden van de IBM VGA.
"""
import os, random, shutil, socket, subprocess, sys, tempfile, time
from concurrent.futures import ThreadPoolExecutor
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

# naam: (misc, seq 1-4, crtc 0-18, gc 0-8, att 10-13)
def h(s): return list(bytes.fromhex(s))
TEKST = ("67", "00030002", "5f4f50825581bf1f004f0d0e000000009c8e8f281f96b9a3ff", "0000000000100e00ff", "04000f08")
STANDEN = {
    "tekst80": TEKST,
    "tekst40": ("67", "09030002", "2d2728902ba0bf1f004f0d0e000000009c8e8f141f96b9a3ff", "0000000000100e00ff", "04000f08"),
    "tekst50": ("67", "00030002", "5f4f50825581bf1f00470607000000009c8e8f281f96b9a3ff", "0000000000100e00ff", "04000f08"),
    "tekst8": ("67", "01030002", "5f4f50825581bf1f004f0d0e000000009c8e8f281f96b9a3ff", "0000000000100e00ff", "00000f00"),
    "cga4": ("63", "09030002", "2d2728902b80bf1f00c10000000000009c8e8f140096b9a2ff", "0000000000300f00ff", "01000300"),
    "cga6": ("63", "01010006", "5f4f50825480bf1f00c10000000000009c8e8f280096b9c2ff", "0000000000000d00ff", "01000100"),
    "0d": ("63", "090f0006", "2d2728902b80bf1f00c00000000000009c8e8f140096b9e3ff", "0000000000000500ff", "01000f00".replace("00f0", "00f0")),
    "10": ("a3", "010f0006", "5f4f50825480bf1f00400000000000008385" "5d280f63bae3ff", "0000000000000500ff", "01000f00"),
    "12": ("e3", "010f0006", "5f4f508254800b3e0040000000000000ea8cdf2800e704e3ff", "0000000000000500ff", "01000f00"),
    "13": ("63", "010f000e", "5f4f50825480bf1f00410000000000009c8e8f284096b9a3ff", "0000000000400500ff", "41000f00"),
    "x240": ("e3", "010f0006", "5f4f508254800d3e0041000000000000ea8cdf2800e706e3ff", "0000000000400500ff", "41000f00"),
    "x400": ("63", "010f0006", "5f4f50825480bf1f0040000000000000" "9c8e8f280096b9e3ff", "0000000000400500ff", "41000f00"),
}


def stand(naam):
    m, s, c, g, a = map(h, STANDEN[naam]); o = [("o", 0x3C2, m[0] | 1), ("o", 0x3C4, 0), ("o", 0x3C5, 3)]
    for i, v in enumerate(s): o += [("o", 0x3C4, i + 1), ("o", 0x3C5, v)]
    o += [("o", 0x3D4, 0x11), ("o", 0x3D5, 0)]
    for i, v in enumerate(c):
        if i == 0x0A and naam.startswith("tekst"): v = 0x20   # cursor uit: die van QEMU knippert
        o += [("o", 0x3D4, i), ("o", 0x3D5, v)]
    for i, v in enumerate(g): o += [("o", 0x3CE, i), ("o", 0x3CF, v)]
    o += [("i", 0x3DA)]
    for i in range(16): o += [("o", 0x3C0, i), ("o", 0x3C0, 0x38 + i - 8 if i > 7 and not naam.startswith("x") else i)]
    for i, v in enumerate(a): o += [("o", 0x3C0, 0x10 + i), ("o", 0x3C0, v)]
    return o + [("o", 0x3C0, 0x14), ("o", 0x3C0, 0), ("o", 0x3C0, 0x20), ("o", 0x3C6, 255)]


def reg(poort, i, v): return [("o", poort, i), ("o", poort + 1, v)]
def att(i, v): return [("i", 0x3DA), ("o", 0x3C0, i), ("o", 0x3C0, v), ("o", 0x3C0, 0x20)]


def palet(r):
    o = [("o", 0x3C8, 0)]
    for _ in range(768): o.append(("o", 0x3C9, r.randrange(64)))
    return o


def vlakken(r, n=0x10000, stap=1):
    """Alle vier de vlakken vol toeval, in de gewone volgorde (zonder odd/even)."""
    o = reg(0x3C4, 4, 6) + reg(0x3CE, 5, 0) + reg(0x3CE, 6, 5) + reg(0x3CE, 8, 255) + reg(0x3CE, 1, 0) + reg(0x3CE, 3, 0)
    for v in range(4):
        o += reg(0x3C4, 2, 1 << v); o += [("l", 0xA0000 + a, r.randrange(1 << 32)) for a in range(0, n, 4)]
    return o


def lijst(naam):
    r = random.Random(naam)
    if naam == "registers":                                   # wat erin gaat moet er weer uit komen, en de kleurentabel loopt vanzelf door
        o = stand("13") + palet(r) + [("o", 0x3C7, 250)] + [("i", 0x3C9)] * 30
        for p, i in [(0x3C4, k) for k in (1, 2, 3, 4)] + [(0x3CE, k) for k in (0, 1, 2, 3, 4, 7, 8)] + [(0x3D4, k) for k in (0, 1, 9, 12, 13, 14, 15, 19)]: o += [("o", p, i), ("i", p + 1)]
        o += [("o", 0x3C8, 7)] + [("o", 0x3C9, k) for k in (1, 2, 3, 4, 5, 6)] + [("o", 0x3C7, 7)] + [("i", 0x3C9)] * 6
        o += reg(0x3D4, 0x11, 0x8E) + reg(0x3D4, 1, 0x33) + [("i", 0x3D5)] + reg(0x3D4, 0x0C, 0x12) + [("i", 0x3D5), ("i", 0x3CC)]
        return o
    if naam.startswith("geheugen"):                           # schrijf- en leesmodi door elkaar, met willekeurige registers
        o = stand("12") + vlakken(r, 256); vensters = {0: (0xA0000, 0x20000), 1: (0xA0000, 0x10000), 2: (0xB0000, 0x8000), 3: (0xB8000, 0x8000)}; w, k4, gem = 1, 0, 0
        for _ in range(4000):
            k = r.random()
            if k < .25:
                i = r.randrange(9)
                if i == 5:
                    gem = r.choice((0, 0, 1, 2, 3, 8, 16, 17)); o += reg(0x3CE, 5, gem)
                elif i == 6: w = r.randrange(4); o += reg(0x3CE, 6, w << 2 | 1)
                elif i == 3: o += reg(0x3CE, 3, r.choice((0, 0, 8, 16, 24)) | r.choice((0, 0, r.randrange(8))))
                else: o += reg(0x3CE, i, r.choice((0, 255, r.randrange(256))) & (255 if i == 8 else 15 if i != 4 else 3))
            elif k < .3: o += reg(0x3C4, 2, r.randrange(16))
            else:
                b, n = vensters[w]; a = b + (r.randrange(64) + r.choice((0, 0, min(n, 0x10000) - 64)))    # QEMU heeft meer geheugen: boven 64 KB per vlak loopt hij niet rond
                if r.random() < .5: o += [("b", a, r.randrange(256))]
                else: o += [("r", a)]
        # chain-4: zoals gebruikelijk zonder rekenwerk, wel met een vlakkenmasker
        o += reg(0x3CE, 0, 0) + reg(0x3CE, 1, 0) + reg(0x3CE, 3, 0) + reg(0x3CE, 5, 0x40) + reg(0x3CE, 6, 5) + reg(0x3CE, 8, 255) + reg(0x3C4, 4, 14) + reg(0x3D4, 0x14, 0x40)
        for _ in range(600):
            a = 0xA0000 + r.randrange(0, 64, 4)
            o += [r.choice((("l", a, r.randrange(1 << 32)), ("b", a + r.randrange(4), r.randrange(256)), ("L", a), ("r", a + r.randrange(4))))]
            if r.random() < .05: o += reg(0x3C4, 2, r.randrange(16))
        o += reg(0x3D4, 0x14, 0) + reg(0x3C4, 4, 6) + reg(0x3C4, 2, 15) + reg(0x3CE, 5, 0)
        for v in range(4): o += reg(0x3CE, 4, v) + [("L", 0xA0000 + a) for a in range(0, 64, 4)]
        return o
    basis = naam.split("+")[0]; o = palet(r) + vlakken(r)
    if basis.startswith("tekst"): o += reg(0x3C4, 2, 4) + [("b", 0xA0000 + 32 * c + y, r.randrange(256)) for c in range(256) for y in range(16)]
    o += stand(basis)
    if basis.startswith("tekst"):                             # QEMU kent geen knipperen, en trekt de negende punt bij B0-DF door in plaats van bij C0-DF
        for c in range(0, 0x8000, 4): t = r.randrange(1 << 32); o.append(("l", 0xB8000 + c, t ^ sum(0x80 << s for s in (0, 16) if 0xB0 <= t >> s & 255 < 0xC0)))
    if "+schuif" in naam: o += reg(0x3D4, 0x0C, 0x12) + reg(0x3D4, 0x0D, 0x35) + (att(0x13, 3) if basis == "0d" else []) + reg(0x3D4, 0x13, 0x30)
    if "+splits" in naam: o += reg(0x3D4, 0x0C, 0x40) + reg(0x3D4, 0x18, 0x9F) + reg(0x3D4, 7, STANDEN[basis] and h(STANDEN[basis][2])[7] & 0xEF) + reg(0x3D4, 9, h(STANDEN[basis][2])[9] & 0xBF)
    if "+font" in naam: o += reg(0x3C4, 3, 0x05)
    if "+kleur" in naam: o += att(0x14, 0x0A) + att(0x12, 0x0D)
    if "+p54" in naam: o += att(0x10, 0x81) + att(0x14, 0x0E)
    if "+punt" in naam: o += [("i", 0x3DA), ("o", 0x3C0, 0x13), ("p", 4), ("o", 0x3C0, 0x20)]     # alleen voor ons: QEMU schuift hier (ten onrechte) hele groepjes van vier
    return o + [("f",)]


BEELDEN = ["tekst80", "tekst40", "tekst50", "tekst8", "tekst80+font", "cga4", "cga6", "0d", "0d+schuif", "0d+splits", "10", "10+kleur", "12", "12+p54", "13", "13+schuif", "13+punt", "13+splits", "x240", "x240+schuif", "x400"]


def qemu(o, t):
    """Voert de lijst uit in QEMU; geeft de gelezen getallen en het beeld (breed, hoog, RGB)."""
    s, m = os.path.join(t, "q"), os.path.join(t, "m"); ppm = os.path.join(t, "b.ppm")
    q = subprocess.Popen(["qemu-system-i386", "-M", "isapc", "-vga", "std", "-display", "none", "-nic", "none", "-accel", "qtest", "-qtest-log", "none", "-qtest", "unix:%s,server=on,wait=off" % s, "-monitor", "unix:%s,server=on,wait=off" % m], stderr=subprocess.DEVNULL)
    try:
        for _ in range(100):
            if os.path.exists(s) and os.path.exists(m): break
            time.sleep(.05)
        time.sleep(.2); k = socket.socket(socket.AF_UNIX); k.connect(s); f = k.makefile("rwb"); uit, beeld = [], None
        def regel(x):
            if x[0] == "o": return b"outb 0x%x 0x%x\n" % x[1:]
            if x[0] == "i": return b"inb 0x%x\n" % x[1]
            if x[0] == "b": return b"writeb 0x%x 0x%x\n" % x[1:]
            if x[0] == "l": return b"writel 0x%x 0x%x\n" % x[1:]
            return (b"readb" if x[0] == "r" else b"readl") + b" 0x%x\n" % x[1]
        g = [x for x in o if x[0] != "f"]
        for i in range(0, len(g), 64):                        # in groepjes: anders wacht elke opdracht op een antwoord
            f.write(b"".join(regel(x) for x in g[i:i + 64])); f.flush()
            for x in g[i:i + 64]:
                a = f.readline().split(); assert a[0] == b"OK", a
                if x[0] in "irL": uit.append(int(a[1], 16))
        if o[-1] == ("f",):
            z = socket.socket(socket.AF_UNIX); z.connect(m); z.sendall(b"screendump %s\n" % ppm.encode())
            for _ in range(100):
                time.sleep(.05)
                if os.path.exists(ppm) and os.path.getsize(ppm) > 1000: break
            time.sleep(.2); d = open(ppm, "rb").read(); kop = d.split(b"\n", 3); b, hg = map(int, kop[1].split()); beeld = b, hg, kop[3]
        return uit, beeld
    finally: q.kill(); q.wait()


def rtl(o, t, vvp):
    i, u = os.path.join(t, "in"), os.path.join(t, "uit")
    open(i, "w").write("\n".join(" ".join([x[0]] + ["%x" % y for y in x[1:]]) for x in o) + "\n")
    subprocess.run(["vvp", "-n", vvp, "+in=" + i, "+uit=" + u], check=True, timeout=400, stdout=subprocess.DEVNULL); r = open(u).read().split("\n"); uit, beeld = [], None
    if "BEELD" in "".join(r[-600:]) or o[-1] == ("f",):
        k = next(k for k, x in enumerate(r) if x.startswith("BEELD")); _, b, hg, _ = r[k].split(); beeld = int(b), int(hg), r[k + 1:k + 1 + int(hg)]; uit = r[:k]
    else: uit = [x for x in r if x and not x.startswith("EINDE")]
    assert any(x == "EINDE 0" for x in r[-3:]), "schrijft buiten zijn beeldgeheugen"
    return [int(x, 16) if "x" not in x.lower() else -1 for x in uit], beeld


def vergelijk(naam, vvp):
    o = lijst(naam)
    with tempfile.TemporaryDirectory(dir="/tmp") as t: (gq, bq), (gr, br) = [f([("o", 0x3C0, w) if x[0] == "p" else x for x in o], *a) for f, w, a in ((qemu, 0, (t,)), (rtl, 4, (t, vvp)))]; punt = 2 * ("+punt" in naam)
    lees = [x for x in o if x[0] in "irL"]; n = [k for k, (a, b) in enumerate(zip(gq, gr)) if a != b and lees[k] != ("i", 0x3DA)]
    if len(gq) != len(gr) or n: return False, "%d van %d gelezen waarden anders%s" % (len(n), len(gq), ", eerste: %s QEMU %x, wij %x" % (lees[n[0]], gq[n[0]], gr[n[0]]) if n else "")
    if not bq: return True, "%d gelezen waarden gelijk" % len(gq)
    b, hg, px = br; B, H, d = bq
    if B % b or H % hg: return False, "maat %dx%d, QEMU %dx%d" % (b, hg, B, H)
    fx, fy, fout, eerste = B // b, H // hg, 0, None
    for y in range(H):
        rij = px[y // fy]
        for x in range(B - punt * fx):
            p = 3 * (y * B + x + punt * fx); w = (d[p] >> 3) << 11 | (d[p + 1] >> 2) << 5 | d[p + 2] >> 3; k = 4 * (x // fx)
            if "%04x" % w != rij[k:k + 4]: fout += 1; eerste = eerste or (x, y, "%04x" % w, rij[k:k + 4])
    return not fout, "%dx%d, QEMU %dx%d%s" % (b, hg, B, H, ": %d punten anders, eerste %s" % (fout, eerste) if fout else ", elk punt gelijk")


def main():
    if not shutil.which("iverilog") or not shutil.which("qemu-system-i386"): print("(VGA overgeslagen: Icarus of QEMU ontbreekt)"); return True
    namen = sys.argv[1:] or ["registers", "geheugen", "geheugen2"] + BEELDEN
    with tempfile.TemporaryDirectory() as t, ThreadPoolExecutor(6) as e:
        v = os.path.join(t, "v.vvp"); subprocess.run(["iverilog", "-g2012", "-o", v] + [os.path.join(R, "pc", n) for n in ("tb_vga.sv", "vga.sv")], check=True); goed = True
        for n, (ok, tekst) in zip(namen, e.map(lambda n: vergelijk(n, v), namen)): goed &= ok; print("%s VGA %s: %s" % ("OK   " if ok else "FOUT ", n, tekst), flush=True)
    return goed


if __name__ == "__main__": sys.exit(not main())
