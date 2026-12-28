#!/usr/bin/env python3
"""Toetst de pc-demo (pc/demo.asm). Zonder argumenten: het programma in QEMU, zijn beeld in vemu, en vrt_host.sv met de Vérité in Icarus.

  python3 tests/pc_test.py [bus.txt mem.txt [toetsen]]
Met de twee bestanden van pc/tb_pc.sv erbij (z86 en de Vérité in Verilator, met --stop n): dezelfde woorden als QEMU, en hetzelfde geheugen
als vemu na precies dezelfde busopdrachten. Vereist yasm en qemu-system-i386; anders wordt het deel met QEMU overgeslagen.
"""
import os, re, shutil, struct, subprocess, sys, tempfile
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
import pc_demo
REGS, VEN, N = 0xE1000000, 0xE0000000, 32 * 16
goed = True


def meld(ok, t):
    global goed; goed &= bool(ok); print(("OK    " if ok else "FOUT  ") + t)


def tekens(w): return [x - (1 << 32) if x >> 31 else x for x in w]


def speel(d, bus, van, n):
    p = os.path.join(d, "speel")
    if not os.path.exists(p): subprocess.run(["gcc", "-O2", "-I" + os.path.join(R, "src"), "-o", p, os.path.join(R, "pc", "speel.c"), os.path.join(R, "src", "verite.c"), "-lm"], check=True)
    r = subprocess.run([p, bus, os.path.join(d, "uit"), hex(van), str(n)], capture_output=True, text=True)
    return (open(os.path.join(d, "uit"), "rb").read() if r.returncode == 0 else b""), r.stdout.strip()


def qemu():
    import tnl_demo
    ram, f = pc_demo.qemu(4)
    meld(all(w[1:3] == [N, 2 * N] and w[0] == pc_demo.KADERS + k % 2 * pc_demo.KADER for k, w in enumerate(f)), "QEMU: vier beelden, om en om in twee kaders")
    p = [tekens(struct.unpack(">8I", ram[0x10000 + 32 * k:0x10020 + 32 * k])) for k in range(N)]
    meld(all(abs(sum(q * q for q in v[3:6]) - 65536 ** 2) < 4e5 and abs(v[2] - .45 * v[3]) < 3 for v in p), "QEMU: de normalen van de ring hebben lengte 1 en passen bij de plaats")
    m, _ = tnl_demo.vemu(ram, f[3], 1, ((pc_demo.KADERS + pc_demo.KADER, pc_demo.KADER),))
    leeg = ram[0x70000:0x70000 + pc_demo.KADER]; n = sum(m[k:k + 2] != leeg[k:k + 2] for k in range(0, len(m), 2))
    meld(15000 < n < 45000 and m[:640] == leeg[:640], "vemu tekent er een ring mee: %d van 76800 pixels" % n)


def toetsen():
    """S en omhoog ingedrukt, rechts in en meteen weer los: verder weg, om de x-as terug, en niet om de y-as."""
    from math import cos, pi, sin
    _, f = pc_demo.qemu(5, True); w = [tekens(x) for x in f]
    meld([round((x[14] / 65536 - 4) / .05, 2) for x in w] == [0, 1, 2, 3, 4], "QEMU: met S gaat de ring elk beeld een stap verder weg")
    meld(all(abs(x[6] / 65536 - 18.125 * cos(-k * pi / 64)) < .001 and abs(x[13] / 65536 - cos(-k * pi / 64)) < .001 and abs(x[12] / 65536 - sin(-k * pi / 64)) < .001 and x[11] == 0 for k, x in enumerate(w)),
         "QEMU: omhoog draait alleen om de x-as, een losgelaten toets doet niets meer")


