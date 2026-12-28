#!/usr/bin/env python3
"""Assembleert en draait alle testprogramma's en controleert de uitkomsten."""
import os, re, subprocess, sys, tempfile
H = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(H)
VEMU = os.path.join(R, "vemu")

def run(name, extra=(), start=True):
    subprocess.run([sys.executable, os.path.join(R, "tools", "vasm.py"), os.path.join(H, name + ".s"),
                    os.path.join(H, name)], check=True, stderr=subprocess.DEVNULL)
    args = [VEMU]
    if os.path.exists(os.path.join(H, name + ".ram.bin")):
        args += ["--load", os.path.join(H, name + ".ram.bin") + "@0"]
    if os.path.exists(os.path.join(H, name + ".rom.bin")):
        args += ["--rom", os.path.join(H, name + ".rom.bin")]
    if start:
        args += ["--start", "0x100"]
    out = subprocess.run(args + list(extra), capture_output=True, text=True).stdout
    regs = [int(x, 16) for x in re.search(r"registers %128..%143:\s*(.*)", out, re.S).group(1).split()[:16]]
    fifo = [int(x, 16) for x in re.search(r"uitvoer-FIFO \(\d+\):(.*)", out).group(1).split()]
    return out, regs, fifo

def s32(x): return x - (1 << 32) if x & 0x80000000 else x

checks = []
def check(name, cond, info=""):
    checks.append(cond); print(("OK  " if cond else "FOUT") + "  " + name + (("  (" + info + ")") if not cond else ""))

out, r, _ = run("fib");     check("fib(20) = 6765, delay slot in lus", r[0] == 6765 and "halt-oorzaak 0x1" in out, hex(r[0]))
out, r, _ = run("delay");   check("delay slot uitgevoerd, volgende overgeslagen", r[0] == 2, str(r[0]))
out, r, _ = run("mem")
check("big-endian: lb 0 = 0x11, lb 3 = 0x44", r[4] == 0x11 and r[5] == 0x44)
check("lh met geschaalde offset (adres 0x1002) = 0x3344", r[6] == 0x3344, hex(r[6]))
check("lw en sb (byte 0x1001 = 0xAB) -> 0x11AB3344", r[7] == 0x11223344 and r[9] == 0x11AB3344, hex(r[9]))
out, r, f = run("fifo", ["--fifo", "10,20,30"])
check("FIFO: 3 woorden in, +1 eruit", f == [0x11, 0x21, 0x31], str(f))
check("lege invoer-FIFO laat de RISC wachten", "wacht op invoer-FIFO" in out)
out, r, _ = run("vecseg")
check("addv paar (11, 22)", r[0] == 11 and r[1] == 22, str(r[:2]))
check("addvs paar (110, 120)", r[8] == 110 and r[9] == 120, str(r[8:10]))
check("indirect via Seg0=2: s0[3] = %163", r[10] == 0x77, hex(r[10]))
out, r, _ = run("fixmath")
check("mulsr16: 1.5 * 2.0 = 3.0", r[0] == 0x30000, hex(r[0]))
check("f2i(2.75 * 2^4) = 44", r[1] == 44, str(r[1]))
check("f2i(-2.5) = -3 (naar -oneindig)", s32(r[6]) == -3, str(s32(r[6])))
check("slt / sltu / max / asr", r[8] == 1 and r[9] == 0 and r[10] == 5 and s32(r[11]) == -2, str(r[8:12]))
tl = os.path.join(H, "tri.log")
out, r, _ = run("tri", ["--trilog", tl])
line = open(tl).read()
check("tri: één driehoek met XTop=10, YTop=5, XMid=40, YMid=30, YBot=60",
      "tri=1" in out and "XTop=10.0000" in line and "YTop=5.0000" in line and "XMid=40.0000" in line
      and "YMid=30.0000" in line and "YBot=60.0000" in line, line[:120])
