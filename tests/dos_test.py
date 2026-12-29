#!/usr/bin/env python3
"""Toetst tools/dos.py. Het eerste deel heeft niets van derden nodig; de opstart zelf draait alleen als pc/dos/ gevuld is (zie pc/README.md)."""
import os, shutil, struct, subprocess, sys, tempfile, time
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."); sys.path.insert(0, os.path.join(R, "tools")); import dos
fout = 0


def meld(goed, tekst):
    global fout; fout |= not goed; print("OK   " if goed else "FOUT ", tekst)


def nagemaakt():
    """Een kleine FAT16-schijf met een bestand ervoor en erachter."""
    d = bytearray(64 * 512); d[454:458] = struct.pack("<I", 3); p = 3 * 512
    d[p + 11:p + 24] = struct.pack("<HBHBHHBH", 512, 2, 1, 2, 16, 0, 0xF8, 1); m = p + 3 * 512; data = m + 512
    for k, n in enumerate((b"EERST   TXT", b"FDAUTO  BAT", b"LAATST  TXT")):
        d[m + 32 * k:m + 32 * k + 32] = n + b"\x20" + bytes(14) + struct.pack("<HI", 2 + k, 900); d[data + 1024 * k:data + 1024 * k + 1024] = bytes([65 + k]) * 1024
    oud = bytes(d); dos.vervang(d, "FDAUTO.BAT", b"VER\r\n")
    meld(d[data + 1024:data + 2048] == b"VER\r\n".ljust(1024, b"\0") and d[m + 60:m + 64] == struct.pack("<I", 5), "bestand op een FAT16-schijf vervangen, met de nieuwe lengte")
    meld(dos.lees(d, "FDAUTO.BAT") == b"VER\r\n" and dos.lees(d, "LAATST.TXT") == b"C" * 900, "bestanden teruglezen")
    meld(dos.codes("a>Z\\\n") == [0x1E, 0x9E, 0x2A, 0x34, 0xB4, 0xAA, 0x2A, 0x2C, 0xAC, 0xAA, 0x2B, 0xAB, 0x1C, 0x9C], "tekst naar toetscodes")
    d[data + 1024:data + 2048] = oud[data + 1024:data + 2048]; d[m + 60:m + 64] = oud[m + 60:m + 64]; meld(d == oud, "de rest van de schijf blijft gelijk")
    b = bytearray(b" \x07" * 2000)
    for i, c in enumerate(b"C:\\>"): b[160 * 3 + 2 * i] = c
    r = dos.scherm(b); meld(r[3] == "C:\\>" and dos.bij_prompt(r) and not dos.bij_prompt(["C:\\>dir", ""]) and not dos.bij_prompt([""] * 25), "tekst van B8000 lezen en de prompt herkennen")


def zetten():
    """tools/dos.py zet: nieuwe bestanden van meer clusters, vervangen, en de FAT's blijven kloppen."""
    d = bytearray(400 * 512); d[454:458] = struct.pack("<I", 3); p = 3 * 512; d[p + 11:p + 24] = struct.pack("<HBHBHHBH", 512, 2, 1, 2, 16, 390, 0xF8, 1); fat = p + 512; m = fat + 1024; data = m + 512
    for f in (fat, fat + 512): d[f:f + 6] = b"\xf8\xff\xff\xff\xff\xff"
    d[m:m + 32] = b"EERST   TXT\x20" + bytes(14) + struct.pack("<HI", 2, 900); d[data:data + 1024] = b"A" * 1024
    def haal(n):
        i, a, stuk = dos.zoek(d, n); c, lang = struct.unpack("<HI", d[i + 26:i + 32]); r = b""
        while 2 <= c < 0xFFF0: r += d[data + (c - 2) * stuk:data + (c - 1) * stuk]; c = struct.unpack("<H", d[fat + 2 * c:fat + 2 * c + 2])[0]
        return r[:lang]
    x, y = bytes(range(250)) * 20, b"kort"; dos.zet(d, "groot.com", x); dos.zet(d, "KLEIN.COM", y); goed = haal("GROOT.COM") == x and haal("KLEIN.COM") == y; dos.zet(d, "GROOT.COM", y); dos.zet(d, "DERDE.COM", x)
    n = sum(1 for k in range(2, 256) if d[fat + 2 * k:fat + 2 * k + 2] != b"\0\0")
    meld(goed and haal("GROOT.COM") == y and haal("KLEIN.COM") == y and haal("DERDE.COM") == x and haal("EERST.TXT") == b"A" * 900 and n == 8 and d[fat:fat + 512] == d[fat + 512:fat + 1024], "bestanden op de schijf zetten en vervangen")


