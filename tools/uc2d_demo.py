#!/usr/bin/env python3
"""Stuurt 2D-opdrachten door de originele V20002D.UC-microcode in vemu en slaat de framebuffer op als PNG.
Gebruik: uc2d_demo.py pad/naar/V20002D.UC uit.png [--patronen | --schalen | --video | --mpeg]
         --patronen = tweede scène: arcering, stippellijnen en 1-bit bitmaps via het patroonregister
         --schalen  = derde scène: plaatje inladen, StretchBlt, ChromaKey en bilineair schalen
         --video    = vierde scène: YUV 4:2:2 naar RGB, met schalen en ChromaKey
         --mpeg     = vijfde scène: YUV 4:2:0 laden, bewegingscompensatie per blok en tonen met Blt420

Gebruikte opdrachten (nummer uit de dispatch-tabel, argumenten afgeleid uit de disassembly):
  0x20 Setup         (b<<16|h), (bytes_per_pixel<<19 | DstFmt), valt door in SetScreenInfo:
                     framebufferbasis, regelbreedte in bytes, Stride-registerveld
  0x02 Spr1          parameter = Pixel Engine-register, daarna de waarde
  0x01 FillRectSolid (x<<16|y), (b<<16|h)                     - kleur in FGColor (spr19)
  0x29 FillRectSolidRop parameter = ROP (Windows R2-code - 1), kleur, (x<<16|y), (b<<16|h)
  0x0C ScreenBlt     DstMode, bron (x<<16|y), (b<<16|h), doel (x<<16|y)
  0x04 LoadMonoBrush parameter = penseel; 8 rijen van 8 bits in twee woorden, rij 0 in de hoogste byte
  0x03 MonoPatBlt    (x<<16|y), (b<<16|h), oorsprong (x<<16|y), (penseel<<16 | ondoorzichtig); kleuren in spr19 en spr20
  0x07 ColorSourceBlt (woorden per rij<<16 | DstMode), doel, (b<<16|h), pixels (linker pixel in de hoogste bits)
  0x17 StretchBlt    parameter = DstMode; clip (t<<16|l), (o<<16|r); ongebruikt; doel, bronmaat, doelmaat;
                     SrcBase (al op het bronhoekpunt), DstBase, Stride
  0x25 DDBlt         DstMode, bron, (b<<16|h), doel, SrcBase, DstBase, Stride, SrcMode
  0x2D DDBltCk       ChromaColor, ChromaMask, daarna als DDBlt; SrcMode met bit 11
  0x2E DDScaleCk     ChromaColor, ChromaMask, (doel x<<16 | bron x), (doel y<<16 | bron y), bronmaat, doelmaat, dU, dV,
                     SrcBase, DstBase, Stride, SrcMode, DstMode; doorzichtig vraagt TranspReject (DstMode bit 25)
  0x4E DDColorSourceBlt (woorden per rij<<16 | DstMode), DstBase, Stride, daarna als ColorSourceBlt
  0x2B DDYUV2RGB     als DDScale(Ck) zonder ChromaColor en ChromaMask; DstMode met YUV2RGB (bit 18), SrcFmt 0xD
  0x2C DDYUV2RGBCk   ChromaColor, ChromaMask, daarna als DDYUV2RGB
  0x38 Download420   adres, breedte, hoogte, pitch; per beeldregel de Y-bytes en dan een halve kleurregel (om en om Cr, Cb)
  0x4D MPEGMotion420 doel, bron 1, bron 2, hulpbuffer, ScissorX, ScissorY (= hoogte), pitch, Stride (beeld), Stride (halfbeeld),
                     5 ongebruikt; per blok: vlaggen (1 halfbeeld, 2 bron 1, 4 bron 2, 8 restbeeld in doel optellen), doel, bron 1,
                     [bron 2] als (y<<16|x) in halve pixels; afsluiten met 255
  0x4C Blt420        (doel x<<16 | bron x), (doel y<<16 | bron y), bronmaat, doelmaat, SrcBase, DstBase, DstStride, vlakhoogte,
                     pitch, hulpbuffer, (stride hulpbuffer<<8 | SrcStride), DstFmt, vlaggen, ongebruikt, contrast, zwart
  0x0D BeginScanMonoBrush parameter = ondoorzichtig; (clip<<16 | DstMode), voorgrond, [achtergrond]
  0x10 ScanlineMonoBrush parameter = penseel; oorsprong, (y<<16 | aantal), per stuk (links<<16 | rechts)
  0x12 EndScan       parameter = clip herstellen
  0x15 PolylinePattern parameter = aantal punten; (clip<<16 | DstMode), (stijl<<16 | ondoorzichtig), voorgrond,
                     [achtergrond], punten (x<<16|y). Stijl 0-4 = PS_SOLID, DASH, DOT, DASHDOT, DASHDOTDOT
  0x16 MonoSourceBlt parameter = ondoorzichtig; (clip<<16 | DstMode), doel, (b<<16|h), voorgrond, [achtergrond], bitmap
  0x23 DrawGlyphs    parameter = aantal opake rechthoeken; clip (t<<16|l), (o<<16|r);
                     vlag 1 + tekstkleur; per teken (b<<16|h), (x<<16|y), bitmaprijen; afsluiten met 0
"""
import os, subprocess, sys, tempfile
from PIL import Image, ImageDraw, ImageFont

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
UC, OUT = ARGS[0], ARGS[1]
W, H, BASE, PITCH = 640, 480, 0x100000, 1280
STRIDE_FIELD = (1 << 8) | (5 << 12)        # 1280 = 256 + 1024 [S] tabel 4.3b
cmds = []
def cmd(nr, param=0, *args): cmds.extend([(param << 16) | nr, *args])
def rgb565(c): return ((c >> 19) & 31) << 11 | ((c >> 10) & 63) << 5 | ((c >> 3) & 31)