out, r, _ = run("reset", start=False)
check("opstarten vanaf resetvector 0xFFFFFFF0 in de ROM", r[0] == 0x55 and "halt-oorzaak 0x8" in out, hex(r[0]))
out, r, _ = run("fill", ["--dump", "0x2000,4"])
mem = [int(x, 16) for x in re.search(r"geheugen:\s*(.*)", out, re.S).group(1).split()[:4]]
check("Fill Engine: fill schrijft 4 pixels, mblt alleen de 1-bits", mem == [0xF800F800, 0xF800F800, 0x07E00000, 0x07E00000], str([hex(m) for m in mem]))
out, r, _ = run("triflat", ["--dump", "0x4000,256"])
mem = [int(x, 16) for x in re.search(r"geheugen:\s*(.*)", out, re.S).group(1).split()[:256]]
def px(x, y):                                  # 565-pixel uit een rij van 128 bytes (32 woorden)
    w = mem[y * 32 + x // 2]; return (w >> 16) if x % 2 == 0 else (w & 0xFFFF)
G = 0x07E0
rows = [[px(x, y) == G for x in range(8)] for y in range(8)]
want = [[(y < 4 and 4 - y <= x < 4) or (y >= 4 and y - 4 <= x < 4) for x in range(8)] for y in range(8)]
check("tri: vlakke driehoek (4,0)-(0,4)-(4,8) vult precies 16 pixels volgens de rasterregel",
      rows == want and "pixels=16" in out, str(rows))
check("seedsr + 2 Newton-stappen: 1/3.0 = 0x5555 (seed binnen 1%)",
      r[1] == 0x5555 and abs(r[0] - 0x5555) < 0x5555 // 100, "%x %x" % (r[0], r[1]))
def dump(name, addr, words):
    out, _, _ = run(name, ["--dump", "0x%x,%d" % (addr, words)])
    return out, [int(x, 16) for x in re.search(r"geheugen:\s*(.*)", out, re.S).group(1).split()[:words]]
def h16(mem, base, x, y):                      # halfwoord op rij y (128 B), kolom x
    w = mem[base // 4 + y * 32 + x // 2]; return (w >> 16) if x % 2 == 0 else (w & 0xFFFF)
P = [(x, y) for y in range(8) for x in range(8)]
out, mem = dump("triz", 0x4000, 0x500)
col = {p: h16(mem, 0, *p) for p in P}; zb = {p: h16(mem, 0x1000, *p) for p in P}
inside = lambda x, y: want[y][x]
check("Z-buffer: kleiner-dan-test laat alleen de verdere pixels overschrijven",
      all(col[x, y] == ((0xF800 if x == 3 else 0x001F) if inside(x, y) else 0) for x, y in P), str(col))
check("Z-buffer: geschreven Z (110 bij de rand, daarna 115), derde driehoek afgewezen",
      all(zb[x, y] == ((110 if x == 3 else 115) if inside(x, y) else 0) for x, y in P) and "pixels=25 " in out, str(zb))
out, mem = dump("tripix", 0x4000, 0x400)
w32 = lambda base, x, y: mem[base // 4 + y * 32 + x]
check("blending: SrcAlpha / 1-SrcAlpha", all(w32(0, x, y) == (0x40902030 if inside(x, y) else 0) for x, y in P), hex(w32(0, 3, 3)))
check("mist: f*(S-F)+F met f = 64", all(w32(0x400, x, y) == (0xFF4000BF if inside(x, y) else 0) for x, y in P), hex(w32(0x400, 3, 3)))
D = [[0, 12, 3, 15], [7, 11, 4, 8], [13, 1, 14, 2], [10, 6, 9, 5]]
check("dithering: matrix uit tabel 4.8 naar 565",
      all(h16(mem, 0x800, x, y) == ((0x8C31 if D[y % 4][x % 4] >= 8 else 0x8430) if inside(x, y) else 0) for x, y in P))
check("textuur: basis, stride en maskers uit spr0/2/3, bitvelden spr48/49/58",
      all(h16(mem, 0xC00, x, y) == (0x1234 if inside(x, y) else 0) for x, y in P), hex(h16(mem, 0xC00, 3, 3)))
out, r, _ = run("spec", ["--fifo", "11223344,55667788"])
check("load/store-offset zonder teken: 200(reg) = +800 bytes", r[0] == 0x5A5A, hex(r[0]))
check("clip: nieuwe vlag in b2, oude schuiven naar links", r[1] == 0x14, hex(r[1]))
check("sort: driehoek zonder beeldregel zet vier clipvlaggen, anders vier nullen", r[2] == 0x3C and r[4] == 0, "%x %x" % (r[2], r[4]))
check("sort: Seg0/1/2 = klein, midden, groot; bij gelijke waarden S1 eerst", r[3] == 0x8CBD, hex(r[3]))
check("scale = plaats hoogste bit + 1, seed links uitgelijnd", r[5] == 4 and r[6] == 0x80000000, "%x %x" % (r[5], r[6]))
check("swfifo als vectorbron haalt één woord op", r[8] == 0x44332211 and r[9] == 0x11223344 and r[10] == 0x55667788, str([hex(x) for x in r[8:11]]))
check("Flag bit 31 volgt de invoer-FIFO", r[7] == 0x80000000 and r[11] == 0, "%x %x" % (r[7], r[11]))
pix = [0xBEEF if k == 5 else 0x1000 + k for k in range(80)]
ff = os.path.join(H, "fillfifo.log")
open(ff, "w").write("\n".join("%04x%04x" % (pix[k], pix[k + 1]) for k in range(0, 80, 2)))
out, r, _ = run("fillfifo", ["--fifo-file", ff, "--dump", "0x2000,72"])
mem = [int(x, 16) for x in re.search(r"geheugen:\s*(.*)", out, re.S).group(1).split()[:72]]
half = [(w >> s) & 0xFFFF for w in mem for s in (16, 0)]
check("cbltf: 40 woorden door een FIFO van 32, offset en chroma-key",
      half[:79] == [0 if p == 0xBEEF else p for p in pix[1:]] and half[79] == 0, str([hex(x) for x in half[:8]]))
check("cbrush8: 16 bpp met offset 3", half[128:136] == [4, 5, 6, 7, 8, 1, 2, 3], str(half[128:136]))
check("schrijfmasker a1", half[136:138] == [0xFF, 0xFF] and "halt-oorzaak 0xf" in out, str(half[136:138]))
out, r, _ = run("draw", ["--dump", "0x4000,1792"])
mem = [int(x, 16) for x in re.search(r"geheugen:\s*(.*)", out, re.S).group(1).split()[:1792]]
def plaat(base): return {p: c for p in P for c in [h16(mem, base, *p)] if c}
check("rdraw3: (X,Y) (Z,R) (G,B) uit tabel 2.9c, 6 pixels, kleur loopt mee",
      plaat(0) == {(1 + k, 2 + k // 2): ((40 * k) >> 3) << 11 | 0x7E0 for k in range(6)}, str(plaat(0)))
check("draw1: één pixel per keer, stopt bij Cnt = 0", plaat(0x400) == {(3, 1): 0x1F, (2, 3): 0x1F}, str(plaat(0x400)))
check("draw past D aan, rdraw niet", (r[12], r[13], r[14]) == (0x10000, 0x10000, 0x50000), str([hex(x) for x in r[12:15]]))
check("rdraw2 met Q: XShadow is Y bij pair1 = 15, XDir -1, U/Q", plaat(0x800) ==
      {(2, 5): 0x1111, (2, 4): 0x2222, (3, 3): 0x3333, (3, 2): 0x4444}, str({k: hex(c) for k, c in plaat(0x800).items()}))
check("tri als lijn", plaat(0xC00) == {(1 + y // 2, y): G for y in range(6)}, str(plaat(0xC00)))
check("tri als lijn met swapxy", plaat(0x1000) == {(y, 1 + y // 2): G for y in range(6)}, str(plaat(0x1000)))
check("tri als lijn, aflopend", plaat(0x1400) == {(1 + k // 2, 6 - k): G for k in range(6)}, str(plaat(0x1400)))
check("tri als span en dot", plaat(0x1800) == {**{(x, 3): G for x in range(2, 7)}, (5, 5): G}, str(plaat(0x1800)))
out, r, _ = run("pat", ["--dump", "0x4000,1280"])
mem = [int(x, 16) for x in re.search(r"geheugen:\s*(.*)", out, re.S).group(1).split()[:1280]]
B = 0x001F
check("patroon doorzichtig: PatOffset telt ook buiten de scissor", plaat(0) == {(x, 1): G for x in (3, 4, 5)}, str(plaat(0)))
check("patroon ondoorzichtig: PatOffset, lengte 4, loopt door over rijen", plaat(0x400) ==
      {**{(x, 1): c for x, c in enumerate([B, B, G, G, B, B])}, **{(x, 2): c for x, c in enumerate([G, G, B, B, G, G])}}, str(plaat(0x400)))
check("IPat vanaf een oneven byteadres", plaat(0x800) == {(0, 2): G, (2, 2): G}, str(plaat(0x800)))
check("patroon bij rdraw1", plaat(0xC00) == {(k, k): G for k in (0, 3, 6)}, str(plaat(0xC00)))
check("patroon bij tri, naar rechts en naar links", plaat(0x1000) ==
      {**{(x, 3): G if x == 2 else B for x in range(2, 7)}, **{(x, 5): G if x == 6 else B for x in range(2, 7)}}, str(plaat(0x1000)))
out, r, _ = run("chroma", ["--dump", "0x4000,1536"])
mem = [int(x, 16) for x in re.search(r"geheugen:\s*(.*)", out, re.S).group(1).split()[:1536]]
def rij(base): return [h16(mem, base, x, 0) for x in range(4)]
def hx(l): return " ".join("%04X" % x for x in l)
check("ChromaKey parallel: doel blijft staan", rij(0) == [0x1111, 0x5555, 0x2222, 0xF800], hx(rij(0)))
check("ChromaMask: alleen rood vergelijken", rij(0x400) == [0x1111, 0x5555, 0x2222, 0x5555], hx(rij(0x400)))
check("ChromaKey per pixel zonder TranspReject: zwart", rij(0x800) == [0x1111, 0, 0x2222, 0xF800], hx(rij(0x800)))
check("ChromaKey per pixel met TranspReject: doel blijft staan", rij(0xC00) == [0x1111, 0x5555, 0x2222, 0xF800], hx(rij(0xC00)))
check("ChromaBlackYUV: (128, 16, 128)", rij(0x1000)[1] == 0x8090, hx(rij(0x1000)))
check("tri schaalt 2x2 naar 4x4 met ChromaKey", plaat(0x1400) ==
      {(x, y): c for y in range(4) for x in range(4) for c in [[[0x1111, 0], [0x3333, 0x4444]][y // 2][x // 2]] if c}, str(plaat(0x1400)))
out, r, _ = run("yuv", ["--dump", "0x4000,1280"])
mem = [int(x, 16) for x in re.search(r"geheugen:\s*(.*)", out, re.S).group(1).split()[:1280]]
def naar_rgb(y, cr, cb, contrast=41, zwart=16):   # formules uit 4.15
    sy = (contrast + 256) * (y - zwart) + 128
    o = [(sy + 407 * (cr - 128)) // 255, (sy - 207 * (cr - 128) - 100 * (cb - 128)) // 255, (sy + 515 * (cb - 128)) // 255]
    o = [min(255, max(0, q)) for q in o]
    return 0xFF000000 | o[0] << 16 | o[1] << 8 | o[2]
check("YUV2RGB: wit en zwart", mem[0:2] == [0xFFFFFFFF, 0xFF000000], str([hex(x) for x in mem[0:2]]))
check("YUV2RGB uit 4:2:2, even U = Y0 en oneven U = Y1", mem[2:4] == [naar_rgb(0x51, 0xF0, 0x5A), naar_rgb(0x29, 0xF0, 0x5A)], str([hex(x) for x in mem[2:4]]))
check("4:2:2 met SrcBGR: Cb voor Cr", mem[258] == naar_rgb(0x51, 0x5A, 0xF0), hex(mem[258]))
check("565 met SrcBGR", mem[512] == 0xFF0000FF, hex(mem[512]))
check("DstBGR: rood in 565 en 332", mem[768] >> 16 == 0x001F and mem[1024] >> 24 == 0x07, hex(mem[768]) + " " + hex(mem[1024]))
out, r, _ = run("rest", ["--dump", "0x4000,768"])
mem = [int(x, 16) for x in re.search(r"geheugen:\s*(.*)", out, re.S).group(1).split()[:768]]
check("PMask bij rdrawp, en PMask 0 schrijft niets", rij(0) == [0xAFAF, 0xAFAF, 0xA0A0, 0], hx(rij(0)))
check("PickValid en PickHit in Flag", [x >> 16 & 3 for x in r[:4]] == [1, 1, 3, 0], str([hex(x) for x in r[:4]]))
check("tri mono: R en dG/dx gelden voor alle drie", mem[256:261] == [0xFF000000 | 0x101010 * k for k in range(1, 5)] + [0], str([hex(x) for x in mem[256:261]]))
check("tri: begin uit spr FGColor, a16 zonder schaduw telt niet", mem[512:517] == [0xFF010203 + 0x101010 * k for k in range(4)] + [0], str([hex(x) for x in mem[512:517]]))
out, r, _ = run("stepv")
check("step v met S2 even en S1 oneven zet V; step r laat V staan", r[:2] == [0, 7 << 16], hx(r[:2]))

# Eigen microcode: snelle inlaadroute in een nagebootst kader
sys.path.insert(0, os.path.join(R, "tools"))
import struct, uc_patch, vasm
bron = open(os.path.join(H, "snelblt_kader.s")).read() + open(os.path.join(R, "microcode", "snelblt.s")).read()
beeld = bytearray(0x5000)
for a, w in vasm.assemble(bron)[0].items(): beeld[a:a + 4] = struct.pack(">I", w)
open(os.path.join(H, "snelblt.ram.bin"), "wb").write(beeld)
def snel(x=2, y=1, b=3, h=2, mode=0xC, pmask=0xFFFFFFFF, sx=32, sy=32, pat=0, src=0x10, ingang=0x1DC4, woorden=None):
    n = (b * 2 + 3) // 4; px = [0x11112222 + 0x11111111 * k for k in range(n * h)]
    ws = [mode, pmask, sx, sy, pat, src, ingang, (n if woorden is None else woorden) << 16, x << 16, y << 16, b << 16 | h] + px
    out = subprocess.run([VEMU, "--load", os.path.join(H, "snelblt.ram.bin") + "@0", "--start", "0x100", "--fifo",
                          ",".join("%x" % (w & 0xFFFFFFFF) for w in ws), "--dump", "0x4000,96"], capture_output=True, text=True).stdout
    f = [int(v, 16) for v in re.search(r"uitvoer-FIFO \(\d+\):(.*)", out).group(1).split()]
    r = [int(v, 16) for v in re.search(r"registers %128..%143:\s*(.*)", out, re.S).group(1).split()[:4]]
    m = b"".join(struct.pack(">I", int(v, 16)) for v in re.search(r"geheugen:\s*(.*)", out, re.S).group(1).split()[:96])
    return f, r, struct.unpack(">192H", m)
for naam, ingang in (("ColorSourceBlt", 0x1DC4), ("DDColorSourceBlt", 0x1DAC)):
    f, r, m = snel(ingang=ingang)
    goed = {34: 0x1111, 35: 0x2222, 36: 0x2222, 66: 0x3333, 67: 0x4444, 68: 0x4444}
    check("snelblt: %s zet alleen de juiste pixels" % naam, f == [0xFA57] and {i: v for i, v in enumerate(m) if v} == goed, str(f))
    check("snelblt: %s bewaart a0, a1 en a3" % naam, r[:2] == [0x11, 0x22] and r[3] == 0x33, hx(r))
check("snelblt: precies tegen de scissor aan blijft snel", snel(sx=2 << 16 | 5, sy=1 << 16 | 3)[0] == [0xFA57])
terug = dict(ROP=dict(mode=6), PMask=dict(pmask=0xFFFFFFFE), patroon=dict(pat=0x10000), chromakey=dict(src=0x810), links=dict(sx=3 << 16 | 32),
             rechts=dict(sx=4), boven=dict(sy=2 << 16 | 32), onder=dict(sy=2), negatief=dict(x=-1), opvulling=dict(woorden=3),
             leeg=dict(b=0), nul_rijen=dict(h=0), breed=dict(b=1985, h=1, x=0, sx=2048, woorden=993),
             buiten_vlak=dict(x=2046, sx=4095))
for naam, kw in terug.items():
    f = snel(**kw)[0]
    check("snelblt: terugval bij " + naam, f == [0x510, kw.get("b", 3) << 16, kw.get("h", 2)], hx(f))

# Eigen microcode: gladde lijnen. De verwachting komt uit de formule: alfa (255-f)*A en f*A op twee buurpixels.
bron = open(os.path.join(H, "snellijn_kader.s")).read() + open(os.path.join(R, "microcode", "snellijn.s")).read()
beeld = bytearray(0x12800)
for a, w in vasm.assemble(bron)[0].items(): beeld[a:a + 4] = struct.pack(">I", w)
open(os.path.join(H, "snellijn.ram.bin"), "wb").write(beeld)
for naam, ingang in (("XYZ", 0x84B4), ("KXYZ", 0x86EC), ("KaXYZ", 0x8CDC), ("KFXYZ", 0x94E0), ("KaFXYZ", 0x9CF0), ("KaFXYZUVQ", 0xA51C)):
    for soort, q0, x0, dx, dy in (("Y", 0x10000, 0x35A7C, 0x9C31, 1), ("X", 0x10020, 0x8FF00, -0x7123, -1)):
        y0, n, goed = 9 if dy < 0 else 2, 5, {}
        out = subprocess.run([VEMU, "--load", os.path.join(H, "snellijn.ram.bin") + "@0", "--start", "0x100", "--fifo",
            ",".join("%x" % (w & 0xFFFFFFFF) for w in (ingang, x0, y0 << 16, dx, dy << 16, n << 16, q0)), "--dump", "0x4000,256"],
            capture_output=True, text=True).stdout
        m = [int(v, 16) for v in re.search(r"geheugen:\s*(.*)", out, re.S).group(1).split()[:256]]
        r = [int(v, 16) for v in re.search(r"registers %128..%143:\s*(.*)", out, re.S).group(1).split()[:16]]
        for k in range(n):
            x, y, kl = x0 + k * dx, y0 + k * dy, k if naam != "XYZ" else 0
            b = x >> 8 & 255; alfa = [255 - b, b]
            if "a" in naam: alfa = [((v << 16) * (128 << 16) >> 24) >> 16 for v in alfa]
            for i in (0, 1):
                px, py = ((x >> 16) + i, y) if soort == "Y" else (y, (x >> 16) + i)
                goed[py * 16 + px] = alfa[i] << 24 | (10 + 2 * kl) << 16 | (20 + 3 * kl) << 8 | (30 + 4 * kl)
        eind = [(x0 + n * dx) & 0xFFFFFFFF, (y0 + n * dy) << 16]
        check("snellijn: %s, %s-dominant" % (naam, soort), {i: v for i, v in enumerate(m) if v} == goed and r[12:14] == eind and "tri=%d " % n in out, hx(r[12:14]))

# uc_plan: zelfgemaakte willekeurige blokken moeten na het plannen dezelfde registers opleveren, maar korter zijn.
import random, uc_plan
def draai(blok):
    kop = ["        .org 0x100", "        li seg, #0x0543"]                 # s0-s2 = %176, %192, %208
    kop += ["        lui %%%d, #%d\n        add  %%%d, %%%d, #%d" % (r, r * 37 % 251, r, r, r) for r in range(128, 252)]
    b = {a: w for a, w in vasm.assemble("\n".join(kop))[0].items()}
    a = max(b) + 4
    # vemu toont alleen %128-%143: vat daarin alle registers samen als h = 3h + register, en sluit af met halt
    som = [w for q in range(144, 252) for h in [128 + q % 16] for w in (0x08000003 | h << 16 | h << 8, 0, 0x10000000 | h << 16 | h << 8 | q)]
    for w in blok + som + [0x6D000022]: b[a] = w; a += 4
    ram = bytearray(a)
    for x, w in b.items(): ram[x:x + 4] = struct.pack(">I", w)
    f = os.path.join(H, "plan.ram.bin"); open(f, "wb").write(ram)
    out = subprocess.run([VEMU, "--load", f + "@0", "--start", "0x100"], capture_output=True, text=True).stdout
    return re.search(r"registers %128.*", out, re.S).group(0)
def blok(r):
    g, ws = lambda: r.choice([r.randrange(176, 250), r.randrange(64, 112)]), []
    for _ in range(40):
        op = r.choice([0x10, 0x11, 0x14, 0x1A, 0x1B, 0x20, 0x21, 0x2A, 0x33, 0x3B, 0x42, 0x52])
        d = r.randrange(176, 250); v = -2 if op >= 0x20 and op < 0x40 else -1
        ws.append(op << 24 | (d & v) << 16 | (g() & v) << 8 | (10 if op == 0x42 else g() & (v if op < 0x30 else -1)))
        ws += [0] * {0x1A: 1, 0x1B: 1, 0x2A: 1, 0x3B: 1, 0x42: 2}.get(op, 0)   # ruime, dus zeker geldige wachtplekken
    return ws + [0x10000000 | (128 + 2 * k) << 16 | r.randrange(176, 250) << 8 for k in range(12)]
goed, korter = True, 0
for zaad in range(12):
    oud = blok(random.Random(zaad)); nieuw = uc_plan.plan(oud, 60)
    goed &= draai(oud) == draai(nieuw) and not uc_plan.fouten(oud) and not uc_plan.fouten(nieuw) and oud[0] == nieuw[0]
    goed &= sorted(filter(None, oud)) == sorted(filter(None, nieuw)) and uc_plan.staart(nieuw) <= uc_plan.staart(oud)
    korter += len(nieuw) < len(oud)
check("uc_plan: zelfde registers, wachtregels gehaald, korter", goed and korter == 12, "%s %d" % (goed, korter))
paar = [0x1AB0B1B2, 0x10B4B0B3]                                                 # mulsr16 en meteen de gebruiker
check("uc_plan: ziet een te korte wachttijd", uc_plan.fouten(paar) == [(0, 1)] and uc_plan.cycli(paar) == 3)
check("uc_plan: tekenvolgorde drawctl, spr, schaduwregister",
      set(uc_plan.randen([0x7628000B, 0x4F00111F, 0x1080B000])) == {(0, 1), (0, 2), (1, 2)})
try: uc_plan.plan([0x72B00080]); fout = False                                   # lw
except ValueError: fout = True
check("uc_plan: weigert een instructie die hij niet kent", fout)

elf = bytearray(b"\x7fELF\x01\x02" + bytes(78)) + bytes(16)
elf[28:32] = struct.pack(">I", 52); elf[42:46] = struct.pack(">HH", 32, 1)
elf[52:84] = struct.pack(">8I", 1, 84, 0x1000, 0x1000, 16, 16, 7, 4)
uit = uc_patch.patch(bytes(elf), {0x1004: 0xDEADBEEF})
check("uc_patch: woord op de juiste plaats", uit == bytes(elf[:88]) + b"\xde\xad\xbe\xef" + bytes(elf[92:]))
try: uc_patch.patch(bytes(elf), {0x1010: 1}); fout = False
except ValueError: fout = True
check("uc_patch: weigert een adres buiten het bestand", fout)

import waterproef                                                               # microcode/water.s: eigen berekening per pixel
for blok_ in (0, 1, 2):
    ram, ff, lucht, water = waterproef.maak(40 + blok_, blok_)
    f = os.path.join(H, "water"); open(f + ".ram.bin", "wb").write(ram)
    subprocess.run([os.path.join(R, "vemu"), "--load", f + ".ram.bin@0", "--start", "0x100", "--strict", "--fifo", ",".join("%x" % x for x in ff),
                    "--memdump", "%s.uit.bin@0x40000,153600" % f], stdout=subprocess.DEVNULL, check=True)
    uit = struct.unpack(">76800H", open(f + ".uit.bin", "rb").read()); os.remove(f + ".uit.bin")
    check("water: lucht gekopieerd en elke waterpixel juist, %d pixel(s) per berekening" % (1 << blok_),
          list(uit[:38400]) == lucht and list(uit[38400:]) == [p for rij in water for p in rij])

import tnlproef                                                                 # microcode/tnl.s: transform en lighting
for zaad in (1, 2, 3):
    ram, ff, wil, tri = tnlproef.maak(zaad)
    f = os.path.join(H, "tnl"); open(f + ".ram.bin", "wb").write(ram); uit = []
    for a_, n_ in ((tnlproef.UIT, 32 * len(wil)), (tnlproef.DOEL, 153600)):
        subprocess.run([VEMU, "--load", f + ".ram.bin@0", "--start", "0x100", "--strict", "--fifo", ",".join("%x" % x for x in ff),
                        "--memdump", "%s.uit.bin@%#x,%d" % (f, a_, n_)], stdout=subprocess.DEVNULL, check=True)
        uit.append(open(f + ".uit.bin", "rb").read())
    os.remove(f + ".uit.bin"); pt = tnlproef.lees_punten(uit[0])
    af = [max(abs(p[k] - q[k]) for p, q in zip(pt, wil)) for k in range(6)]
    check("tnl: hoekpunten zoals met kommagetallen (plaats, Z, kleur), zaad %d" % zaad, all(q * 16 % 1 == 0 for p in pt for q in p[:2]) and max(af[:2]) < .07 and af[2] < 1.5 and max(af[3:]) < .5, str(af))
    goed, fout, leeg = tnlproef.controleer(pt, tri, struct.unpack(">76800H", uit[1]))
    check("tnl: juiste driehoek vooraan met de juiste kleur, achterkanten weg, zaad %d" % zaad, fout == 0 and goed > 400 and leeg > 500, "%d %d %d" % (goed, fout, leeg))

import landschapproef                                                           # microcode/landschap.s: terrein met textuur en spiegelbeeld
for zaad in (1, 2, 3, 4):
    ram, ff, cam = landschapproef.maak(zaad); f = os.path.join(H, "landschap"); open(f + ".ram.bin", "wb").write(ram); uit = []
    open(f + ".hex", "w").write("\n".join("%08x" % x for x in ff))
    for a_, n_ in ((landschapproef.PUNTEN, 40 * cam["n"] ** 2), (landschapproef.DOEL, 153600)):
        subprocess.run([VEMU, "--load", f + ".ram.bin@0", "--start", "0x100", "--strict", "--fifo-file", f + ".hex",
                        "--memdump", "%s.uit.bin@%#x,%d" % (f, a_, n_)], stdout=subprocess.DEVNULL, check=True)
        uit.append(open(f + ".uit.bin", "rb").read())
    for q in (".uit.bin", ".ram.bin", ".hex"): os.remove(f + q)
    a_, b_ = landschapproef.lees_punten(uit[0], cam["n"]), landschapproef.punten(cam)
    af = max(abs(p[k] - q[k]) for p, q in zip(a_, b_) if q[4] > 1.5 for k in range(4))
    check("landschap: hoekpunten en spiegelbeeld zoals met kommagetallen, zaad %d" % zaad, af < .1 and all(p[5] == (q[5] == 0) for p, q in zip(a_, b_)), "%.3f" % af)
    goed, fout, leeg, sp = landschapproef.controleer(cam, struct.unpack(">76800H", uit[1]))
    check("landschap: juiste stuk textuur vooraan, water blijft open, zaad %d" % zaad, fout == 0 and goed > 400 and leeg > 500 and sp > 10, "%d %d %d %d" % (goed, fout, leeg, sp))
def landschap_uit(ram, ff, a_, n_):
    f = os.path.join(H, "landschap"); open(f + ".ram.bin", "wb").write(ram); open(f + ".hex", "w").write("\n".join("%08x" % x for x in ff))
    subprocess.run([VEMU, "--load", f + ".ram.bin@0", "--start", "0x100", "--strict", "--fifo-file", f + ".hex", "--memdump", "%s.uit.bin@%#x,%d" % (f, a_, n_)], stdout=subprocess.DEVNULL, check=True)
    uit = open(f + ".uit.bin", "rb").read(); [os.remove(f + q) for q in (".uit.bin", ".ram.bin", ".hex")]; return uit


for zaad in (3, 4):
    ram, ff, cam = landschapproef.maak(zaad, belicht=True); n_, af = landschapproef.controleer_licht(cam, struct.unpack(">76800H", landschap_uit(ram, ff, landschapproef.DOEL, 153600)))
    check("landschap: kleur volgt het licht op de hoekpunten, zaad %d" % zaad, n_ > 100 and af < 1.5, "%d %.2f" % (n_, af))
for zaad in (4, 5, 6, 7):
    ram, ff, wil = landschapproef.maaklicht(zaad); q = struct.unpack(">8192i", landschap_uit(ram, ff, 0xD0000, 0x8000))
    af = max(abs(q[128 * j + i + d] / 65536 - wil[j][i]) for j in range(64) for i in range(64) for d in (0, 64)); donker = sum(v == 0 for r_ in wil for v in r_)
    check("landschap: zonlicht en slagschaduw zoals met kommagetallen, zaad %d" % zaad, af < .002 and 100 < donker < 4000, "%.4f %d" % (af, donker))
# --mem: boven 4 MB bestaat er alleen geheugen als daarom gevraagd is
with tempfile.TemporaryDirectory() as d:
    open(d + "/in", "wb").write(b"Verite!!"); mem = {}
    for mb in (4, 16):
        subprocess.run([VEMU, "--mem", str(mb), "--load", d + "/in@0x900000", "--memdump", d + "/uit@0x900000,8"], stdout=subprocess.DEVNULL); mem[mb] = open(d + "/uit", "rb").read()
    check("--mem", mem[16] == b"Verite!!" and mem[4] != b"Verite!!", mem)
print("%d/%d geslaagd" % (sum(checks), len(checks)))
sys.exit(0 if all(checks) else 1)