def mappen():
    """Een tweede partitie, mappen daarin en een map die uit zijn cluster groeit; fsck_msdos (Mac) kijkt mee als hij er is."""
    d = bytearray(1008 * 512); d[454:458] = struct.pack("<I", 63); oud = bytes(d); dos.erbij(d); p = struct.unpack("<I", d[470:474])[0] * 512; x = bytes(range(256)) * 20
    for k in range(70): dos.zet(d, "D:SPEL/ID1/F%d.DAT" % k, x + bytes([k]))
    dos.zet(d, "D:SPEL/ID1/F3.DAT", b"kort"); dos.zet(d, "D:LOS.TXT", b"los"); part = bytes(d[p:]); lang = struct.unpack("<H", part[22:24])[0]; f = struct.unpack("<%dH" % (lang * 256), part[512:512 * (1 + lang)]); data = 512 * (1 + 2 * lang) + 512 * 32
    def lees(c): return b"" if not 2 <= c < 0xFFF0 else part[data + (c - 2) * 2048:data + (c - 1) * 2048] + lees(f[c])
    def map_(b): return {b[i:i + 11]: struct.unpack("<HI", b[i + 26:i + 32]) for i in range(0, len(b), 32) if b[i]}
    h = map_(part[data - 512 * 32:data]); s = map_(lees(h[b"SPEL       "][0])); i = map_(lees(s[b"ID1        "][0])); haal = lambda n: lees(i[n][0])[:i[n][1]]
    goed = len(i) == 72 and haal(b"F69     DAT") == x + b"E" and haal(b"F3      DAT") == b"kort" and i[b"..         "][0] == h[b"SPEL       "][0] and d[512:len(oud)] == oud[512:]
    if os.path.exists("/sbin/fsck_msdos"):
        with tempfile.NamedTemporaryFile() as t: t.write(part); t.flush(); u = subprocess.run(["/sbin/fsck_msdos", "-n", t.name], capture_output=True, text=True); goed &= u.returncode == 0 and " files, " in u.stdout and "Lost" not in u.stdout
    meld(goed, "tweede partitie met mappen; de eerste blijft gelijk")


def delen():
    """De schijf en het toetsenbord van onze eigen pc, los in Icarus."""
    if not shutil.which("iverilog"): print("(delen van de pc overgeslagen: Icarus ontbreekt)"); return
    with tempfile.TemporaryDirectory() as t:
        v = os.path.join(t, "t.vvp"); subprocess.run(["iverilog", "-g2012", "-o", v] + [os.path.join(R, "pc", n) for n in ("tb_delen.sv", "ide_schijf.sv", "toetsenbord.sv")], check=True)
        u = subprocess.run(["vvp", "-n", v], capture_output=True, text=True, timeout=100).stdout; print("\n".join(u.splitlines()[:-1])); meld(u.endswith("\n0 fout\n"), "alle toetsen van tb_delen.sv")


def testrom():
    """pc/test_dos.asm in QEMU: zo weten we dat het testprogramma zelf klopt. Op onze pc draait hij met pc/tb_dos.sv (zie pc/README.md)."""
    if not shutil.which("qemu-system-i386") or not shutil.which("yasm"): print("(testprogramma overgeslagen: QEMU of yasm ontbreekt)"); return
    with tempfile.TemporaryDirectory() as t:
        rom, s = os.path.join(t, "test.rom"), os.path.join(t, "s.img"); subprocess.run(["yasm", "-f", "bin", "-o", rom, os.path.join(R, "pc", "test_dos.asm")], check=True)
        with open(s, "wb") as f: f.truncate(32 << 20)
        pc = dos.Pc(s, rom); u = ""
        try:
            for _ in range(60):
                time.sleep(.3); pc.monitor("sendkey a 50"); u = open(pc.log, errors="replace").read()
                if "KLAAR" in u: break
            time.sleep(.3); p = os.path.join(t, "p"); pc.zeg("screendump", filename=p); d = open(p, "rb").read()
        finally: pc.stop()
        meld(u.count("OK    ") == 11 and "FOUT" not in u and "KLAAR" in u, "testprogramma van de pc in QEMU, elf onderdelen" + ("" if "KLAAR" in u and "FOUT" not in u else ":\n" + u))
        import dos1768; b = d[15:]; q = [max(abs(b[3 * (1280 * y + 2 * x) + i] - c) for i, c in enumerate(dos1768.proefkleur(x, y))) for y in range(200) for x in range(320)]
        meld(d[:15] == b"P6\n640 400\n255\n" and max(q) <= 4, "testprogramma: het beeld met 256 kleuren klopt punt voor punt")


