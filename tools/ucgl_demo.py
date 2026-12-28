#!/usr/bin/env python3
"""Tekent driehoeken via de originele OpenGL-microcode V2000GL.UC in vemu en slaat het beeld op als PNG.
Gebruik: ucgl_demo.py pad/naar/V2000GL.UC uit.png [--vormen] [extra vemu-opties]
--vormen: tweede scène met lijnen, strips, waaiers, punten en dots.

Opdrachtformaat (afgeleid uit vu_dispatch_loop, zie SPEC_NOTES.md):
  - bits 15:8 = 0: lage byte = opdrachtnummer (tabel van 68), bits 31:16 = parameter (bij driehoeken het
    hoekpuntformaat). Hetzelfde woord nog eens = herhaling: alleen nieuwe hoekpunten.
  - bits 15:8 != 0: toestand schrijven. Bits 15:12 = handler (1 = Pixel Engine-register, 4 = textuur),
    bits 11:7 = schuif, bits 6:0 = registernummer; daarna de waarde.
Hoekpunten zijn IEEE-floats. Formaten: 1 XY, 2 KXY (r,g,b,x,y), 8 KXYZ (r,g,b,x,y,z), 9 KaXYZ (r,a,g,b,x,y,z),
11 KFXYZ (r,g,b,mist,x,y,z), 13 XYUVQ (x,y,u,v,q). Z loopt van 0 tot 65535; mist 255 = geen mist.
Registers: zie tabel 4 van de V2200-specificatie (SPEC_NOTES.md).
"""
import math, os, struct, subprocess, sys, tempfile
from PIL import Image

UC, OUT = sys.argv[1], sys.argv[2]
VORMEN = "--vormen" in sys.argv
EXTRA = [a for a in sys.argv[3:] if a != "--vormen"]
W, H, BASE, PITCH, TEX, TW, TH = 640, 480, 0x100000, 1280, 0x300000, 64, 64
ZBASE = 0x200000
STRIDE = 1 | (5 << 4)                          # 256 + 1024 = 1280 bytes (tabel 4.3b)
words = []
f = lambda x: struct.unpack(">I", struct.pack(">f", x))[0]
def spr(reg, val, sh=0): words.extend([0x1000 | (sh << 7) | reg, val])
def argb(c): return c

FMT_XY, FMT_KXY, FMT_KXYZ, FMT_KaXYZ, FMT_KFXYZ, FMT_XYUVQ, TRI = 1, 2, 8, 9, 11, 13, 24
def tri_flat(color, *pts):
    spr(19, color); words.append((FMT_XY << 16) | TRI)
    for x, y in pts: words.extend([f(x), f(y)])
def tri_gouraud(*pts):                         # (x, y, (r, g, b))
    words.append((FMT_KXY << 16) | TRI)
    for x, y, (r, g, b) in pts: words.extend([f(r), f(g), f(b), f(x), f(y)])
def tri_tex(*pts):                             # (x, y, u, v, q)
    words.append((FMT_XYUVQ << 16) | TRI)
    for x, y, u, v, q in pts: words.extend([f(x), f(y), f(u), f(v), f(q)])

def tri_z(*pts):                               # (x, y, z, (r, g, b))
    words.append((FMT_KXYZ << 16) | TRI)
    for x, y, z, (r, g, b) in pts: words.extend([f(r), f(g), f(b), f(x), f(y), f(z)])
def tri_az(alpha, *pts):
    words.append((FMT_KaXYZ << 16) | TRI)
    for x, y, z, (r, g, b) in pts: words.extend([f(r), f(alpha), f(g), f(b), f(x), f(y), f(z)])
def tri_fz(*pts):                              # (x, y, z, mist, (r, g, b))
    words.append((FMT_KFXYZ << 16) | TRI)
    for x, y, z, m, (r, g, b) in pts: words.extend([f(r), f(g), f(b), f(m), f(x), f(y), f(z)])
def clear(base, value):                        # opdracht 13: wissen met de Fill Engine (breedte in bytes)
    words.extend([13, base, PITCH, PITCH, H, value])

COPY, DITHER, FOG, BLEND = 0xC, 1 << 20, 1 << 21, (1 << 19) | (2 << 4) | (3 << 8)   # DstMode (tabel 4.4)
Z_LEQUAL, Z_WRITE = 3 << 12, 1 << 16
# beeldscherm: doelbasis, Z-basis, 565, regelbreedte van doel en Z
spr(4, BASE); spr(16, ZBASE); spr(6, 4); spr(3, STRIDE << 8 | STRIDE << 16); spr(5, COPY | DITHER)
spr(14, W); spr(15, H)                          # scissor: links/boven 0, rechts/onder exclusief
clear(ZBASE, 0xFFFFFFFF)
# textuur (handler 4): SrcBase, SrcStride (128 = veld1 4), maskers (h-1 | b-1), u-schaal, v-schaal (16.16)
words.extend([0x4000 | 0, TEX, 4 << 4, ((TH - 1) << 16) | (TW - 1), TW << 16, TH << 16])

