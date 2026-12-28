#!/usr/bin/env python3
"""Toetst de C-bibliotheek en de tekenlaag van Quake op RISC-V (riscv/), zonder Quake en zonder driverbestanden.
Nodig: LLVM met RISC-V, lld en qemu-system-riscv32; anders wordt de proef overgeslagen."""
import math, os, shutil, struct, subprocess, sys, tempfile
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, R + "/riscv")
import beeld_rtl, bouw
fouten = 0


def ok(naam, goed, uitleg=""):
    global fouten; fouten += not goed; print(("OK    " if goed else "FOUT  ") + naam + ("" if goed else "  " + str(uitleg)))


def f(x): return struct.unpack("<f", struct.pack("<I", x))[0]


def lees(d, k):
    """Veelhoeken als (toestand, vorm, hoekpunten); toestand = registers en de laatste textuur."""
    b = open("%s/proef%d.fifo" % (d, k), "rb").read(); w = struct.unpack("<%dI" % (len(b) // 4), b); reg, tex, uit = {}, None, []
    for i, s, n, vorm in beeld_rtl.ontleed(w):
        if s == "register": reg[w[i] & 0x7F] = w[i + 1]
        elif s == "textuur": tex = w[i + 1:i + 6]
        elif s in ("driehoek", "waaier"): m = beeld_rtl.PUNT[vorm]; uit.append((dict(reg), tex, vorm, [[f(x) for x in w[i + 1 + m * j:i + 1 + m * j + m]] for j in range(3)]))
        elif s == "vervolg": uit[-1][3].append([f(x) for x in w[i + 1:i + n]])
    return uit


def dichtbij(a, b, e): return len(a) == len(b) and all(abs(x - y) <= e for x, y in zip(a, b))


def main():
    if not bouw.LL or not shutil.which("qemu-system-riscv32"): print("overgeslagen: LLVM of qemu-system-riscv32 ontbreekt"); return
    if b"riscv32" not in subprocess.run([bouw.LL + "/clang", "--print-targets"], capture_output=True).stdout: print("overgeslagen: deze LLVM kent geen RISC-V"); return
    with tempfile.TemporaryDirectory() as d:
        bouw.bouw_proef(d); open(d + "/pak0.pak", "wb").write(b"\0" * 16)
        r = subprocess.run([R + "/riscv/draai.sh", d], env={**os.environ, "ELF": "proef.elf"}, capture_output=True, text=True, timeout=60); t = r.stdout + r.stderr
        ok("programma komt tot het eind", "KLAAR" in t and r.returncode == 0, t[-300:])
        reken = {"sin": math.sin, "cos": math.cos, "atan": math.atan, "floor": math.floor, "ceil": math.ceil, "exp": math.exp, "sqrt": math.sqrt, "log": math.log}; erg = {}
        for l in t.split("\n"):
            if not l.startswith("R "): continue
            _, n, x, h = l.split(); v = struct.unpack(">d", bytes.fromhex(h))[0]
            if n in reken: i = round(float(x) / .37); w = reken[n](i * .37)
            elif n == "atan2": x = float(x); w = x if x < math.pi - 1e-6 else x - 2 * math.pi if x > math.pi + 1e-6 else math.copysign(math.pi, v)
            else: w = {"pow": 2.5 ** 3.5, "atof": -12.375, "fmod": 1.5}[n]
            erg[n] = max(erg.get(n, 0), abs(v - w) / max(1, abs(w)))
        ok("rekenfuncties (12)", len(erg) == 12 and max(erg.values()) < 1e-6, erg)
        ok("printf", "T [   42|42   |-0042|beef|tekst|afg|q|  7%|3.14|  -2.500|-2147483648]" in t, [l for l in t.split("\n") if l.startswith("T [")])
        ok("geheugen- en tekstfuncties", "T geheugen 0, vergelijken 1 1 1, sprong 0" in t); ok("setjmp en longjmp", "T terug met 7" in t)
        a = lees(d, 1); (reg, tex, vorm, p) = a[0]
        ok("vierkant: een waaier van vier punten", len(a) == 1 and vorm == 19 and len(p) == 4, a)
        z = ((4100 / 4092) * 20 - 2 * 4096 * 4 / 4092) / 20; z = (z + 1) / 2 * 65535       # diepte op afstand 20
        half = [.5 / 32] * 2; wil = [(240, 320, 0, 0), (400, 320, 1, 0), (400, 160, 1, 1), (240, 160, 0, 1)]
        ok("projectie, diepte, textuur en 1/w", all(dichtbij(q, (x, y, z, s - half[0], u - half[1], .05), .01) for q, (x, y, s, u) in zip(p, wil)), (p, z))
        ok("toestand: mengen, Z-test, filter", reg[5] == 0xC | 1 << 20 | 1 << 19 | 6 << 4 | 1 << 8 | 3 << 12 | 1 << 16 and reg[1] == 4 | 1 << 4 | 0x80, {k: hex(v) for k, v in reg.items()})
        ok("textuurmaten", tex[0] == 0x100000 + 3 * 614400 and beeld_rtl.STAP(tex[1]) == 64 and tex[2:] == (31 << 16 | 31, 32 << 16, 32 << 16), tex)
        m = open(d + "/proef.mem", "rb").read(); w = [i * 0x010307 for i in range(1024)]; ok("textuur als 565, big-endian", m[:2048] == b"".join(struct.pack(">H", (x & 255) >> 3 << 11 | (x >> 8 & 255) >> 2 << 5 | (x >> 16 & 255) >> 3) for x in w))
        ok("achterkant en buiten beeld vervallen", lees(d, 2) == [], lees(d, 2))
        a = lees(d, 3); ok("kleur per hoekpunt (r a g b)", len(a) == 1 and a[0][2] == 21 and [q[:4] for q in a[0][3]] == [[255, 255, 0, 0], [0, 127.5, 255, 0], [0, 255, 0, 255]] and a[0][0][1] == 0, a)
        a = lees(d, 4); ok("klein vlak neemt een grover niveau", a[0][1][2] == 15 << 16 | 15, a[0][1])
        a = lees(d, 5); p = [q for x in a for q in x[3]]
        ok("afknippen aan de rand en bij het oog", len(a) == 2 and all(-.01 <= q[0] <= 640.01 and -.01 <= q[1] <= 480.01 and -1 <= q[2] <= 65536 and 0 < q[5] <= .2501 for q in p) and max(q[5] for q in p) > .2, a)
        r = max(abs(q[3] + .5 / 32 - ((q[0] - 320) * 20 / 320 / 40)) for q in a[0][3]); ok("textuur klopt op de nieuwe hoekpunten", r < 1e-4 and abs(max(q[0] for q in a[0][3]) - 640) < .01, r)
    print("%d fouten" % fouten); sys.exit(fouten > 0)


if __name__ == "__main__": main()