def host(rij=0):
    """vrt_host.sv met de chip (rij > 0: met een wachtrij van 2^rij woorden voor de FIFO), zonder processor: PCI, vensters, alle bytevolgordes, FIFO heen en terug, vasthouden en Status."""
    import rtl_cmp, vasm
    prog = """
        .org 0x100
Lus:    add  %130, fifo, zero
        add  fifo, %130, #1
        rjmp Lus
        nop
"""
    w, _ = vasm.assemble(prog); o = []
    W = lambda a, d, be=15, s="M": o.append("W %s %x %x %x" % (s, a, be, d & 0xFFFFFFFF)); L = lambda a, d, be=15, s="M": o.append("R %s %x %x %x" % (s, a, be, d & 0xFFFFFFFF))
    B = 0xE1020000
    def cfg(r, dev=9): W(0xCF8, 1 << 31 | dev << 11 | r, s="I")
    for dev in (0, 8, 10): cfg(0, dev); L(0xCFC, 0xFFFFFFFF, s="I")
    cfg(0); L(0xCFC, 0x20001163, s="I"); L(0xCF8, 1 << 31 | 9 << 11, s="I"); cfg(8); L(0xCFC, 0x03000000, s="I")
    L(VEN + 0x40, 0xFFFFFFFF)                                      # nog geen venster
    for r, maat, basis in ((0x10, 0xFF000000, VEN), (0x14, 0xFFFFFF01, 0xD001), (0x18, 0xFFFC0000, REGS)):
        cfg(r); W(0xCFC, 0xFFFFFFFF, s="I"); L(0xCFC, maat, s="I"); W(0xCFC, basis, s="I"); L(0xCFC, basis, s="I")   # grootte opvragen zoals een BIOS
    W(0xD070, 0x55, 1, "I"); cfg(4); W(0xCFC, 3, s="I"); L(0xD070, 0x20000, s="I")     # I/O staat pas aan na het commando; Mode begint in VGA
    L(B + 0x48, 2, 1); L(B + 0x4A, 0x8E << 16, 4); L(B + 0x5C, 0xE0 << 16, 4)          # vastgehouden en stil; MemBase
    for s, uit in enumerate((0x11223344, 0x44332211, 0x22114433, 0x33441122)):         # het venster met vier bytevolgordes
        W(B + 0x40, s << 24, 8); W(VEN + 0x40 + 4 * s, 0x11223344); L(VEN + 0x40 + 4 * s, 0x11223344)
        W(VEN + 0x60 + 4 * s, 0xAABBCCDD, 1); W(B + 0x40, 0, 8); L(VEN + 0x40 + 4 * s, uit); L(VEN + 0x60 + 4 * s, (0xDD, 0xDD000000, 0xDD00, 0xDD0000)[s])
    for a, x in sorted(w.items()): W(VEN + a, x)
    W(B + 0x48, 3, 1); o.append("S M 0 0 100"); W(B + 0x48, 0, 1); o.append("S M 0 0 200")
    L(B + 0x48, 0x9C << 16, 5); L(B + 0x40, 32, 1)                                    # wacht op de FIFO
    for s, (a, uit) in enumerate(((REGS, 0x11223345), (REGS + 0x8000, 0x12223344), (REGS + 0x17FFC, 0x11223444), (REGS + 0x18000, 0x11233344))):
        W(a, 0x11223344); o.append("S M 0 0 100"); L(B + 0x40, 0x0120, 0x3); L(a, uit)
    W(0xD004, 0x01000000, s="I"); o.append("S M 0 0 100"); L(0xD000, 2, s="I"); L(B + 0x40, 0x0020, 3); L(B + 0x44, 0, 1)
    L(REGS, 0xFFFFFFFF); L(B + 0x44, 0x10, 1); W(B + 0x44, 0x10, 1); L(B + 0x44, 0, 1)  # lezen uit een lege FIFO
    W(B + 0x48, 2, 1); o.append("S M 0 0 50")
    if rij:                                                                           # eerst de rij, dan pas vol
        for k in range((1 << rij) + 28): W(REGS, k)
        L(B + 0x44, 0, 1); W(VEN + 0x300, 0x1234); L(VEN + 0x300, 0x1234)             # vastgehouden: het geheugen wacht niet op de rij
    for k in range(32): W(REGS + 4 * k, k)
    L(B + 0x40, 0, 1); L(B + 0x44, 0x10 if rij else 0, 1); W(REGS, 99); L(B + 0x44, 0x10, 1)           # vol: het 33e woord valt weg
    W(B + 0x94, 0x100000); o.append("V M 0 0 0"); o.append("S M 0 0 4"); L(B + 0x44, 0x11, 1); W(B + 0x44, 1, 1); L(B + 0x44, 0x10, 1)   # beeldwissel
    W(B + 0x94, 0x125800); L(0xD094, 0x125800, s="I"); W(B + 0x70, 0xBEEF, 3); L(B + 0x70, 0xBEEF, 3)
    stap(o, W, L, B)
    if rij: wachtrij(o, W, L, B)
    with tempfile.TemporaryDirectory() as d:
        p = lambda x: os.path.join(d, x); open(p("b"), "w").write("\n".join(o) + "\n")
        bron = [b for b in rtl_cmp.BRON if not b.endswith(("tb_risc.sv", "sdram.sv", "sdram_model.sv"))] + [os.path.join(R, "pc", f) for f in ("../rtl/crtc.sv", "vrt_host.sv", "tb_host.sv")]
        subprocess.run(["iverilog", "-g2012", "-s", "tb_host", "-Ptb_host.RIJ=%d" % rij, "-o", p("s")] + bron, check=True, stderr=subprocess.DEVNULL)
        u = subprocess.run(["vvp", "-N", p("s"), "+bus=" + p("b")], capture_output=True, text=True, timeout=100).stdout.strip()
    meld(re.search(r"%d opdrachten, 0 fout, zicht 00005800" % len(o), u), "vrt_host met de chip%s: " % (" en een wachtrij van %d woorden" % (1 << rij) if rij else "") + u)