# opdrachten: 16 lijn, 17 polylijn (eerst het aantal lijnstukken), 20 gladde lijn, 26/48 strip, 27/49 waaier,
# 52/53 lijnstrip (52 leest de eerste twee hoekpunten), 57 dot, 58 dotlijst (eerst het aantal), 59 punt (eerst de grootte). Lijnen kennen alleen formaten met Z.
FMT_KaFXYZUVQ = 24
def kxyz(x, y, c, z=0): return [f(v) for v in (*c, x, y, z)]
def kaxyz(x, y, c, a=255, z=0): return [f(v) for v in (c[0], a, c[1], c[2], x, y, z)]
def kxy(x, y, c): return [f(v) for v in (*c, x, y)]
def lijn(p, q): words.extend([(FMT_KXYZ << 16) | 16, *kxyz(*p), *kxyz(*q)])
def gladde_lijn(p, q): words.extend([(FMT_KaXYZ << 16) | 20, *kaxyz(*p), *kaxyz(*q)])
def regenboog(t): return tuple(int(127.5 + 127.5 * math.cos(2 * math.pi * (t - k / 3))) for k in range(3))

def scene_vormen():
    top, bot = (14, 18, 34), (34, 30, 60)
    tri_gouraud((0, 0, top), (W, 0, top), (0, H, bot)); tri_gouraud((W, 0, top), (W, H, bot), (0, H, bot))
    # linksboven: gewone lijnen (rdraw3) in 32 richtingen; midden: dezelfde lijnen glad (tri met alfa, blending)
    for k in range(32):
        a, c = 2 * math.pi * k / 32, regenboog(k / 32)
        dx, dy = math.cos(a), math.sin(a)
        lijn((110 + 20 * dx, 110 + 20 * dy, c), (110 + 90 * dx, 110 + 90 * dy, c))
    spr(5, COPY | BLEND)
    for k in range(32):
        a, c = 2 * math.pi * k / 32, regenboog(k / 32)
        dx, dy = math.cos(a), math.sin(a)
        gladde_lijn((320 + 20 * dx, 110 + 20 * dy, c), (320 + 90 * dx, 110 + 90 * dy, c))
    spr(5, COPY | DITHER)
    # rechtsboven: waaier (27, vervolg 49)
    rand = [(530 + 90 * math.cos(2 * math.pi * k / 24), 110 + 90 * math.sin(2 * math.pi * k / 24), regenboog(k / 24)) for k in range(25)]
    words.extend([(FMT_KXY << 16) | 27, *kxy(530, 110, (255, 255, 255)), *kxy(*rand[0]), *kxy(*rand[1])])
    for p in rand[2:]: words.extend([49, *kxy(*p)])
    # midden: golvend lint als strip (26, vervolg 48), met textuur en perspectief-formaat XYUVQ
    spr(1, 4 | (1 << 4))
    lint = []
    for k in range(33):
        x, y = 30 + k * 18, 270 + 22 * math.sin(k * 0.45)
        lint += [[f(v) for v in (x, y, k / 4, 0, 1)], [f(v) for v in (x, y + 50, k / 4, 1, 1)]]
    words.extend([(FMT_XYUVQ << 16) | 26, *lint[0], *lint[1], *lint[2]])
    for p in lint[3:]: words.extend([48, *p])
    # getextureerde lijnen (rdraw5 met Q), X- en Y-dominant
    for k in range(8):
        for p, q in (((30, 350 + k), (200, 370 + k)), ((215 + k, 350), (235 + k, 455))):
            words.append((FMT_KaFXYZUVQ << 16) | 16)
            for (x, y), u in ((p, 0), (q, 3)): words.extend(f(v) for v in (255, 255, 255, 255, 255, x, y, 0, u, k / 16, 1))
    spr(1, 0)
    # polylijn (17) en lijnstrip (52, vervolg 53)
    golf = lambda k, y0: (30 + k * 5, y0 + 20 * math.sin(k * 0.4), regenboog(k / 34))
    words.extend([(FMT_KXYZ << 16) | 17, 34])
    for k in range(35): words.extend(kxyz(*golf(k, 410)))
    words.extend([(FMT_KXYZ << 16) | 52, *kxyz(*golf(0, 445)), *kxyz(*golf(1, 445))])
    for k in range(2, 35): words.extend([(FMT_KXYZ << 16) | 53, *kxyz(*golf(k, 445))])
    # punten van 1 tot 12 pixels; daaronder dots en een dotlijst
    x = 270
    for g in range(1, 13):
        words.extend([(FMT_KXY << 16) | 59, f(g), *kxy(x, 370, regenboog(g / 12))]); x += 16 + g
    for k in range(40): words.extend([(FMT_KXY << 16) | 57, *kxy(270 + 8 * k, 400, (255, 255, 255))])
    words.extend([(FMT_KXY << 16) | 58, 160])
    for k in range(160): words.extend(kxy(270 + 2 * k, 435 + 20 * math.sin(k * 0.12), regenboog(k / 160)))