def groot():
    """Met 128 MB in QEMU: het testprogramma vindt al het geheugen, en `wis` uit pc/vrtbios.asm maakt precies 16 tot 128 MB leeg."""
    if not shutil.which("qemu-system-i386") or not shutil.which("yasm"): print("(128 MB overgeslagen: QEMU of yasm ontbreekt)"); return
    import re
    wis = re.search(r"^wis:.*?^\.uit:   ret\n", open(os.path.join(R, "pc", "vrtbios.asm")).read(), re.S | re.M)[0]
    proef = """        bits 16
        org 0
start:  cli
        cld
        xor ax, ax
        mov ds, ax
        mov ss, ax
        mov sp, 7000h
        call vlak
        mov edi, 0FFFFFCh               ; een woord voor de grens, dan elke MB een
        mov dword [fs:edi], 12345678h
        mov edi, 1000000h
.a:     mov [fs:edi], edi
        mov [fs:edi+0FFFFCh], edi
        add edi, 100000h
        cmp edi, 8000000h
        jb .a
        mov cx, 0AA55h
        mov es, cx
        call wis
        mov ax, es
        cmp ax, 0AA55h
        jne .f
        cmp sp, 7000h
        jne .f
        in al, 92h
        or al, 2
        out 92h, al
        call vlak
        mov edi, 0FFFFFCh
        cmp dword [fs:edi], 12345678h
        jne .f
        mov edi, 1000000h
.b:     cmp dword [fs:edi], 0
        jne .f
        add edi, 4
        cmp edi, 8000000h
        jb .b
        mov si, t_ja
        jmp .d
.f:     mov si, t_nee
.d:     mov dx, 402h
.e:     cs lodsb
        out dx, al
        test al, al
        jnz .e
        hlt
vlak:   in al, 92h
        or al, 2
        out 92h, al
        cs lgdt [gdt_p]
        mov eax, cr0
        or al, 1
        mov cr0, eax
        mov bx, 8
        mov fs, bx
        and al, 0FEh
        mov cr0, eax
        ret
t_ja    db "GOED KLAAR", 0
t_nee   db "FOUT KLAAR", 0
        align 8
gdt:    dq 0, 00CF92000000FFFFh
gdt_p:  dw 15
        dd 0F0000h + gdt
""" + wis + """        times 0FFF0h - ($ - $$) db 0
        jmp 0F000h:start
        times 10000h - ($ - $$) db 0
"""
    with tempfile.TemporaryDirectory() as t:
        a, b, s = (os.path.join(t, n) for n in ("w.asm", "w.rom", "s.img")); open(a, "w").write(proef); subprocess.run(["yasm", "-f", "bin", "-o", b, a], check=True); c = os.path.join(t, "t.rom")
        subprocess.run(["yasm", "-f", "bin", "-o", c, os.path.join(R, "pc", "test_dos.asm")], check=True)
        with open(s, "wb") as f: f.truncate(32 << 20)
        for rom, wat in ((b, "wis maakt precies 16 tot 128 MB leeg"), (c, "testprogramma met 128 MB, elf onderdelen")):
            pc = dos.Pc(s, rom, mb=128); u = ""
            try:
                for _ in range(60):
                    time.sleep(.3); pc.monitor("sendkey a 50"); u = open(pc.log, errors="replace").read()
                    if "KLAAR" in u: break
            finally: pc.stop()
            meld("KLAAR" in u and "FOUT" not in u and (rom == b or u.count("OK    ") == 11), wat + ("" if "FOUT" not in u and "KLAAR" in u else ":\n" + u))