cmd(0x20, 0, (W << 16) | H, (2 << 19) | 4, BASE, PITCH, STRIDE_FIELD)
cmd(0x02, 5, 0xC)                           # DstMode: ALUMode 12 = kopiëren
def rep(c): return rgb565(c) * 0x10001        # kleur herhaald over 32 bits [S] 4.9 en tabel 2.11b
def rect(x, y, w, h, c): cmd(0x02, 19, rep(c)); cmd(0x01, 0, (x << 16) | y, (w << 16) | h)
def blit(sx, sy, w, h, dx, dy): cmd(0x0C, 0, 0xC, (sx << 16) | sy, (w << 16) | h, (dx << 16) | dy)
def rop_rect(rop, x, y, w, h, c): cmd(0x29, rop, rep(c), (x << 16) | y, (w << 16) | h); cmd(0x02, 5, 0xC)

def font(size, bold):
    """DejaVu Sans Mono (Linux) of Menlo (macOS)."""
    for path, idx in (("/usr/share/fonts/truetype/dejavu/DejaVuSansMono%s.ttf" % ("-Bold" if bold else ""), 0),
                      ("/System/Library/Fonts/Menlo.ttc", int(bold))):
        if os.path.exists(path): return ImageFont.truetype(path, size, index=idx)
    sys.exit("geen geschikt lettertype gevonden")
def glyphs(text, x, y, color, size, gw, gh, bold=False):
    """Tekens als 1-bit bitmaps via DrawGlyphs."""
    f = font(size, bold)
    cmd(0x23, 0, (0 << 16) | 0, (H << 16) | W)           # geen opake rechthoeken, clip = hele scherm
    cmds.extend([1, rep(color)])                      # tekstkleur volgt
    for i, ch in enumerate(text):
        im = Image.new("1", (gw, gh), 0)
        ImageDraw.Draw(im).text((0, 0), ch, font=f, fill=1)
        rows = [sum(im.getpixel((c, r)) << (gw - 1 - c) for c in range(gw)) for r in range(gh)]
        cmds.extend([(gw << 16) | gh, ((x + i * gw) << 16) | y])
        per = 4 if gw <= 8 else 2                        # rijen per FIFO-woord
        for k in range(0, gh, per):
            grp = rows[k:k + per] + [0] * (per - len(rows[k:k + per]))
            if gw <= 8: bts = bytes(grp)
            else: bts = b"".join(r.to_bytes(2, "big") for r in grp)
            cmds.append(int.from_bytes(bts, "little"))   # zoals een x86-host het dword schrijft
    cmds.append(0)                                       # geen tekens meer

