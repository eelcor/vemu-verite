#!/usr/bin/env python3
"""rtl_cmp - draait een programma in vemu en in de RTL (Icarus Verilog) en vergelijkt alles wat elke instructie doet.

Gebruik: python3 tools/rtl_cmp.py [--ram f.bin] [--rom f.bin] [--elf f.UC] [--start adres] [--fifo f.hex]
                                  [--traag procent] [--zaad n] [--max n] [--eerlijk]
                                  [--geheugen 0|1|2] [--icache]
Vergeleken worden, elk in volgorde: uitgevoerde instructies (P), registers (R), geheugenbytes van de kern (B), van de
Fill Engine (V) en van alle draws en tri (W), uitvoer-FIFO (O), opdrachten voor de engines (E), aan het eind de speciale registers (Z) en de eindstand van
elke geschreven geheugenbyte.
Met --eerlijk meldt Flag PixelBusy zoals op de chip. Wachtlussen lopen dan langer dan in vemu, dus P, R en Z vervallen.
--geheugen: 0 = antwoord na één cyclus (of later met --traag), 1 = blok-RAM, 2 = SDRAM; --icache: instructiecache aan, ook met ICacheOff.
"""
import argparse, os, re, shutil, struct, subprocess, sys, tempfile
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BRON = [os.path.join(R, "rtl", f) for f in ("vrt_delen.sv", "risc_core.sv", "geheugen.sv", "sdram.sv", "sdram_model.sv", "fill_engine.sv", "driehoek.sv", "kleurpijp.sv", "pixel_engine.sv", "verite_chip.sv", "tb_risc.sv")]


def bouw(doel=None):
    """Compileert de testbank en geeft de naam van het simulatiebestand."""
    doel = doel or os.path.join(R, "rtl", "tb_risc.vvp")
    if not os.path.exists(doel) or os.path.getmtime(doel) < max(map(os.path.getmtime, BRON)):
        tijdelijk = "%s.%d" % (doel, os.getpid())
        subprocess.run(["iverilog", "-g2012", "-Wall", "-Wno-timescale", "-s", "tb_risc", "-o", tijdelijk] + BRON, check=True)
        os.replace(tijdelijk, doel)
    return doel


def hex64(pad, stukken):
    """stukken = {adres: bytes}; schrijft alleen de gebruikte 64-bits woorden."""
    w = {}
    for a, b in stukken.items():
        for k, x in enumerate(b):
            w.setdefault((a + k) >> 3, bytearray(8))[(a + k) & 7] = x
    with open(pad, "w") as f:
        vorig = None
        for i in sorted(w):
            if vorig is None or i != vorig + 1:
                f.write("@%x\n" % i)
            f.write(w[i].hex() + "\n"); vorig = i
        if not w:
            f.write("@0 0\n")


def elf(pad):
    b = open(pad, "rb").read()
    entry, phoff = struct.unpack(">II", b[24:32])
    st = {}
    for k in range(struct.unpack(">H", b[44:46])[0]):
        typ, off, va, _, n, *_ = struct.unpack(">8I", b[phoff + 32 * k:phoff + 32 * k + 32])
        if typ == 1:
            st[va] = b[off:off + n]
    return st, entry