def host():
    """tools/dos1768.py tegen een nagemaakte kaart: laden, het logboek volgen (ook over de rand van de ring en als het is overgelopen) en scherm lezen."""
    import dos1768 as h, io, threading

    class Nep:
        def __init__(self): self.m, self.n, self.ops, self.beeld = {}, 0, [], 0
        def st(self, k): return {8: self.beeld << 48 | self.beeld + 85 << 32, 9: self.n << 32 | 1, 10: 0x444F535043000001}[k]
        def ddr(self, k): return {}
        def op(self, *a): self.ops.append(a)
        def schrijf(self, a, d):
            for i in range(0, len(d), 512): self.m[a + i] = d[i:i + 512]
        def lees(self, a, n):
            o = a % 512; r = b"".join(self.m.get(x, bytes(512)).ljust(512, b"\0") for x in range(a - o, a + n, 512)); return r[o:o + n]
        def pc_schrijft(self, s, b):
            self.m[h.SCHIJF + 512 * s] = bytes([b]) * 512; p = h.LOGBOEK + 8 * (self.n % h.LOGN); d = bytearray(self.m.get(p & -512, bytes(512))); d[p & 511:(p & 511) + 8] = s.to_bytes(8, "little"); self.m[p & -512] = bytes(d); self.n += 1
    k = Nep(); pc = h.Pc1768(k); oud = b"".join(bytes([i % 251]) * 512 for i in range(4032)); f = io.BytesIO(oud); stop = threading.Event()
    pc.zoek(); pc.rom(b"B" * 65536, b"V" * 32768); pc.schijf(f, len(oud), stop, lambda *_: None); pc.aan(4032)
    meld(k.lees(h.SCHIJF, len(oud)) == oud and k.lees(h.RAM + 0xC7FFF, 2) == b"V\xff" and k.lees(h.RAM + 0xEFFFF, 2) == b"\xffB" and k.ops[-3:] == [(14, 4032), (15, 4), (13, 1)], "dos1768: BIOS'en en schijf staan goed")
    k2 = Nep(); p2 = h.Pc1768(k2, 2); p2.uit(); p2.aan(4032)
    meld(k2.ops == [(13, 0), (13, 4), (14, 4032), (15, 4), (13, 5)], "dos1768 --stand 2: eerst uit, dan de klok kiezen, dan pas aan")
    if shutil.which("yasm"):
        pc.versie = 3; pc.rom(b"B" * 65536, b"V" * 32768); r = k.lees(h.RAM + 0xC8000, 4096); pc.versie = 1
        meld(r[:2] == b"\x55\xaa" and sum(r[:512 * r[2]]) & 255 == 0 and k.lees(h.RAM + 0xC7FFF, 1) == b"V" and k.lees(h.RAM + 0xEFFFF, 2) == b"\xffB", "dos1768: met de Vérité als PCI-kaart staat onze ROM op C8000")
    goed = pc.bewaar(f) == 0 and f.getvalue() == oud; wil = bytearray(oud)
    def schrijf(s, b): k.pc_schrijft(s, b); wil[512 * s:512 * s + 512] = bytes([b]) * 512
    for s in (7, 5, 6, 7, 4031): schrijf(s, 200 + s % 9)
    goed &= pc.bewaar(f) == 4 and f.getvalue() == wil and pc.bewaar(f) == 0
    for i in range(h.LOGN - 7): schrijf(i % 50, i % 256)          # tot 2 voor de rand
    goed &= pc.bewaar(f) == 50 and f.getvalue() == wil
    for s in (100, 101, 102, 103): schrijf(s, 99)
    meld(goed and pc.bewaar(f) == 4 and f.getvalue() == wil, "dos1768: geschreven sectoren komen in het bestand, ook over de rand van het logboek")
    for i in range(h.LOGN + 5): schrijf(i % 60 + 300, i % 256)
    meld(pc.bewaar(f) == 4032 and f.getvalue() == wil, "dos1768: logboek overgelopen, dan haalt hij de hele schijf")
    k.beeld = 160; k.schrijf(h.RAM + 0xB8000, bytes(512) + b"Hoi " * 128); b, c = pc.scherm(); meld(b[192:196] == b"Hoi " and c == 85, "dos1768: scherm vanaf het begin van het beeld, met de cursor"); k.pc_schrijft(4032, 1)
    try: pc.bewaar(f); r = False
    except SystemExit: r = f.getvalue() == wil
    meld(r, "dos1768: een onmogelijk sectornummer raakt het bestand niet aan")


