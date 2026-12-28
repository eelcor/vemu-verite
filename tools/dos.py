#!/usr/bin/env python3
"""Start DOS in QEMU als gewone ISA-pc, met de BIOS die later op de kaart komt (docs/DOS_PLAN.md, stap 1).

  python3 tools/dos.py schijf FD14LITE.img dos.img         kopie van het FreeDOS-beeld met een kale opstart
  python3 tools/dos.py start dos.img [--bios boot0.rom] [--vga vgabios.bin] [--typ dir]
  python3 tools/dos.py codes "dir" > codes.hex             toetscodes voor +codes van pc/tb_dos.sv, met Enter achter elke regel
  python3 tools/dos.py programmas dos.img                  BENCH.COM en PLASMA.COM vertalen (yasm) en erop zetten
  python3 tools/dos.py zet dos.img bestand [NAAM.EXT]      een bestand erop zetten, ook als MAP/NAAM.EXT of D:MAP/NAAM.EXT
  python3 tools/dos.py erbij dos.img                       een lege tweede partitie (D:) van 32 MB erachter
  python3 tools/dos.py lees dos.img PROEF.TXT              een klein bestand uit de hoofdmap laten zien

`start` wacht op de prompt in het tekstgeheugen (B8000), typt en laat het scherm zien. FreeDOS en de BIOS zijn van derden: niet meeleveren.
"""
import argparse, json, os, re, socket, struct, subprocess, sys, tempfile, time

R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path.insert(0, os.path.join(R, "tools"))
import vrtbios

CONFIG = b"!LASTDRIVE=Z\r\n!BUFFERS=20\r\n!FILES=20\r\nSHELL=\\FREEDOS\\BIN\\COMMAND.COM \\FREEDOS\\BIN /E:512 /P=\\FDAUTO.BAT\r\n"
AUTO = b"@ECHO OFF\r\nSET PATH=\\FREEDOS\\BIN\r\nPROMPT $P$G\r\nSET BLASTER=A220 I5 D1 H5 T6\r\nVER\r\n"     # BLASTER: zo vinden spellen de geluidskaart (pc/geluid.sv)
PROMPT = re.compile(r"^[A-Z]:\\[^>]*>$")


def zoek(d, naam):
    """Plaats van een bestand in de hoofdmap van de eerste partitie (FAT16): (regel in de map, begin van het eerste cluster, bytes per cluster)."""
    p = struct.unpack("<I", d[454:458])[0] * 512
    sector, cluster, vrij, fats, hoofd, _, _, fat = struct.unpack("<HBHBHHBH", d[p + 11:p + 24])
    map_ = p + (vrij + fats * fat) * sector; data = map_ + hoofd * 32
    kort = "%-8s%-3s" % tuple(naam.split("."))
    for i in range(map_, data, 32):
        if d[i:i + 11] == kort.encode(): return i, data + (struct.unpack("<H", d[i + 26:i + 28])[0] - 2) * cluster * sector, cluster * sector
    raise SystemExit(naam + ": staat niet op de schijf")


def vervang(d, naam, inhoud):
    """Andere inhoud voor een bestand; het moet in het eerste cluster passen."""
    i, a, n = zoek(d, naam)
    if d[i + 26:i + 28] == b"\0\0" or len(inhoud) > n: raise SystemExit(naam + ": past niet")
    d[a:a + n] = inhoud.ljust(n, b"\0"); d[i + 28:i + 32] = struct.pack("<I", len(inhoud))


