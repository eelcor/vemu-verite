#!/usr/bin/env python3
"""Toetst de Sound Blaster van de pc. Zonder argumenten: het testprogramma pc/geluid.asm in QEMU (met zijn sb16 en adlib) en het afspelen in de pagina van dos1768.py.

  python3 tests/geluid_test.py --kaart <map z86_pc>   bouwt pc/tb_geluid.sv in Verilator 5 (geluid.sv zonder processor) en bekijkt elk monster, bij twaalf beginmomenten
  python3 tests/geluid_test.py --pcm uit.pcm          bekijkt het geluid dat pc/geluid.asm maakte: van tb_dos (-GGELUID=1, +geluid=) of tb_1768dos (macro GELUID, +geluid=); met bord erachter zonder de toonhoogte, met kaart erachter mag de OPL een restje geven
De geluidskaart zelf komt uit z86_pc en wordt niet meegeleverd. $VERILATOR kiest de Verilator.
"""
import cmath, math, os, shutil, struct, subprocess, sys, tempfile, time
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); goed = True


def meld(ok, t):
    global goed; goed &= bool(ok); print(("OK    " if ok else "FOUT  ") + t)


def bekijk(naam, wat="", vol=True, rest=0):
    """Drie stukken: 8 bits op 22050 Hz, 16 bits stereo op 44100 Hz, een toon van de OPL; vol: ook hoe hoog die is (alleen als de klokken naar verhouding lopen).
    rest: zoveel stapjes mag het ernaast liggen; een OPL die ooit een noot speelde, geeft in rust 0 of -2."""
    b = open(naam, "rb").read(); d = struct.unpack("<%dh" % (len(b) // 2), b); l, r = d[::2], d[1::2]
    if rest:
        i = next((k for k, x in enumerate(l) if abs(x) > 1000), 0); l, r = l[i:], r[i:]     # ervoor kan de luidspreker nog op een vaste stand staan
        meld(max(min(x % 64, -x % 64) for x in l[:2000]) <= rest, wat + "de rest van de OPL is hoogstens %d van 32768" % rest)
        l, r = ([(x + 32) // 64 * 64 if min(x % 64, -x % 64) <= rest else x for x in a] for a in (l, r))
    i = next((k for k, x in enumerate(l) if x), None)
    if i is None: meld(False, wat + "er is geluid"); return
    rij = []
    for x in l[i:i + 2060]:
        if rij and rij[-1][0] == x: rij[-1][1] += 1
        else: rij.append([x, 1])
    los = [n for _, n in rij[:1023]]
    meld([x for x, _ in rij[:1023]] == [((k & 255) - 128) * 256 for k in range(1023)] and sum(n != 2 for n in los) <= 2 and l[i:i + 2060] == r[i:i + 2060], wat + "8 bits op 22050 Hz: alle 1023 monsters in volgorde, elk twee keer")
    j = next(k for k in range(i + 2100, len(l)) if l[k]) - 1; s = [[(y - x) & 65535 for x, y in zip(a[j:j + 2048], a[j + 1:j + 2048])] for a in (l, r)]
    meld(sum(x != 64 for x in s[0]) <= 1 and sum(x != 65472 for x in s[1]) <= 1 and l[j + 1] == 64, wat + "16 bits stereo op 44100 Hz: elk monster komt een keer, links en rechts")
    if not vol: return
    e = next(k for k in range(j + 2047, len(l)) if (l[k + 1] - l[k]) & 65535 != 64); e = next(k for k in range(e + 100, len(l)) if abs(l[k]) > 1000) + 300; a = l[e:e + 1144]; n = len(a)
    sp = [abs(sum(x * (.5 - .5 * math.cos(2 * math.pi * k / n)) * cmath.exp(-2j * math.pi * q * k / n) for k, x in enumerate(a))) for q in range(n // 2)]; m = max(sp[4:]); ruis = 10 * math.log10(sum(v * v for q, v in enumerate(sp) if q * 44100 / n > 5000) / m / m)
    meld(abs(sp.index(m) * 44100 / n - 309) < 6 and m > 1e6 and ruis < -48, wat + "OPL3: toon van %.0f Hz, ruis boven 5 kHz %.0f dB" % (sp.index(m) * 44100 / n, ruis))


def opdrachten():
    """Wat pc/geluid.asm doet, als poortopdrachten voor tb_geluid.sv, en het geheugen erbij."""
    r=[]
    w=lambda p,v:r.append("w %x %x"%(p,v)); 
    def dsp(*v):
        for x in v: w(0x22C,x); r.append("p 5")
    w(0x226,1); r.append("p 10"); w(0x226,0); r.append("p 200"); r.append("r 22a ff aa"); dsp(0xE1); r.append("r 22a ff 4")
    for i in range(0x30,0x36): w(0x224,i); w(0x225,0xF8)
    m=bytearray(1<<20)
    for i in range(1024): m[0x20000+i]=i&255
    m[0x203ff]=128
    for i in range(1024): m[0x38000+4*i:0x38004+4*i]=((i*64)&65535).to_bytes(2,"little")+((~(i*64))&65535).to_bytes(2,"little")
    w(0xD4,0); w(0x0A,5);w(0x0C,0);w(0x0B,0x49);w(0x83,2);w(2,0);w(2,0);w(3,255);w(3,3);w(0x0A,1)
    dsp(0x41,22050>>8,22050&255,0xC0,0,255,3); r.append("i 1 60000")
    r.append("r 8 2 2"); r.append("p 5000")
    w(0xD4,5);w(0xD8,0);w(0xD6,0x59);w(0x8B,3);w(0xC4,0);w(0xC4,0xC0);w(0xC6,255);w(0xC6,7);w(0xD4,1)
    dsp(0x41,44100>>8,44100&255,0xB6,0x30,255,3); r.append("i 3 90000"); dsp(0xD9); r.append("i 1 60000"); dsp(0x10,128); r.append("p 5000")
    def opl(a,v): w(0x388,a); r.append("p 4"); w(0x389,v); r.append("p 24")
    opl(4,0x60);opl(4,0x80); r.append("r 388 e0 0"); opl(2,255); opl(4,0x21); r.append("p 120"); r.append("r 388 e0 c0"); opl(4,0x60); opl(4,0x80); r.append("r 388 e0 0")
    for a,v in ((0x20,0x21),(0x40,0x3f),(0x60,0xf0),(0x80,0x0f),(0x23,0x21),(0x43,0),(0x63,0xf0),(0x83,0x0f),(0xc0,0x30),(0xa0,0x98),(0xb0,0x31)): opl(a,v)
    r.append("p 50000"); opl(0xb0,0x11); r.append("p 10000")
    for _ in range(20): r.extend(["s 1","p 500","s 0","p 500"])
    return r, m


def kaart(bron):
    sys.path.insert(0, os.path.join(R, "pc")); from geluid_herstel import bronnen
    with tempfile.TemporaryDirectory() as t:
        f = [os.path.join(t, n) for n in bronnen(bron, t)] + [os.path.join(R, "pc", n) for n in ("geluid.sv", "tb_geluid.sv")]
        u = subprocess.run([os.environ.get("VERILATOR", "verilator"), "--binary", "--timing", "-O3", "-j", "8", "--Mdir", t + "/obj", "--no-assert", "--x-initial", "fast", "--x-assign", "fast", "-Wno-fatal", "-Wno-lint", "-Wno-style",
                            "-Wno-USEBEFOREDECL", "-Wno-MULTIDRIVEN", "--top-module", "tb_geluid", "-CFLAGS", "-O3", "-o", "sim"] + f, capture_output=True, text=True)
        if u.returncode: meld(False, "bouwen in Verilator:\n" + u.stderr[-2000:]); return
        r, m = opdrachten(); open(t + "/hex", "w").write("\n".join("%02x" % b for b in m) + "\n"); p = []; k = r.index("w d4 5")
        for i in range(12):
            open(t + "/in%d" % i, "w").write("\n".join(r[:k] + ["p %d" % (2 * i)] + r[k:]) + "\n")
            p.append(subprocess.Popen([t + "/obj/sim", "+verilator+seed+%d" % (i + 1), "+in=%s/in%d" % (t, i), "+mem=%s/hex" % t, "+uit=%s/uit%d" % (t, i)], stdout=subprocess.PIPE, text=True))
        for i, q in enumerate(p):
            u = q.communicate()[0]; w = "begin na %d us: " % (2 * i); meld("KLAAR fouten=0" in u and "FOUT" not in u, w + "poorten, DMA en interrupts" + ("" if "fouten=0" in u else ":\n" + u)); bekijk(t + "/uit%d" % i, w)


def programma():
    if not shutil.which("qemu-system-i386") or not shutil.which("yasm"): print("(testprogramma overgeslagen: QEMU of yasm ontbreekt)"); return
    with tempfile.TemporaryDirectory(dir="/tmp") as t:
        subprocess.run(["yasm", "-f", "bin", "-o", t + "/rom", os.path.join(R, "pc", "geluid.asm")], check=True); u = ""
        q = subprocess.Popen(["qemu-system-i386", "-M", "isapc", "-cpu", "pentium,-apic", "-m", "16", "-nic", "none", "-vga", "std", "-display", "none", "-bios", t + "/rom", "-debugcon", "file:" + t + "/log", "-global", "isa-debugcon.iobase=0x402",
                              "-audiodev", "none,id=a", "-device", "sb16,audiodev=a", "-device", "adlib,audiodev=a"], stderr=subprocess.PIPE)
        try:
            for _ in range(80):
                time.sleep(.25); u = open(t + "/log").read() if os.path.exists(t + "/log") else ""
                if "KLAAR" in u or q.poll() is not None: break
        finally: q.terminate(); fout = q.communicate()[1].decode()
        meld("KLAAR" in u and u.count("OK    ") == 6 and "FOUT" not in u, "testprogramma van het geluid in QEMU, zes onderdelen" + ("" if u.count("OK    ") == 6 else ":\n" + u + fout))


PROEF = r"""// het geluidsdeel van de pagina met een nagemaakte AudioContext: aaneengesloten, geen gaten, en opnieuw beginnen na een gat
const fs=require('fs'),src=fs.readFileSync(process.argv[2],'utf8');const m=src.match(/let ac=null,ge=null[\s\S]*?\n(?=const K=)/)[0].replace('/*GELUID*/0','1');
const start=[];let nu=1;class AC{constructor(o){this.sampleRate=o.sampleRate;this.state='running';this.destination={}}get currentTime(){return nu}resume(){}close(){}createBuffer(k,n){const d=[new Float32Array(n),new Float32Array(n)];return{n,d,getChannelData:i=>d[i]}}createBufferSource(){return{connect(){},start(t){start.push([t,this.buffer])}}}}
const G={style:{},blur(){}};let es;global.window={AudioContext:AC};
const f=new Function('G','window','navigator','EventSource','atob',m+';return ()=>[marge,nul]')(G,global.window,{},class{constructor(){es=this}close(){this.dicht=1}},x=>Buffer.from(x,'base64').toString('latin1'));
G.onclick();const stuk=(n,k)=>{const b=Buffer.alloc(64*k);for(let i=0;i<16*k;i++){b.writeInt16LE((n*16+i)%30000,4*i);b.writeInt16LE(-((n*16+i)%30000),4*i+2)}es.onmessage({data:n+' '+b.toString('base64')})};
let n=1000;for(let i=0;i<200;i++){stuk(n,20);n+=20;nu+=320/44100+(i%2?.004:-.004)}
let ok=start.length==200;for(let i=1;i<200;i++){const g=(start[i][0]-start[i-1][0])*44100;if(Math.abs(g-320)>1e-3)ok=false}
ok=ok&&Math.abs(start[0][1].d[0][5]-16005%30000/32768)<1e-6&&Math.abs(start[0][1].d[1][5]+16005/32768)<1e-6;
nu+=5;n+=20;stuk(n,20);const a=start[200][0]-nu;ok=ok&&a>.05&&a<.4;       // na een gat: weer een marge vooruit
stuk(3,20);const c=start[201][0]-nu;ok=ok&&c>.05&&c<.4;                   // pc opnieuw begonnen
G.onclick();ok=ok&&es.dicht&&G.textContent=='Geluid aan';console.log(ok?'goed':'fout '+JSON.stringify([start.length,a,c]));
"""


def pagina():
    if not shutil.which("node"): print("(pagina overgeslagen: node ontbreekt)"); return
    with tempfile.TemporaryDirectory() as t:
        open(t + "/p.js", "w").write(PROEF); u = subprocess.run(["node", t + "/p.js", os.path.join(R, "tools", "dos1768.py")], capture_output=True, text=True); meld(u.stdout == "goed\n", "pagina: het geluid sluit op elkaar aan, en begint na een gat of een herstart van de pc weer met een marge" + ("" if u.stdout == "goed\n" else ":\n" + u.stdout + u.stderr[-800:]))


def herstel():
    """geluid_herstel.py weigert een bron die anders is, en past verder niets aan."""
    sys.path.insert(0, os.path.join(R, "pc")); import geluid_herstel as g
    p = g.pas_aan("x/opl3_pkg.sv", "a CLK_FREQ = 24.576e6; b CLK_DIV_COUNT = 494; c"); s = g.pas_aan("x/sound.v", "k\n".join(a for a, _ in g.SOUND)); h = 0
    for n in ("x/opl3_pkg.sv", "x/sound.v", "x/host_if.sv"):
        try: g.pas_aan(n, "iets anders")
        except SystemExit: h += 1
    meld(p == "a CLK_FREQ = 25.0e6; b CLK_DIV_COUNT = 503; c" and all(b in s for _, b in g.SOUND) and h == 3 and g.pas_aan("x/dma.v", "zelfde") == "zelfde", "herstel van de geluidsbron: alleen de bekende plekken, en hij weigert een andere versie")


a = sys.argv[1:]
if a[:1] == ["--kaart"]: kaart(a[1])
elif a[:1] == ["--pcm"]: bekijk(a[1], vol="bord" not in a[2:], rest=2 * ("kaart" in a[2:]))
else: herstel(); programma(); pagina()
sys.exit(not goed)