def netwerkkant():
    """De pagina voor de iPad: alleen met de code te openen, en toetsen komen aan."""
    import dos1768 as h, re, socket, urllib.error, urllib.request
    with socket.socket() as x: x.bind(("127.0.0.1", 0)); poort = x.getsockname()[1]
    t = []; zet = h.serveer(poort, lambda *c: t.append(c), lambda: None, "geheim"); zet(bytes(4000), 0, "hoi"); b = "http://127.0.0.1:%d" % poort
    def code(p, d=None):
        try: return urllib.request.urlopen(b + p, d, timeout=5).status
        except urllib.error.HTTPError as e: return e.code
    meld([code("/"), code("/scherm"), code("/toets", b"1e 9e"), code("/geheim/")] == [404, 404, 404, 200] and not t, "dos1768 --netwerk: zonder de code is er niets")
    meld(code("/geheim/toets", b"1e 9e") == 204 and t == [(0x1E, 0x9E)], "dos1768 --netwerk: met de code komen toetsen aan")
    js = shutil.which("node")
    if js:
        with tempfile.NamedTemporaryFile("w", suffix=".js") as f:
            f.write(re.search(r"<script>(.*)</script>", h.PAGINA, re.S)[1]); f.flush(); meld(subprocess.run([js, "--check", f.name]).returncode == 0, "dos1768: het script van de pagina is geldig")


def beeldkant():
    """start() van dos1768.py met een nagemaakte kaart: tekst, dan een VGA-beeld van de encoder, dan weer tekst; wat de browser krijgt en wat er op schijf komt."""
    import dos1768 as h, argparse, base64, json, mjpeg, threading, urllib.request
    try: from PIL import Image
    except ImportError: print("(beeldkant overgeslagen: Pillow ontbreekt)"); return
    import io

    class Nep:
        stroomt = True
        def __init__(self): self.stand, self.klaar, self.m, self.n, self.fout = "tekst", b"", {}, 0, 0
        def leeg(self): self.fout += bool(self.klaar)         # iets anders vragen terwijl er nog een antwoord onderweg is, haalt de kabel uit de pas
        def st(self, k): self.leeg(); return {8: 85 << 32, 9: self.n << 32 | 1, 10: 0x444F535043000102}[k]
        def ddr(self, k): self.leeg(); return {}
        def op(self, *a): self.leeg(); self.gewist = getattr(self, 'gewist', 0) + (a == (11,))
        def kwant(self, q): pass
        def toets(self, *c): pass
        def schrijf(self, a, d): self.m[a] = d
        def lees(self, a, n): self.leeg(); return (3).to_bytes(8, "little") if a == h.LOGBOEK else b"P" * n
        def zend(self, r):
            assert r.split()[0] == "v" and int(r.split()[2]) & 2; st = (self.n << 32 | 1).to_bytes(8, "big"); d, b, x = (bytes(3) + b"\x55" + bytes(4) + b"T\x07" * 2000, 0, 0) if self.stand == "tekst" else (b"STROOM", 320, 200)
            self.klaar += (len(d) + 8).to_bytes(4, "big") + b.to_bytes(2, "big") + x.to_bytes(2, "big") + st + d; self.gel = getattr(self, "gel", 4090) + 1
            self.klaar += (1).to_bytes(4, "big") + self.gel.to_bytes(4, "big") + bytes([self.gel & 255]) * 64 if self.gel % 3 else bytes(4) + self.gel.to_bytes(4, "big")     # elke derde keer stilte
        def haal(self, n): d, self.klaar = self.klaar[:n], self.klaar[n:]; assert len(d) == n; time.sleep(.002); return d
    with tempfile.TemporaryDirectory() as t:
        s = os.path.join(t, "s.img"); open(s, "wb").write(bytes(1008 * 512)); k = Nep(); stop = threading.Event(); poort = 18769
        oud, h.WISTIJD = h.WISTIJD, .3                       # het wissen van de tellers valt dan midden in de beelden
        a = argparse.Namespace(netwerk=None, schijf=s, geladen=True, poort=poort, kwaliteit=80, stand=0); w = threading.Thread(target=h.start, args=(k, a, bytes(65536), b"", stop)); w.start(); r = []
        try:
            for _ in range(50):
                try: u = urllib.request.urlopen("http://127.0.0.1:%d/scherm" % poort, timeout=10); break
                except OSError: time.sleep(.1)
            def tot(wat):
                for _ in range(200):
                    x = u.readline()
                    if x.startswith(b"data: ") and wat in (j := json.loads(x[6:])): return j
            g = urllib.request.urlopen("http://127.0.0.1:%d/geluid" % poort, timeout=10); gel = []
            while len(gel) < 12:
                x = g.readline()
                if x.startswith(b"data: "): n, b = x[6:].split(); gel.append((int(n), base64.b64decode(b)))
            knop = b"if(1)G.style" in urllib.request.urlopen("http://127.0.0.1:%d/" % poort, timeout=10).read()
            r.append(tot("s")); k.stand = "vga"; r.append(tot("j")); k.n = 1; k.stand = "tekst"; r.append(tot("s")); time.sleep(.8)
        finally: stop.set(); w.join(10); h.WISTIJD = oud
        im = Image.open(io.BytesIO(base64.b64decode(r[1]["j"])))
        meld(knop and all(b == bytes([n & 255]) * 64 and n % 3 for n, b in gel) and [n for n, _ in gel] == [n for n in range(gel[0][0], gel[-1][0] + 1) if n % 3], "dos1768: het geluid komt aaneengesloten en met de goede nummers in de browser, stilte niet")
        meld(base64.b64decode(r[0]["s"]) == b"T\x07" * 2000 and r[0]["c"] == 85 and im.size == (320, 200) and r[2] is not None, "dos1768: tekst, VGA-beeld en weer tekst komen in de browser")
        meld(open(s, "rb").read() == bytes(3 * 512) + b"P" * 512 + bytes(1004 * 512) and not k.fout and k.gewist == 3, "dos1768: het logboek wordt tussen de beelden door gelezen zonder uit de pas te lopen")