def erbij(d, mb=32):
    """Een lege tweede partitie (D:, FAT16) achter de schijf. C: blijft zoals hij is; op de kaart en in QEMU telt de BIOS met 16 koppen en 63 sectoren."""
    if any(d[462:510]) or len(d) % 512: raise SystemExit("er is al een tweede partitie")
    begin = -(-len(d) // (512 * 1008)) * 1008; cil = -(-mb * 2048 // 1008); n = cil * 1008; per = 4; hoofd = 512
    lang = -(-(n - 1 - hoofd // 16) // (per * 256 + 2)); p = begin * 512; klusters = (n - 1 - hoofd // 16 - 2 * lang) // per
    if not 4085 <= klusters < 65525: raise SystemExit("deze maat past niet bij FAT16")
    chs = lambda s: bytes([s // 63 % 16, s % 63 + 1 | (min(s // 1008, 1023) >> 8) << 6, min(s // 1008, 1023) & 255])
    d += bytes((begin + n) * 512 - len(d)); d[462:478] = b"\0" + chs(begin) + (b"\x06" if n >= 65536 else b"\x04") + chs(begin + n - 1) + struct.pack("<II", begin, n)
    d[p:p + 62] = b"\xEB\x3C\x90MSDOS5.0" + struct.pack("<HBHBHHBHHHII", 512, per, 1, 2, hoofd, n if n < 65536 else 0, 0xF8, lang, 63, 16, begin, n if n >= 65536 else 0) + b"\x80\0\x29" + struct.pack("<I", 0x17681768) + b"SPELLEN    FAT16   "
    d[p + 510:p + 512] = b"\x55\xAA"
    for k in range(2): d[p + 512 * (1 + k * lang):p + 512 * (1 + k * lang) + 4] = b"\xF8\xFF\xFF\xFF"


def zet(d, naam, inhoud):
    """Nieuw bestand, of een oud met een andere inhoud; mappen ervoor (MAP/NAAM.EXT) maakt hij zo nodig aan. D: ervoor is de tweede partitie. Beide FAT's worden bijgewerkt."""
    a = 470 if naam[:2].upper() == "D:" else 454; naam = naam[2:] if naam[1:2] == ":" else naam; p = struct.unpack("<I", d[a:a + 4])[0] * 512
    if not p: raise SystemExit("die partitie is er niet")
    sector, per, vrij, fats, hoofd, klein, _, lang = struct.unpack("<HBHBHHBH", d[p + 11:p + 24]); groot = struct.unpack("<I", d[p + 32:p + 36])[0]
    fat = p + vrij * sector; map_ = fat + fats * lang * sector; data = map_ + hoofd * 32; n = min(lang * sector // 2, ((klein or groot) * sector - (data - p)) // (per * sector) + 2)
    f = list(struct.unpack("<%dH" % n, d[fat:fat + 2 * n])); stuk = per * sector; plaats = lambda c: data + (c - 2) * stuk

    def keten(c):
        r = []
        while 2 <= c < 0xFFF0: r.append(c); c = f[c]
        return r

    def neem(b):
        """Zet bytes in vrije clusters en geeft het eerste."""
        leeg = [c for c in range(2, n) if f[c] == 0][:-(-len(b) // stuk)]
        if len(leeg) * stuk < len(b): raise SystemExit("de schijf is vol")
        for k, c in enumerate(leeg): f[c] = leeg[k + 1] if k + 1 < len(leeg) else 0xFFFF; a = plaats(c); d[a:a + stuk] = b[k * stuk:(k + 1) * stuk].ljust(stuk, b"\0")
        return leeg[0] if leeg else 0

    def regel(begin, kort):
        """(plaats van de regel, of hij er al was) in een map; begin 0 is de hoofdmap. Een volle map krijgt er een cluster bij."""
        plek = None; ketting = keten(begin)
        for a, b in [(map_, data)] if not begin else [(plaats(c), plaats(c) + stuk) for c in ketting]:
            for i in range(a, b, 32):
                if d[i:i + 11] == kort: return i, True
                if plek is None and d[i] in (0, 0xE5): plek = i
                if d[i] == 0: return plek, False
        if plek is None:
            if not begin: raise SystemExit("de hoofdmap is vol")
            c = neem(bytes(stuk)); f[ketting[-1]] = c; plek = plaats(c)
        return plek, False

    def vast(kort, soort, c, m): return kort + bytes([soort]) + bytes(10) + struct.pack("<HHHI", 0, 0x5821, c, m)     # 1 januari 2024
    kort_ = lambda x: ("%-8s%-3s" % tuple((x.upper() + ".").split(".")[:2])).encode(); *mappen, bestand = naam.replace("\\", "/").split("/"); hier = 0
    for m in mappen:
        i, er = regel(hier, kort_(m))
        if er:
            if not d[i + 11] & 16: raise SystemExit(m + ": is geen map")
            hier = struct.unpack("<H", d[i + 26:i + 28])[0]
        else: c = neem(vast(b".          ", 16, 0, 0) + vast(b"..         ", 16, hier, 0)); d[plaats(c) + 26:plaats(c) + 28] = struct.pack("<H", c); d[i:i + 32] = vast(kort_(m), 16, c, 0); hier = c
    i, er = regel(hier, kort_(bestand))
    if er:                                                    # de oude plaatsen vrijgeven
        if d[i + 11] & 16: raise SystemExit(bestand + ": is een map")
        for c in keten(struct.unpack("<H", d[i + 26:i + 28])[0]): f[c] = 0
    d[i:i + 32] = vast(kort_(bestand), 32, neem(inhoud), len(inhoud))
    for k in range(fats): d[fat + k * lang * sector:fat + k * lang * sector + 2 * n] = struct.pack("<%dH" % n, *f)


def lees(d, naam):
    """Inhoud van een bestand van hooguit een cluster."""
    i, a, n = zoek(d, naam); lang = struct.unpack("<I", d[i + 28:i + 32])[0]
    if lang > n: raise SystemExit(naam + ": langer dan een cluster")
    return bytes(d[a:a + lang])


def programmas():
    """Onze eigen DOS-programma's, vers vertaald."""
    pc = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "pc")
    with tempfile.TemporaryDirectory() as t:
        for n in ("bench", "plasma"): u = os.path.join(t, n); subprocess.run(["yasm", "-f", "bin", "-o", u, os.path.join(pc, n + ".asm")], check=True); yield n.upper() + ".COM", open(u, "rb").read()


def codes(tekst):
    """Toetscodes (set 1, in en los) voor het typen van een tekst op een Amerikaans toetsenbord."""
    k = {c: van + i for van, rij in ((2, "1234567890-="), (0x10, "qwertyuiop[]\n"), (0x1E, "asdfghjkl;'`"), (0x2B, "\\zxcvbnm,./"), (0x39, " ")) for i, c in enumerate(rij)}
    boven = dict(zip('!@#$%^&*()_+{}:"~|<>?', "1234567890-=[];'`\\,./")); r = []
    for c in tekst:
        b = boven.get(c, c.lower()); t = [k[b], k[b] | 0x80]; r += [0x2A] + t + [0xAA] if b != c else t
    return r


def scherm(b):
    """25 regels tekst uit de 4000 bytes van B8000."""
    return [b[160 * y:160 * y + 160:2].decode("cp437").replace("\0", " ").rstrip() for y in range(25)]


def bij_prompt(regels):
    vol = [r for r in regels if r]
    return bool(vol) and bool(PROMPT.match(vol[-1]))


class Pc:
    def __init__(self, schijf, bios=None, vga=None, verite=None, mb=16, geluid=None, voodoo=None):
        """verite: map voor het logboek; start dan een PCI-pc met onze Vérité en ROM (pc/qemu/bouw.sh)."""
        self.d = tempfile.TemporaryDirectory(dir="/tmp"); s = os.path.join(self.d.name, "s"); self.log = os.path.join(self.d.name, "log")
        o = ["qemu-system-i386", "-M", "isapc", "-cpu", "pentium,-apic", "-m", str(mb), "-drive", "file=%s,format=raw,if=ide" % schijf, "-nic", "none", "-vga", "std", "-display", "none",
             "-qmp", "unix:%s,server=on,wait=off" % s, "-debugcon", "file:" + self.log, "-global", "isa-debugcon.iobase=0x402"]
        if bios: o += ["-bios", bios]
        if vga: o += ["-device", "loader,file=%s,addr=0xC0000,force-raw=on" % vga]     # QEMU geeft hem anders alleen aan SeaBIOS
        if verite:
            rom = os.path.join(verite, "vrtbios.rom"); vrtbios.maak(rom)
            o[0] = os.path.join(R, "pc", "dos", "qemu", "bouw", "qemu-system-i386"); o[2] = "pc"; o[o.index("-m") + 1] = str(max(32, mb))
            o += ["-device", "verite,id=verite,logboek=%s,fifo=%s" % tuple(os.path.join(verite, n) for n in ("registers.txt", "fifo.txt")), "-option-rom", rom]
        if geluid: o += ["-audiodev", "wav,id=g,path=" + geluid, "-device", "sb16,audiodev=g"]     # Sound Blaster 16 op 220, IRQ 5, DMA 1 en 5
        if voodoo:                                           # (bibliotheek, logboek), zie tools/voodoo_qemu.py
            o[0] = os.path.join(R, "pc", "dos", "qemu", "bouw", "qemu-system-i386"); o[2] = "pc"; o += ["-device", "voodoo,id=voodoo,lib=%s,logboek=%s" % voodoo]
        self.q = subprocess.Popen(o, stderr=subprocess.PIPE)
        while not os.path.exists(s):
            if self.q.poll() is not None: raise SystemExit("QEMU: " + self.q.stderr.read().decode())
            time.sleep(.05)
        time.sleep(.2)                                       # een fout in de opties meldt QEMU pas na het maken van de socket
        if self.q.poll() is not None: raise SystemExit("QEMU: " + self.q.stderr.read().decode())
        k = socket.socket(socket.AF_UNIX); k.connect(s); k.settimeout(120 if voodoo else 10); self.f = k.makefile("rw"); self.f.readline(); self.zeg("qmp_capabilities")

    def zeg(self, wat, **arg):
        self.f.write(json.dumps({"execute": wat, "arguments": arg}) + "\n"); self.f.flush()
        while True:
            r = json.loads(self.f.readline())
            if "error" in r: raise SystemExit("QEMU: " + r["error"]["desc"])
            if "return" in r: return r["return"]

    def monitor(self, regel): return self.zeg("human-monitor-command", **{"command-line": regel})

    def lees(self, adres, n):
        p = os.path.join(self.d.name, "m"); self.zeg("pmemsave", val=adres, size=n, filename=p); return open(p, "rb").read()

    def scherm(self): return scherm(self.lees(0xB8000, 4000))

    def wacht(self, tijd=40):
        """Tot de prompt er staat; geeft het scherm, of None als het te lang duurt."""
        eind = time.time() + tijd
        while time.time() < eind:
            if bij_prompt(r := self.scherm()): return r
            time.sleep(.2)

    def typ(self, tekst):
        for c in tekst:
            t = {" ": "spc", ".": "dot", "\\": "backslash", ":": "shift-semicolon", ">": "shift-dot", "\n": "ret", "-": "minus", "/": "slash", "+": "shift-equal", "_": "shift-minus"}.get(c, c.lower())
            self.monitor("sendkey %s 20" % t); time.sleep(.05)
        time.sleep(.3)

    def stop(self): self.q.terminate(); self.q.wait(); self.d.cleanup()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter); sp = ap.add_subparsers(dest="wat", required=True)
    a = sp.add_parser("schijf"); a.add_argument("bron"); a.add_argument("doel")
    a = sp.add_parser("start"); a.add_argument("schijf"); a.add_argument("--bios"); a.add_argument("--vga"); a.add_argument("--typ", action="append", default=[]); a.add_argument("--tijd", type=float, default=40)
    a = sp.add_parser("codes"); a.add_argument("tekst", nargs="+")
    a = sp.add_parser("zet"); a.add_argument("schijf"); a.add_argument("bestand"); a.add_argument("naam", nargs="?")
    a = sp.add_parser("erbij"); a.add_argument("schijf"); a.add_argument("--mb", type=int, default=32)
    a = sp.add_parser("programmas"); a.add_argument("schijf")
    a = sp.add_parser("lees"); a.add_argument("schijf"); a.add_argument("naam")
    a = ap.parse_args()
    if a.wat == "codes": print("\n".join("%02x" % c for x in a.tekst for c in codes(x + "\n"))); return
    if a.wat == "lees": sys.stdout.write(lees(open(a.schijf, "rb").read(), a.naam).decode("cp437")); return
    if a.wat in ("zet", "programmas", "erbij"):
        d = bytearray(open(a.schijf, "rb").read())
        if a.wat == "zet": zet(d, a.naam or os.path.basename(a.bestand), open(a.bestand, "rb").read())
        elif a.wat == "erbij": erbij(d, a.mb)
        else:
            for n, b in programmas(): zet(d, n, b)
        open(a.schijf, "wb").write(d); return
    if a.wat == "schijf":
        d = bytearray(open(a.bron, "rb").read()); vervang(d, "FDCONFIG.SYS", CONFIG); vervang(d, "FDAUTO.BAT", AUTO); open(a.doel, "wb").write(d); return
    pc = Pc(a.schijf, a.bios, a.vga)
    try:
        t = time.time(); r = pc.wacht(a.tijd)
        if not r: print("\n".join(pc.scherm()).rstrip()); print(open(pc.log, errors="replace").read()[-1500:]); print(pc.monitor("info registers")[:700]); print(pc.monitor("x/12i $eip")); sys.exit("geen prompt")
        print("prompt na %.1f s" % (time.time() - t))
        for x in a.typ: pc.typ(x + "\n"); r = pc.wacht(a.tijd) or sys.exit("geen prompt na " + x)
        print("\n".join(r).rstrip())
    finally: pc.stop()


if __name__ == "__main__": main()
