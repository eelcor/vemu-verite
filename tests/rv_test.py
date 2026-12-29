#!/usr/bin/env python3
"""Toetst de RISC-V op de 1768 (pc/rv_brug.sv, pc/pc_rv.sv, tools/rv1768.py) zonder driverbestanden en zonder Quake.

rv_test.py                              de brug met willekeurig verkeer bij vier klokverhoudingen (Icarus), en het telprogramma riscv/tel.s in vemu
rv_test.py --maak MAP                   schrijft proef.blok en q.hex voor de testbank van het hele bord
rv_test.py --bord MAP                   bekijkt wat die testbank achterliet (uit.txt, beeld, pcm)
rv_test.py --maak2 MAP, --bord2 MAP     hetzelfde voor riscv/proef_v2.c: Voodoo 2 en Vérité samen (testbank met ZSST=, zonder +pcm=)
De testbank: pc/bouw_rv.sh VexiiRiscv.v UIT, en dan in MAP: UIT/tb_1768rv +blok=proef.blok +ms=100 +q=q.hex +vuit=beeld +pcm=pcm > uit.txt"""
import os, re, shutil, struct, subprocess, sys, tempfile
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path[:0] = [R + "/tools", R + "/riscv"]; fouten = 0


def ok(naam, goed, uitleg=""):
    global fouten; fouten += not goed; print(("OK    " if goed else "FOUT  ") + naam + ("" if goed else "  " + str(uitleg)[-600:]))


def brug(d):
    if not shutil.which("iverilog"): print("OVERGESLAGEN: iverilog ontbreekt"); return
    p = []
    for hp in ("2.1", "3.3", "4.17", "7"):
        subprocess.run(["iverilog", "-g2012", "-Ptb_rv_brug.PK=" + hp, "-o", d + "/b" + hp, *(R + "/pc/" + f for f in ("tb_rv_brug.sv", "rv_brug.sv", "voodoo_host.sv"))], check=True)
        p.append((hp, subprocess.Popen(["vvp", "-n", d + "/b" + hp], stdout=subprocess.PIPE, text=True)))
    for hp, x in p: u = x.communicate()[0]; ok("brug bij een kern op %.0f MHz: %s" % (500 / float(hp), u.split("\n")[0]), ": 0 fouten" in u and "FOUT" not in u and "VAST" not in u, u)


def tel(d):
    import rv1768
    open(d + "/uc", "wb").write(rv1768.tel_uc()); w = [5, 8, 7, 6, 8, 6, 1, 6, 8, 6]; open(d + "/f", "w").write("\n".join("%x" % x for x in w))
    u = subprocess.run([R + "/vemu", "--elf", d + "/uc", "--fifo-file", d + "/f"], capture_output=True, text=True).stdout; m = re.search(r"uitvoer-FIFO \(\d+\):(.*)", u)
    ok("tel.s geeft de som na elk paar 8, 6", m and [int(x, 16) for x in m[1].split()] == [40, 61], u)


def schrijf(d, blokken):
    import mjpeg
    with open(d + "/proef.blok", "wb") as f:
        for a, b in blokken: b += bytes(-len(b) % 64); f.write(struct.pack(">II", a, len(b)) + b)
    open(d + "/q.hex", "w").write("".join("%08x\n" % w for w in mjpeg.kwant_opdrachten(mjpeg.kwant(80))))


def maak(d):
    import rv1768; schrijf(d, rv1768.proef())


def maak2(d):
    import rv1768; schrijf(d, rv1768.proef2())


def bord2(d):
    import io, mjpeg
    from PIL import Image
    u = open(d + "/uit.txt").read(); ok("proefprogramma met Voodoo 2 en Vérité: vier onderdelen goed", "ALLES GOED, 0 fouten\nKLAAR" in u and "klaar 1, uitgangscode 0" in u and "FOUT" not in u, u)
    b = open(d + "/beeld", "rb").read(); kop, s = b.split(b"\n", 1); br, h, n = map(int, kop.split()); im = Image.open(io.BytesIO(mjpeg.jpeg(s[:n], br, h, mjpeg.kwant(80)))).convert("RGB"); im.save(d + "/beeld.png")
    ok("beeld van %dx%d van de Voodoo via de encoder" % (br, h), (br, h) == (512, 384) and max(m for _, m in im.getextrema()) > 150)


def bord(d):
    import io, mjpeg
    from dos1768 import proefkleur
    from PIL import Image
    u = open(d + "/uit.txt").read(); ok("proefprogramma: tien onderdelen goed", "ALLES GOED, 0 fouten\nKLAAR" in u and "klaar 1, uitgangscode 0" in u and "FOUT" not in u and u.count("OK    ") >= 10, u)
    w = open(d + "/pcm", "rb").read(); ok("honderd regels geluid in de ring", "geluid: 100 regels, tot en met 100" in u and struct.unpack("<1600I", w[:6400]) == tuple(i * 0x10001 for i in range(1600)))
    b = open(d + "/beeld", "rb").read(); kop, s = b.split(b"\n", 1); br, h, n = map(int, kop.split()); im = Image.open(io.BytesIO(mjpeg.jpeg(s[:n], br, h, mjpeg.kwant(80)))).convert("RGB")
    e = sum((a - c) ** 2 for y in range(h) for x in range(br) for a, c in zip(im.getpixel((x, y)), proefkleur(x, y))) / (3 * br * h); ok("beeld van %dx%d uit het geheugen van de Vérité, gemiddelde fout %.1f van 255" % (br, h, e ** .5), (br, h) == (320, 200) and e < 100, e)


if len(sys.argv) > 2: {"--maak": maak, "--bord": bord, "--maak2": maak2, "--bord2": bord2}[sys.argv[1]](sys.argv[2])
else:
    with tempfile.TemporaryDirectory() as d: brug(d); tel(d)
print("%d fouten" % fouten); sys.exit(fouten > 0)