def scene_driehoeken():
    # achtergrond: verloop in twee gouraud-driehoeken
    top, bot = (18, 24, 48), (70, 40, 90)
    tri_gouraud((0, 0, top), (W, 0, top), (0, H, bot))
    tri_gouraud((W, 0, top), (W, H, bot), (0, H, bot))
    # vloer in perspectief: q = 1/w, u en v per hoekpunt; de microcode deelt per pixel
    def proj(x, z):                                 # wereld (x, y=-1, z) -> scherm
        sx = W / 2 + x * 300 / z; sy = 250 + 1.0 * 300 / z; return sx, sy, 1.0 / z
    fl = [(-4, 1.2), (4, 1.2), (4, 9), (-4, 9)]
    uv = [(0, 0), (4, 0), (4, 6), (0, 6)]
    P = [proj(x, z) + uvq for (x, z), uvq in zip(fl, uv)]
    def vt(i): sx, sy, q, u, v = P[i]; return (sx, sy, u, v, q)
    spr(1, 4 | (1 << 4))                            # SrcMode: 565, vervangen
    tri_tex(vt(0), vt(1), vt(2)); tri_tex(vt(0), vt(2), vt(3))
    spr(1, 0)                                       # textuur uit
    # kleurendriehoek en effen driehoeken
    tri_gouraud((320, 40, (255, 40, 40)), (470, 250, (40, 255, 60)), (170, 250, (50, 90, 255)))
    tri_flat(0xF2D27A, (40, 40), (130, 40), (40, 130))
    tri_flat(0x5AC8C8, (600, 40), (600, 140), (500, 40))

    # Z-buffer: twee driehoeken die door elkaar steken, de achterste het laatst getekend
    spr(5, COPY | DITHER | Z_LEQUAL | Z_WRITE)
    tri_z((200, 290, 10000, (255, 210, 60)), (200, 430, 10000, (255, 150, 30)), (420, 360, 50000, (255, 90, 20)))
    tri_z((420, 290, 10000, (60, 200, 255)), (420, 430, 10000, (40, 120, 255)), (200, 360, 50000, (20, 60, 200)))
    # mist: rechterpunt verdwijnt in de mistkleur
    spr(21, 0x9098A8); spr(5, COPY | DITHER | FOG | Z_LEQUAL | Z_WRITE)
    tri_fz((450, 300, 20000, 255, (60, 220, 90)), (450, 440, 20000, 255, (60, 220, 90)), (620, 370, 20000, 0, (60, 220, 90)))
    # half doorzichtig, Z-test aan maar zonder schrijven
    spr(5, COPY | DITHER | BLEND | Z_LEQUAL)
    tri_az(128, (40, 300, 5000, (255, 255, 255)), (330, 300, 5000, (255, 255, 255)), (185, 450, 5000, (255, 255, 255)))

(scene_vormen if VORMEN else scene_driehoeken)()

# textuur: schaakbord met rand, 565 big-endian
tex = bytearray()
for y in range(TH):
    for x in range(TW):
        c = (240, 236, 220) if ((x // 16) + (y // 16)) % 2 == 0 else (190, 60, 40)
        if x % 16 in (0, 15) or y % 16 in (0, 15): c = (40, 30, 30)
        v = ((c[0] >> 3) << 11) | ((c[1] >> 2) << 5) | (c[2] >> 3)
        tex += v.to_bytes(2, "big")

with tempfile.TemporaryDirectory() as d:
    cf, mf, tf = (os.path.join(d, n) for n in ("cmd.hex", "fb.raw", "tex.raw"))
    open(cf, "w").write("\n".join("%08x" % w for w in words)); open(tf, "wb").write(tex)
    vemu = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "vemu")
    out = subprocess.run([vemu, "--elf", UC, "--load", "%s@%d" % (tf, TEX), "--fifo-file", cf,
                          "--memdump", "%s@%d,%d" % (mf, BASE, W * H * 2)] + EXTRA,
                         capture_output=True, text=True).stdout
    print(out.strip()[-1500:])
    raw = open(mf, "rb").read()
img = Image.new("RGB", (W, H)); px = img.load()
for y in range(H):
    for x in range(W):
        v = raw[(y * W + x) * 2] << 8 | raw[(y * W + x) * 2 + 1]
        px[x, y] = ((v >> 11) << 3 | (v >> 13), ((v >> 5) & 63) << 2 | ((v >> 9) & 3), (v & 31) << 3 | ((v >> 2) & 7))
img.save(OUT)
print("opdrachtstroom: %d woorden -> %s" % (len(words), OUT))