def klokken():
    """De keuze uit vier klokken (klokkies.sv): geen halve pulsen, en na het wisselen de juiste klok."""
    with tempfile.TemporaryDirectory() as d:
        v = os.path.join(d, "v"); subprocess.run(["iverilog", "-g2012", "-o", v] + [os.path.join(R, "pc", n) for n in ("tb_klok.sv", "klokkies.sv")], check=True)
        u = subprocess.run(["vvp", v], capture_output=True, text=True).stdout.strip(); meld(u.startswith("KLOK 0 te kort, 0 verkeerd van 400"), "klokkies.sv: " + u)


def wachtrij(o, W, L, B):
    """De wachtrij voor de FIFO: volgorde tegenover het geheugenvenster, FIFOInFree, een kern die niets ophaalt, en SoftReset."""
    import vasm
    wacht = lambda n: o.append("S M 0 0 %x" % n)
    W(B + 0x44, 0x11, 1); L(B + 0x44, 0, 1)
    def start(prog):
        W(B + 0x48, 3, 1); wacht(40); W(B + 0x48, 2, 1); L(B + 0x40, 32, 1)
        for a, x in sorted(vasm.assemble(prog)[0].items()): W(VEN + a, x)
        W(B + 0x48, 0, 1); wacht(200)
    start("""
        .org 0x100
Lus:    add  %130, fifo, zero
        add  %131, fifo, zero
        li   %132, #40
Traag:  sub  %132, %132, #1
        bnez %132, Traag
        nop
        sw   0(%130), %131
        rjmp Lus
        nop
""")
    for k in range(20): W(REGS, 0x800 + 4 * k); W(REGS, 0x5500 + k)
    L(B + 0x40, 31, 1)                                                                # nog niet alles opgehaald: nooit 32
    W(VEN + 0x808, 0xC0DE); wacht(8000); L(B + 0x40, 32, 1); L(B + 0x44, 0, 1)
    for k in range(20): L(VEN + 0x800 + 4 * k, 0xC0DE if k == 2 else 0x5500 + k)      # het venster kwam na de opdracht die al lang in de rij stond
    start("        .org 0x100\nLus:    rjmp Lus\n        nop\n")
    for k in range(60): W(REGS, k)
    W(VEN + 0x804, 0xBEEF); L(VEN + 0x804, 0xBEEF); L(B + 0x40, 31, 1)                # niemand haalt iets op: na een tijd gaat het venster toch door
    W(B + 0x48, 3, 1); wacht(40); W(B + 0x48, 2, 1); L(B + 0x40, 32, 1)