def scene_basis():
    rect(0, 0, W, H, 0x101820)
    glyphs("Rendition Verite V2200", 64, 18, 0xF2D27A, 22, 16, 26, bold=True)
    glyphs("2D-microcode V20002D.UC, uitgevoerd door vemu", 64, 50, 0x9AA8B8, 13, 8, 15)
    rect(64, 84, 240, 40, 0xAE1C28); rect(64, 124, 240, 40, 0xFFFFFF); rect(64, 164, 240, 40, 0x21468B)
    blit(64, 84, 240, 120, 336, 84)                          # vlag kopiëren met ScreenBlt
    for k in range(8):                                       # strepen, daarna overlappend 40 px naar rechts schuiven
        rect(64 + k * 20, 236, 10, 60, [0xE8B84A, 0x5AC85A, 0x4AA8E8, 0xC85AC8][k % 4])
    blit(64, 236, 220, 60, 104, 236)                         # bron en doel overlappen: richting rechts-naar-links
    rop_rect(6, 336, 60, 240, 170, 0x7F7F7F)                 # XOR over de gekopieerde vlag (R2_XORPEN = 7 -> 6)
    glyphs("FillRectSolid  ScreenBlt  ROP-XOR  DrawGlyphs", 64, 330, 0xE0E6EC, 13, 8, 15)

    glyphs("Gekopieerd, overlappend verschoven, XOR, tekst:", 64, 400, 0x9AA8B8, 13, 8, 15)
    glyphs("alles door de originele Rendition-code.", 64, 418, 0x9AA8B8, 13, 8, 15)