def programmas(pc):
    """BENCH en PLASMA in FreeDOS; de getallen van QEMU zeggen niets over de kaart, maar moeten wel getallen zijn."""
    if not shutil.which("yasm"): print("(BENCH en PLASMA overgeslagen: yasm ontbreekt)"); return
    import re
    pc.typ("bench k\n"); r = pc.wacht() or []; n = [x for x in r if re.match(r"^\S.{21}[1-9][\d,]* (MHz|miljoen/s|duizend/s|keer/s|KB/s)", x)]
    meld(len(n) == 10 and any(x.startswith("Klaar.") for x in r), "BENCH: tien metingen, de zeef klopt" + ("" if len(n) == 10 else ":\n" + "\n".join(r)))
    pc.typ("plasma\n"); time.sleep(1.5); p = os.path.join(pc.d.name, "p"); pc.zeg("screendump", filename=p); d = open(p, "rb").read(); kop, d = d[:15], d[15:]; k = {d[i:i + 3] for i in range(0, len(d), 3)}
    pc.typ(" "); r = pc.wacht() or []; meld(kop == b"P6\n640 400\n255\n" and len(k) > 100 and any("beelden per seconde" in x for x in r), "PLASMA: 320x200 met %d kleuren, en terug naar DOS" % len(k))


def opstart():
    w = [os.path.join(R, "pc", "dos", n) for n in ("FD14LITE.img", "boot0.rom", "VGABIOS-lgpl-latest.bin")]
    if not shutil.which("qemu-system-i386") or not all(map(os.path.exists, w)): print("(opstart overgeslagen: pc/dos/ of QEMU ontbreekt)"); return
    with tempfile.TemporaryDirectory() as t:
        s = os.path.join(t, "dos.img"); d = bytearray(open(w[0], "rb").read()); dos.vervang(d, "FDCONFIG.SYS", dos.CONFIG); dos.vervang(d, "FDAUTO.BAT", dos.AUTO); open(s, "wb").write(d)
        pc = dos.Pc(s, *w[1:])
        try:
            meld(bool(pc.wacht()), "FreeDOS komt in QEMU met de Bochs-BIOS tot de prompt")
            pc.typ("echo bewaard > proef.txt\n"); pc.wacht(); pc.typ("dir proef.txt\n"); meld(any(x.startswith("PROEF    TXT") for x in pc.wacht() or []), "een bestand schrijven")
        finally: pc.stop()
        if shutil.which("yasm"):
            d = bytearray(open(s, "rb").read())
            for n, b in dos.programmas(): dos.zet(d, n, b)
            open(s, "wb").write(d)
        pc = dos.Pc(s, *w[1:])
        try: pc.wacht(); pc.typ("type proef.txt\n"); r = pc.wacht() or []; meld("bewaard" in [x.strip() for x in r], "na een herstart staat het er nog"); programmas(pc)
        finally: pc.stop()