def stap(o, W, L, B):
    """StateData en StepRISC zoals Speedy3D ze gebruikt, en de beeldregisters vanaf beide kanten."""
    import vasm
    wacht = lambda n: o.append("S M 0 0 %x" % n)
    w, _ = vasm.assemble("""
        .org 0x200
        lui  %130, #0xFFE0
        li   %131, #0x04A0
        or   %130, %130, %131
        li   %132, #0x5800
        sw   0(%130), %132
        li   %133, #0x0420
        lui  %131, #0xFFE0
        or   %131, %131, %133
Wacht:  lw   %134, 0(%131)
        lui  %135, #4
        and  %134, %134, %135
        bez  %134, Wacht
        nop
        li   %133, #0x0580
        lui  %131, #0xFFE0
        or   %131, %131, %133
        li   %135, #7
        sw   0(%131), %135
        li   %135, #0x21
        sw   2(%131), %135
        li   %135, #0x32
        sw   2(%131), %135
        li   %135, #0x43
        sw   2(%131), %135
        add  fifo, %134, zero
Klaar:  rjmp Klaar
        nop
""")
    W(B + 0x48, 3, 1); wacht(40); W(B + 0x48, 2, 1)                                   # SoftReset, vasthouden
    for a, x in sorted(w.items()): W(VEN + a, x)
    W(B + 0x60, 0x80, 1)
    def doe(insn): W(B + 0x64, insn); L(B + 0x64, insn); W(B + 0x48, 6, 1); wacht(30); L(B + 0x48, 2, 1)
    def pc(a): W(B + 0x60, 0x81, 1); L(B + 0x64, a); W(B + 0x60, 0x80, 1)
    pc(0x100); doe(0x05252508)                                                        # ICacheOff aan; de pc loopt gewoon door
    pc(0x104)
    for a in (0x20, 0x7E0): doe(0x6C000000 | a >> 2); doe(0); pc(a)                   # sprong met zijn vertragingsslot
    doe(0x02252508); doe(0x6C000000 | 0x200 >> 2); doe(0); pc(0x200)
    # de host zet de beeldvorm: 320x200, 8 bits, 40 lijnen onderdrukking
    W(B + 0x84, 0x102); W(B + 0x88, 0x00C31427); L(B + 0x88, 0); W(B + 0x8C, 0x00A21000 | 199); L(B + 0x88, 0x00C31427); L(B + 0x8C, 0x00A21000 | 199)
    W(B + 0x94, 0x9000); L(B + 0x84, 0x102); o.append("V M 0 0 0"); o.append("S M 0 0 4"); L(B + 0x84, 0x44102)
    W(B + 0x48, 0, 1); wacht(400); L(B + 0x94, 0x5800); L(B + 0x84, 0x102); L(REGS, 0xFFFFFFFF)       # de RISC wacht op FrameSwitched
    o.append("V M 0 0 0"); wacht(400); L(B + 0x84, 0x44102); L(REGS, 0x40000)
    W(B + 0xB3, 7 << 24, 8)
    for x in (0x21, 0x32, 0x43): L(B + 0xB1 - 1, x << 8, 2)                           # kleur 7, geschreven door de RISC
    L(B + 0x9C, 39); W(B + 0x72, 1 << 16, 4); L(B + 0x70, 1 << 16, 4)


def z86(bus, mem, toets=False):
    w = [int(x.split()[3], 16) for x in open(bus) if x[0] == "M" and REGS <= int(x.split()[1], 16) < REGS + 0x20000]; n = len(w) // 23
    ram = bytes.fromhex("".join(x for x in open(mem).read().split("\n") if not x.startswith("//")))
    if shutil.which("qemu-system-i386"):
        qram, f = pc_demo.qemu(n, toets); q = [x for y in f for x in y]
        af = [abs(a - b) for a, b in zip(tekens(w), tekens(q))]
        meld(len(w) == 23 * n and n and max(af) == 0, "z86 stuurt dezelfde %d woorden als QEMU (%d beelden, grootste verschil %d)" % (len(w), n, max(af)))
        for naam, a, b in (("de microcode", 0x100, 0x42C), ("de hoekpunten", 0x10000, 0x10000 + 32 * N), ("de driehoeken", 0x30000, 0x30000 + 32 * N), ("de achtergrond", 0x70000, 0x70000 + pc_demo.KADER)):
            v = sum(x != y for x, y in zip(ram[a:b], qram[a:b])); meld(v == 0, "z86 zet %s neer zoals QEMU (%d bytes anders)" % (naam, v))
    with tempfile.TemporaryDirectory() as d: ref, t = speel(d, bus, 0, 0x100000 + 2 * pc_demo.KADER)
    v = [sum(x != y for x, y in zip(ram[a:a + pc_demo.KADER], ref[a:a + pc_demo.KADER])) for a in (pc_demo.KADERS, pc_demo.KADERS + pc_demo.KADER)]
    meld(ref and v == [0, 0] and any(ref[pc_demo.KADERS:]), "RTL gelijk aan vemu na %s: %s bytes anders in de twee kaders" % (t, v))
    meld(ref == ram[:len(ref)], "en het hele kaartgeheugen tot en met de kaders is gelijk")


if __name__ == "__main__":
    if len(sys.argv) >= 3: z86(*sys.argv[1:3], sys.argv[3:] == ["toetsen"])
    else:
        klokken(); host(); host(6)
        if shutil.which("qemu-system-i386") and shutil.which("yasm"): qemu(); toetsen()
        else: print("overgeslagen: QEMU of yasm ontbreekt")
    sys.exit(not goed)
