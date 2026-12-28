#!/usr/bin/env python3
"""Draait het bordontwerp voor de Catapult 1768 in Icarus: programma laden, opdrachten sturen en geheugen teruglezen, alles via JTAG; vergelijkt met vemu."""
import os, random, re, struct, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path[:0] = [os.path.join(R, "tools"), os.path.join(R, "tests")]
import rtl_cmp, mjpeg, jpeg_test

BRON = [b for b in rtl_cmp.BRON if not b.endswith(("tb_risc.sv", "sdram.sv", "sdram_model.sv"))] + [os.path.join(R, "fpga1768", f) for f in ("jtag_brug.sv", "jpeg_tab.sv", "jpeg_enc.sv", "verite_1768.sv", "tb_1768.sv")]
# De pariteitsteller loopt hier op doordat regels voor het eerst uit nooit beschreven geheugen komen; tests/ddr4_test.py toetst de pariteit zelf.
DDR = "ddr4" in sys.argv[1:]                                  # hetzelfde met het tussengeheugen en een model van de DDR4-regelaar
if DDR: BRON = ["-DDDR4"] + BRON + [os.path.join(R, "fpga1768", f) for f in ("ddr4_mem.sv", "emif_model.sv")]


def proef(zaad, sim, nf=7):
    """Vult met opdrachten uit de FIFO vlakken in het geheugen, leest terug, en telt de opdrachten op in een geheugenwoord."""
    r = random.Random(zaad); w = []
    def zet(q, v): return [0x77000000 | q << 16 | v >> 16, 0x76000000 | 251 << 16 | v & 0xFFFF, 0x15000000 | q << 16 | q << 8 | 251]
    w += zet(128, 4) + zet(129, 0xFFFFFFFF) + zet(200, 0) + zet(230, 0x1000)
    for k in range(nf):                                       # kleur uit de FIFO, vulling van een paar pixels, som bijhouden
        w += zet(176, 0x1100 + 0x40 * k + 4 * r.randrange(4)) + zet(177, r.randrange(1, 24)) + [0x10820021, 0x10C8C882, 0xE8000000 | 190 << 16 | 176 << 8 | 178]
    w += [0x7A000000 | 200 << 8 | 230, 0, 0, 0x6D000000 | zaad]
    ram = bytearray(0x100) + struct.pack(">%dI" % len(w), *w); ram += bytes(0x1000 - len(ram)) + r.randbytes(0xA00)
    fifo = [r.getrandbits(32) for _ in range(nf)]
    with tempfile.TemporaryDirectory() as d:
        p = lambda x: os.path.join(d, x)
        open(p("r.bin"), "wb").write(ram); open(p("f.hex"), "w").write("\n".join("%08x" % x for x in fifo) + "\n")
        open(p("r.hex"), "w").write("\n".join(ram[k:k + 8].hex() for k in range(0, len(ram), 8)) + "\n")
        t = subprocess.run([os.path.join(R, "vemu"), "--load", p("r.bin") + "@0", "--start", "0x100", "--fifo-file", p("f.hex"), "--memdump", p("m.bin") + "@0x1000,0xA00"], capture_output=True, text=True).stdout
        u = subprocess.run(["vvp", "-N", sim, "+ram=" + p("r.hex"), "+n=%d" % (len(ram) // 8), "+fifo=" + p("f.hex"), "+nf=%d" % nf, "+van=1000", "+m=320", "+uit=" + p("u.hex")],
                           capture_output=True, text=True, timeout=300).stdout
        ref, rtl = open(p("m.bin"), "rb").read(), bytes.fromhex(open(p("u.hex")).read()) if "x" not in open(p("u.hex")).read() else b"X"
    anders = ram[0x1000:] != ref
    goed = ref == rtl and re.search(r"leds .0.1111..", u) is not None and anders and "naam 5652543131373638" in u and (not DDR or re.search(r"ddr ....(?!0000)....0{7}1", u) and re.search(r"kanaal2 48 van 48 goed, stand ....(?!0000)....0{7}1", u)) and "halt 0000%02x" % zaad in u and int(re.search(r"na (\d+) instr", t).group(1)) in [int(re.search(r"instructies (\d+)", u).group(1)) + k for k in (-1, 0, 1)]
    return goed, "bord 1768, zaad %d%s" % (zaad, "" if goed else ": %s | %s | geheugen %s, veranderd %s" % (t[:200], u, ref == rtl, anders))


def jpegproef(sim):
    """Een beeldje van 32x32 via JTAG laden, op het bord comprimeren, de stroom teruglezen en met libjpeg lezen."""
    px = jpeg_test.beeld("golf", 32, 32, random.Random(9)); q = mjpeg.kwant(75)
    ram = bytes(0x100) + struct.pack(">I", 0x6D000005) + bytes(0xFC) + b"".join(v.to_bytes(2, "big") for rij in px for v in rij)
    with tempfile.TemporaryDirectory() as d:
        p = lambda x: os.path.join(d, x)
        open(p("r"), "w").write("\n".join(ram[k:k + 8].hex() for k in range(0, len(ram), 8)) + "\n")
        open(p("q"), "w").write("\n".join("%08x" % x for x in mjpeg.kwant_opdrachten(q) + [64 << 16 | 2 << 8 | 2]) + "\n")
        u = subprocess.run(["vvp", "-N", sim, "+ram=" + p("r"), "+n=%d" % (len(ram) // 8), "+van=200", "+q=" + p("q"), "+uit=" + p("u")], capture_output=True, text=True, timeout=300).stdout
        m = re.search(r"jpeg (\d+) vol 0", u)
        if not m: return False, "bord 1768, jpeg: " + u
        data = mjpeg.jpeg(bytes.fromhex(open(p("u")).read())[:int(m[1])], 32, 32, q)
    im = jpeg_test.Image.open(jpeg_test.io.BytesIO(data)); im.load(); a = jpeg_test.psnr(jpeg_test.rgb(px), im)
    return a > 25 and re.search(r"leds .1.....1.", u) is not None, "bord 1768, jpeg via JTAG: %d bytes, %.1f dB" % (len(data), a)


def bouw(doel):
    subprocess.run(["iverilog", "-g2012", "-s", "tb_1768", "-o", doel] + BRON, check=True, stderr=subprocess.DEVNULL); return doel


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as d:
        sim = bouw(os.path.join(d, "bord"))
        with ThreadPoolExecutor(4) as e: j = e.submit(jpegproef, sim); u = list(e.map(lambda q: proef(q[0], sim, q[1]), ((1, 7), (2, 8), (3, 34)))) + [j.result()]
    for g, t in u: print("OK   " if g else "FOUT ", t + (" (ddr4)" if DDR else ""))
    sys.exit(not all(g for g, _ in u))