def herstelkant():
    """pc/z86_herstel.py, tools/vquake_groot.py en tools/vquake_snel.py op nagemaakte stukjes. Met VRT_DOSSIM=<uitvoermap>/draai (van pc/bouw_dos.sh) ook pc/deling.asm op de z86 zelf."""
    sys.path.insert(0, os.path.join(R, "pc")); import z86_herstel as z, vquake_groot as g
    oud = "x\n" + "y\n".join(a for a, _ in z.PAREN); n = z.herstel("rtl/execution/ieu.sv", oud)
    meld(n.count("dood_q") == 4 and all(b in n for _, b in z.PAREN) and z.herstel("rtl/core.sv", oud) == oud, "herstel van de z86: de drie plekken in ieu.sv, en andere bestanden blijven gelijk")
    try: z.herstel("rtl/execution/ieu.sv", n); meld(False, "herstel weigert een bestand dat anders is")
    except SystemExit: meld(True, "herstel weigert een bestand dat anders is")
    if shutil.which("iverilog"):                                                                                        # de teller van de vuile regels: oud en nieuw naast elkaar
        d = [o for o, _ in z.TELLER]
        mod = ("module NAAM #(parameter WAYS = 4) (input clk, input rst, input invalidate_valid, input ander, input [WAYS-1:0] oud, input [WAYS-1:0] nieuw, input [WAYS-1:0] raak, output [9:0] telt);\n"
               "localparam inv_set = 0; wire vd_set = ander; wire [WAYS-1:0] inv_way_match = raak, dirty_inv_rd = raak; wire [WAYS-1:0] valid [0:0]; assign valid[0] = raak;\n" + d[4] +
               "assign telt = dirty_line_count_q;\nalways_ff @(posedge clk) if (rst) dirty_line_count_q <= 10'd0; else begin : tel\n" + d[0] +
               "for (int w = 0; w < WAYS; w++) begin\nlogic old_d, new_v, new_d; old_d = oud[w]; new_v = nieuw[w]; new_d = 1'b1;\n" + d[1] + " && inv_set != vd_set && inv_way_match[w] &&\n" + d[2] + "end\n" + d[3] + "end\nendmodule\n")
        tb = """module tb; reg clk = 0, rst = 1; reg [13:0] r; integer i, w, fout = 0, z0 = 7; wire [9:0] a4, b4, a2, b2;
            oud #(4) o4(clk, rst, r[0], r[1], r[5:2], r[9:6], r[13:10], a4); nieuw #(4) n4(clk, rst, r[0], r[1], r[5:2], r[9:6], r[13:10], b4);
            oud #(2) o2(clk, rst, r[0], r[1], r[3:2], r[7:6], r[11:10], a2); nieuw #(2) n2(clk, rst, r[0], r[1], r[3:2], r[7:6], r[11:10], b2);
            initial begin r = 0; #1 clk = 1; #1 clk = 0; rst = 0;
              for (i = 0; i < 16384 * 2 + 777; i = i + 1) begin r = i; #1 clk = 1; #1 clk = 0; if (a4 !== b4 || a2 !== b2 || ^a4 === 1'bx) fout = fout + 1; end
              $display("fout %0d stand %0d", fout, a4); end endmodule\n"""
        with tempfile.TemporaryDirectory() as t:
            open(t + "/a.sv", "w").write(mod.replace("NAAM", "oud") + z.herstel("rtl/memory/l1_dcache.sv", mod.replace("NAAM", "nieuw")) + tb)
            u = subprocess.run(["iverilog", "-g2012", "-o", t + "/a", t + "/a.sv"], capture_output=True, text=True); u = subprocess.run(["vvp", t + "/a"], capture_output=True, text=True).stdout if u.returncode == 0 else u.stderr
            meld(u.startswith("fout 0 ") and "stand 0" not in u, "teller van de cache: in een keer optellen geeft bij alle 16384 invoeren, met 2 en 4 wegen, dezelfde stand (%s)" % u.strip()[:200])
    e = b"voor" + g.VOOR + b"abc\0" + g.NA + g.OUD + b"na" + g.OUD; a, k = g.ruim(e)
    meld(k == 1 and a == e.replace(g.NA + g.OUD, g.NA + g.NIEUW) and g.ruim(a) == (a, 0), "vquake_groot past alleen de voorraad aan, en maar een keer")
    if shutil.which("yasm"):
        import vquake_snel as q, hashlib; ROU, RES = bytes(range(1, 50)), b"\x83\xec\x0c\x55\x57" + bytes(range(90)); vast = q.ROUTINE, q.RESERVEER     # nagemaakte routines: de echte zijn van derden
        q.ROUTINE, q.RESERVEER = ((len(x), hashlib.sha256(x).hexdigest()) for x in (ROU, RES)); c = q.nieuw(); m = q.MELDING + bytes(q.LENGTE - len(q.MELDING)); tussen = bytes(q.VAN - 0x6599B - q.LENGTE); e = b"kop" + m + tussen + ROU + b"na"; a, k = q.pas_aan(e, c)
        meld(k == 1 and len(a) == len(e) and a[3:3 + q.LENGTE] == c and a[3 + q.LENGTE + len(tussen):] == b"\xe9" + (q.NAAR - q.VAN - 5).to_bytes(4, "little", signed=True) + ROU[5:] + b"na", "vquake_snel zet de routine en de sprong op hun plaats")
        r = c.index(b"\xe8", c.index(b"\x50\xe8")); meld(0x6599B + r + 5 + int.from_bytes(c[r + 1:r + 5], "little", signed=True) == 0x67B9C and q.pas_aan(a, c) == (a, 0) and q.pas_aan(b"kop" + ROU, c)[1] == 0, "de nieuwe FIFO-routine roept de juiste hulp aan; een tweede keer of een ander programma blijft gelijk")
        c = q.nieuw2(); m = q.GEHEUGEN + bytes(q.G_LENGTE - len(q.GEHEUGEN)); tussen = bytes(q.VAN2 - 0x65919 - q.G_LENGTE); e = b"kop" + m + tussen + RES + b"na"; a, k = q.pas_ruimte_aan(e, c)
        meld(k == 1 and a == b"kop" + c + tussen + b"\xe9" + (q.NAAR2 - q.VAN2 - 5).to_bytes(4, "little", signed=True) + RES[5:] + b"na" and c[0] == 0 and q.pas_ruimte_aan(a, c) == (a, 0), "de korte reserveerroutine en de sprong komen op hun plaats, en maar een keer")
        r = c.rindex(b"\xe9"); meld(0x65919 + r + 5 + int.from_bytes(c[r + 1:r + 5], "little", signed=True) == q.VAN2 + 5 and c[r - 5:r] == RES[:5], "bijzondere gevallen gaan verder in de oude reserveerroutine"); q.ROUTINE, q.RESERVEER = vast
        with tempfile.TemporaryDirectory() as t:
            for b in ("kosten", "fpu"):
                for d in ([], ["-dCOM"]): subprocess.run(["yasm", "-f", "bin", *d, "-o", os.path.join(t, b + "%d" % len(d)), os.path.join(R, "pc", b + ".asm")], check=True)
                meld(os.path.getsize(os.path.join(t, b + "0")) == 65536 and os.path.getsize(os.path.join(t, b + "1")) < 2048, b + ".asm wordt een ROM van 64 KB en een klein DOS-programma")
    s = os.environ.get("VRT_DOSSIM")
    if not s: print("(pc/deling.asm op de z86 overgeslagen: VRT_DOSSIM niet gezet)"); return
    with tempfile.TemporaryDirectory() as t:
        b = os.path.join(t, "b"); subprocess.run(["yasm", "-f", "bin", "-o", b, os.path.join(R, "pc", "deling.asm")], check=True)
        u = subprocess.run([s, "+bios=" + b, "+stop", "+max=2500000"], capture_output=True, text=True).stdout.split("KLAAR")[0].split(); meld(u == ["0000"] * 3, "geannuleerde delingen op de z86: foute kettingen %s" % " ".join(u))


nagemaakt(); herstelkant(); zetten(); mappen(); delen(); testrom(); groot(); host(); netwerkkant(); beeldkant(); opstart(); sys.exit(fout)