def vergelijk(ram=None, rom=None, uc=None, start=None, fifo=(), traag=0, zaad=1, maxi=10000000, sim=None, uitleg=None, eerlijk=False, geheugen=0, icache=False, zonder="", tijd=600, leeg=False):
    """Geeft (gelijk, tekst). ram = bytes vanaf adres 0. zonder = soorten logregels waarvan alleen de eindstand telt. leeg = de host leest de uitvoer-FIFO meteen leeg."""
    sim = sim or bouw()
    d = tempfile.mkdtemp(prefix="rtlcmp")
    p = lambda n: os.path.join(d, n)
    try:
        cmd, mem = [os.path.join(R, "vemu"), "--commit", p("c.log"), "--max", str(maxi)], {}
        if uc:
            mem, e = elf(uc); cmd += ["--elf", uc]
            start = e if start is None else start
        if ram is not None:
            open(p("ram.bin"), "wb").write(ram); cmd += ["--load", p("ram.bin") + "@0"]; mem = {**mem, 0: ram}
        romb = open(rom, "rb").read() if rom else b""
        if rom:
            cmd += ["--rom", rom]
        if start is not None:
            cmd += ["--start", hex(start)]
        fifo = list(fifo)
        open(p("stroom.hex"), "w").write("\n".join("%08x" % x for x in fifo) + "\n")
        if fifo:
            cmd += ["--fifo-file", p("stroom.hex")]
        if leeg:
            cmd += ["--uitvoer", p("uit.hex")]
        subprocess.run(cmd, stdout=subprocess.DEVNULL, check=True)
        hex64(p("mem.hex"), mem); hex64(p("rom.hex"), {0: romb or b"\xff" * 8})
        def lees(naam):
            """Logregels per soort, en per adres de laatste schrijfactie."""
            st, eind = {}, {}
            for l in open(naam):
                st.setdefault(l[0], []).append(l.rstrip())
                if l[0] in "BVWD":
                    eind[l[2:10]] = l[11:13]
            return st, eind
        ref, eind = lees(p("c.log"))
        n = len(ref.get("P", []))
        # Droogt de stroom op tijdens mbltfo/mbltf/cbltf, dan staat vemu stil. De RTL zou doorrekenen tot hij zelf de FIFO nodig
        # heeft; laat hem dan na hetzelfde aantal instructies stoppen. De Fill Engine schrijft per 8 bytes en blijft dus iets achter.
        droog = n > 0 and ref["P"][-1][11:13] in ("e7", "eb", "ef")
        grens = 50 * n + 100000 if eerlijk and n < maxi else n if n >= maxi or droog else n + 100    # een fout in de RTL mag niet eindeloos lopen
        out = subprocess.run(["vvp", "-N", sim, "+dir=" + d, "+traag=%d" % traag, "+zaad=%d" % zaad, "+stroom=%d" % len(fifo),
                              "+eerlijk=%d" % eerlijk, "+geheugen=%d" % geheugen, "+icache=%d" % icache, "+leeg=%d" % leeg]
                             + (["+start=%x" % start] if start is not None else []) + ["+max=%d" % grens],
                             capture_output=True, text=True, timeout=tijd)
        rtl, eind2 = lees(p("rtl.log"))
        fout = []
        for k in "BVWDOE" if eerlijk else "PRBVWDOEZ":
            if k in zonder: continue
            a, b = ref.get(k, []), rtl.get(k, [])
            if droog and k == "V" and 0 < len(a) - len(b) < 8:
                a = a[:len(b)]
            if droog and eerlijk and k != "V":                    # de RTL rekent door na de laatste instructie van vemu
                b = b[:len(a)]
            if a != b:
                i = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
                fout.append("%s nr %d van %d/%d: vemu %s | rtl %s" % (k, i, len(a), len(b), a[i:i + 2], b[i:i + 2]))
                if k == "P":
                    fout.append("   daarvoor: %s" % a[max(0, i - 6):i])
        if not droog:
            slecht = sorted(x for x in set(eind) | set(eind2) if eind.get(x) != eind2.get(x))
            if slecht:
                fout.append("eindstand: %d bytes anders, eerste %s: vemu %s | rtl %s" % (len(slecht), slecht[0], eind.get(slecht[0]), eind2.get(slecht[0])))
        m = re.search(r"klaar:.*", out.stdout)
        tekst = (m.group(0) if m else out.stdout[-500:] + out.stderr[-500:])
        if geheugen == 2 and "SDRAM: 0 fouten" not in out.stdout:
            fout.append("SDRAM-tijden: " + " / ".join(re.findall(r"SDRAM.*", out.stdout)[:4]))
        if "geheugen: 0 woorden" not in out.stdout:
            fout.append("echt geheugen wijkt af van het logboek: " + " / ".join(re.findall(r"geheugen: .*", out.stdout)))
        return not fout and bool(m), tekst + "".join("\n  " + x for x in fout)
    finally:
        if uitleg:
            shutil.copytree(d, uitleg, dirs_exist_ok=True)
        shutil.rmtree(d)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for o in ("ram", "rom", "elf", "fifo", "bewaar"):
        ap.add_argument("--" + o)
    ap.add_argument("--start", type=lambda x: int(x, 0))
    for o, v in (("traag", 0), ("zaad", 1), ("max", 10000000), ("geheugen", 0)):
        ap.add_argument("--" + o, type=int, default=v)
    ap.add_argument("--eerlijk", action="store_true")
    ap.add_argument("--icache", action="store_true")
    a = ap.parse_args()
    goed, t = vergelijk(open(a.ram, "rb").read() if a.ram else None, a.rom, a.elf, a.start,
                        [int(x, 16) for x in open(a.fifo).read().split()] if a.fifo else (), a.traag, a.zaad, a.max, uitleg=a.bewaar, eerlijk=a.eerlijk, geheugen=a.geheugen, icache=a.icache)
    print(("GELIJK " if goed else "VERSCHIL ") + t)
    sys.exit(not goed)