def scene_patronen():
    rect(0, 0, W, H, 0x101820)
    glyphs("Patronen", 40, 14, 0xF2D27A, 22, 16, 26, bold=True)
    pens = [[0, 0, 0, 0, 255, 0, 0, 0], [8] * 8, [128 >> k for k in range(8)], [1 << k for k in range(8)],
            [8, 8, 8, 8, 255, 8, 8, 8], [(128 >> k) | (1 << k) for k in range(8)], [0xAA, 0x55] * 4]
    for k, b in enumerate(pens):                         # zes GDI-arceringen en 50% grijs
        cmd(0x04, k, int.from_bytes(bytes(b[:4]), "big"), int.from_bytes(bytes(b[4:]), "big"))
        x = 40 + k * 82
        rect(x, 60, 68, 122, 0x21468B)
        cmd(0x02, 19, rep(0xFFFFFF)); cmd(0x02, 20, rep(0xAE1C28))
        for y, opaak in ((66, 0), (124, 1)):             # boven doorzichtig, onder met achtergrondkleur
            cmd(0x03, 0, ((x + 6) << 16) | y, (56 << 16) | 52, (x << 16) | y, (k << 16) | opaak)
    for stijl in range(5):                               # stippellijnen: horizontaal, schuin, polylijn
        y, c = 206 + stijl * 16, rep([0xE0E6EC, 0xE8B84A, 0x5AC85A, 0x4AA8E8, 0xC85AC8][stijl])
        cmd(0x15, 2, 0xC, stijl << 16, c, (40 << 16) | y, (240 << 16) | y)
        cmd(0x15, 2, 0xC, (stijl << 16) | 1, c, rep(0x404850), (260 << 16) | y, (400 << 16) | (y + 24))
        pts = [(430 + k * 34, y + (24 if k & 1 else 0)) for k in range(6)]
        cmd(0x15, 6, 0xC, stijl << 16, c, *[(px << 16) | py for px, py in pts])
    for n, (cx, pen, opaak) in enumerate(((110, 5, 0), (250, 6, 1))):   # ellipsen per beeldregel met een penseel
        cmd(0x0D, opaak, 0xC, rep(0xF2D27A), *([rep(0x21468B)] if opaak else []))
        for y in range(330, 450):
            h = int(65 * (1 - ((y - 389.5) / 60) ** 2) ** 0.5)
            if h: cmd(0x10, pen, 0, (y << 16) | 1, ((cx - h) << 16) | (cx + h))
        cmd(0x12, 0)
    for x, y, w, h, opaak, size in ((340, 330, 32, 32, 0, 28), (390, 330, 32, 32, 1, 28), (340, 380, 232, 60, 1, 40)):
        im = Image.new("1", (w, h), 0)                   # 1-bit bitmap: tot 32 breed via tri, breder via rdrawp
        ImageDraw.Draw(im).text((4, 0), "V2200 1b" if w > 32 else "V", font=font(size, True), fill=1)
        bits = []
        for r in range(h):
            row = sum(int(im.getpixel((c, r)) > 0) << (w - 1 - c) for c in range(w)) << (-w % 32)
            bits += [row >> k & 0xFFFFFFFF for k in range((w + 31) // 32 * 32 - 32, -1, -32)]
        cmd(0x16, opaak, 0xC, (x << 16) | y, (w << 16) | h, rep(0x5AC85A), *([rep(0x303840)] if opaak else []), *bits)
    glyphs("MonoPatBlt  PolylinePattern  ScanlineMonoBrush  MonoSourceBlt", 40, 458, 0x9AA8B8, 13, 8, 15)

def scene_schalen():
    rect(0, 0, W, H, 0x101820)
    glyphs("Schalen en ChromaKey", 40, 14, 0xF2D27A, 22, 16, 26, bold=True)
    n, sleutel, stride, sx, sy = 48, 0xFF00FF, STRIDE_FIELD | 1 | (5 << 4), 40, 70
    im = Image.new("RGB", (n, n), (255, 0, 255)); d = ImageDraw.Draw(im)       # magenta = doorzichtig
    d.ellipse((2, 2, 45, 45), fill=(240, 190, 60), outline=(90, 50, 10), width=2)
    d.ellipse((13, 14, 19, 22), fill=(40, 30, 20)); d.ellipse((28, 14, 34, 22), fill=(40, 30, 20))
    d.arc((12, 14, 35, 37), 20, 160, fill=(170, 30, 40), width=3)
    px = [rgb565(r << 16 | g << 8 | b) for r, g, b in (im.getpixel((x, y)) for y in range(n) for x in range(n))]
    cmd(0x07, 0, (n // 2 << 16) | 0xC, (sx << 16) | sy, (n << 16) | n, *[px[k] << 16 | px[k + 1] for k in range(0, n * n, 2)])
    for x, y, w, h in ((110, 70, 144, 144), (276, 70, 24, 24), (322, 70, 200, 60), (322, 146, 100, 68)):
        cmd(0x17, 0xC, 0, (H << 16) | W, 0, (x << 16) | y, (n << 16) | n, (w << 16) | h, BASE + sy * PITCH + sx * 2, BASE, stride)
    for y in range(6):                                   # geblokte achtergrond
        for x in range(18): rect(40 + x * 31, 250 + y * 31, 31, 31, 0x21468B if (x + y) & 1 else 0x3A6EA5)
    bron = (sx << 16) | sy
    cmd(0x25, 0, 0xC, bron, (n << 16) | n, (60 << 16) | 318, BASE, BASE, stride, 0x10)
    cmd(0x2D, 0, rep(sleutel), 0xFFFFFFFF, 0xC, bron, (n << 16) | n, (126 << 16) | 318, BASE, BASE, stride, 0x810)
    for x, mode in ((200, 0x810), (400, 0x890)):         # rechts bilineair; bron op 0, dan klemt de rand
        cmd(0x2E, 0, rep(sleutel), 0xFFFFFFFF, x << 16, 254 << 16, (n << 16) | n, (176 << 16) | 176,
            n * 65536 // 176, n * 65536 // 176, BASE + sy * PITCH + sx * 2, BASE, stride, mode, 0x0200000C)
    glyphs("bron   StretchBlt", 40, 222, 0x9AA8B8, 13, 8, 15)
    glyphs("DDBlt   DDBltCk  DDScaleCk                DDScaleCk bilineair", 60, 446, 0x9AA8B8, 13, 8, 15)

def yuv(c):                                          # BT.601, Y 16..235
    R, G, B = c; kl = lambda q: max(0, min(255, int(q + 0.5)))
    return kl(16 + 0.257 * R + 0.504 * G + 0.098 * B), kl(128 + 0.439 * R - 0.368 * G - 0.071 * B), kl(128 - 0.148 * R - 0.291 * G + 0.439 * B)

def scene_mpeg():
    rect(0, 0, W, H, 0x101820)
    glyphs("MPEG: beweging per blok", 40, 14, 0xF2D27A, 22, 16, 26, bold=True)
    n, m, pitch = 160, 96, 256
    def beeld(bx):
        im = Image.new("RGB", (n, m)); d = ImageDraw.Draw(im)
        for x in range(n): d.line((x, 0, x, m), fill=(30 + x, 80, 200 - x))
        for x in range(0, n, 20): d.line((x, 0, x, m), fill=(230, 230, 230))
        d.ellipse((bx, 24, bx + 47, 71), fill=(240, 190, 60), outline=(40, 30, 20), width=3)
        return im
    def vlakken(im):
        p = [[yuv(im.getpixel((x, y))) for x in range(n)] for y in range(m)]
        ys = [bytes(q[0] for q in rij) for rij in p]
        c = [[bytes((p[y][x][k] + p[y][x + 1][k] + p[y + 1][x][k] + p[y + 1][x + 1][k] + 2) // 4 for x in range(0, n, 2))
              for y in range(0, m, 2)] for k in (1, 2)]
        return ys, c[0], c[1]
    def download(adres, v):
        ws = []
        for y in range(m):
            rij = v[0][y] + v[1 + (y & 1)][y // 2]
            ws += [int.from_bytes(rij[k:k + 4], "big") for k in range(0, len(rij), 4)]
        cmd(0x38, 0, adres, n, m, pitch, *ws)
    def beweeg(doel, blokken):
        cmd(0x4D, 0, doel, R1, R2, TMP, n, m, pitch, 0x0101, 0x0202, 0, 0, 0, 0, 0)
        for vlag, x, y, *bronnen in blokken: cmds.extend([vlag, *[(b << 16) | a for a, b in ((2 * x, 2 * y), *bronnen)]])
        cmds.append(255)
    def toon(bron, x, y, w=n, h=m):
        cmd(0x4C, 0, x << 16, y << 16, (n << 16) | m, (w << 16) | h, bron, BASE, STRIDE_FIELD, m, pitch, TMP, 0x0201, 4, 0, 0, 41, 16)
    R1, R2, P, B, E, TMP = (0x1A0000 + 0x10000 * k for k in range(6))
    download(R1, vlakken(beeld(20))); download(R2, vlakken(beeld(90)))
    mbs = [(x, y) for y in range(0, m, 16) for x in range(0, n, 16)]
    schuif = lambda x, y: (2 * x + (25 if x < n - 16 else 0), 2 * y)          # 12,5 pixel naar links
    beweeg(P, [(2, x, y, schuif(x, y)) for x, y in mbs])
    beweeg(B, [(6, x, y, (2 * x, 2 * y), (2 * x, 2 * y)) for x, y in mbs])    # gemiddelde van beide
    rest = Image.new("L", (n, m), 128); ImageDraw.Draw(rest).text((30, 34), "V2200", font=font(32, True), fill=218)
    grijs = [bytes([128] * (n // 2))] * (m // 2)
    download(E, ([bytes(rest.getpixel((x, y)) for x in range(n)) for y in range(m)], grijs, grijs))
    beweeg(E, [(10, x, y, (2 * x, 2 * y)) for x, y in mbs])                   # bron 1 plus restbeeld (verschoven met 128)
    for bron, x, y in ((R1, 40, 60), (R2, 230, 60), (P, 420, 60), (B, 40, 190), (E, 40, 320)): toon(bron, x, y)
    toon(E, 230, 190, 350, 210)
    for t, x, y in (("bron 1", 40, 160), ("bron 2", 230, 160), ("bron 1, 12,5 px verschoven", 420, 160), ("gemiddelde", 40, 290),
                    ("bron 1 + restbeeld", 40, 420), ("geschaald met Blt420", 230, 404)): glyphs(t, x, y, 0x9AA8B8, 13, 8, 15)

def scene_video():
    rect(0, 0, W, H, 0x101820)
    glyphs("YUV-video naar RGB", 40, 14, 0xF2D27A, 22, 16, 26, bold=True)
    n, m, stride = 160, 100, STRIDE_FIELD | 1 | (5 << 4)
    im = Image.new("RGB", (n, m)); d = ImageDraw.Draw(im)
    for k, c in enumerate(((255, 255, 255), (255, 255, 0), (0, 255, 255), (0, 255, 0), (255, 0, 255), (255, 0, 0), (0, 0, 255), (0, 0, 0))):
        d.rectangle((k * 20, 0, k * 20 + 19, 49), fill=c)
    for x in range(n):                                   # grijsverloop en kleurverloop
        d.line((x, 50, x, 69), fill=(x * 255 // 159,) * 3)
        d.line((x, 70, x, 99), fill=(x * 255 // 159, 90, 255 - x * 255 // 159))
    d.ellipse((60, 30, 100, 70), fill=(240, 190, 60), outline=(40, 30, 20), width=3)
    def laad(im, adres, bgr=0):                          # naar geheugen buiten beeld: Y0 Cr Y1 Cb (of Y0 Cb Y1 Cr)
        ws = []
        for y in range(m):
            for x in range(0, n, 2):
                a, b = yuv(im.getpixel((x, y))), yuv(im.getpixel((x + 1, y)))
                c1, c0 = (a[1] + b[1]) // 2, (a[2] + b[2]) // 2
                if bgr: c1, c0 = c0, c1
                ws.append(a[0] << 24 | c1 << 16 | b[0] << 8 | c0)
        cmd(0x4E, 0, (n // 2 << 16) | 0xC, adres, stride, 0, (n << 16) | m, *ws)
    A, B, C = 0x1A0000, 0x1A0000 + 200 * 2, 0x1A0000 + 400 * 2
    laad(im, A); laad(im, B, 1)
    blauw = Image.new("RGB", (n, m), (0, 0, 255)); ImageDraw.Draw(blauw).ellipse((40, 10, 120, 90), fill=(230, 120, 60))
    ImageDraw.Draw(blauw).text((58, 34), "V2x", font=font(24, True), fill=(255, 255, 255)); laad(blauw, C)
    def toon(bron, x, y, w, h, mode, ck=()):
        cmd(0x2C if ck else 0x2B, 0, *ck, x << 16, y << 16, (n << 16) | m, (w << 16) | h, n * 65536 // w, m * 65536 // h,
            bron, BASE, stride, mode, 0x0004000C | (0x02000000 if ck else 0))
    cmd(0x25, 0, 0xC, 0, (n << 16) | m, (40 << 16) | 60, A, BASE, stride, 0x10)    # rauwe YUV als 565 gekopieerd
    toon(A, 220, 60, n, m, 0x1D); toon(B, 400, 60, n, m, 0x201D)
    toon(A, 40, 200, 320, 200, 0x9D)                     # tweemaal zo groot, bilineair
    for y in range(8):
        for x in range(9): rect(380 + x * 25, 200 + y * 25, 25, 25, 0x3A4450 if (x + y) & 1 else 0x5A6878)
    y, cr, cb = yuv((0, 0, 255))
    toon(C, 380, 215, 225, 170, 0x81D, (y << 24 | cr << 16 | y << 8 | cb, 0xFFFFFFFF))
    glyphs("rauwe YUV              DDYUV2RGB              Cb en Cr omgewisseld", 40, 166, 0x9AA8B8, 13, 8, 15)
    glyphs("2x vergroot, bilineair", 40, 408, 0x9AA8B8, 13, 8, 15); glyphs("blauw doorzichtig", 380, 408, 0x9AA8B8, 13, 8, 15)

(scene_mpeg if "--mpeg" in sys.argv else scene_video if "--video" in sys.argv else scene_patronen if "--patronen" in sys.argv else scene_schalen if "--schalen" in sys.argv else scene_basis)()

with tempfile.TemporaryDirectory() as d:
    cf, mf = os.path.join(d, "cmd.hex"), os.path.join(d, "fb.raw")
    open(cf, "w").write("\n".join("%08x" % c for c in cmds))
    vemu = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "vemu")
    out = subprocess.run([vemu, "--elf", UC, "--fifo-file", cf, "--memdump", "%s@%d,%d" % (mf, BASE, W * H * 2)],
                         capture_output=True, text=True).stdout
    print(out.strip())
    raw = open(mf, "rb").read()
img = Image.new("RGB", (W, H)); px = img.load()
for y in range(H):
    for x in range(W):
        v = raw[(y * W + x) * 2] << 8 | raw[(y * W + x) * 2 + 1]     # big-endian 565
        px[x, y] = ((v >> 11) << 3 | (v >> 13), ((v >> 5) & 63) << 2 | ((v >> 9) & 3), (v & 31) << 3 | ((v >> 2) & 7))
img.save(OUT)
print("opdrachtstroom: %d woorden -> %s" % (len(cmds), OUT))
