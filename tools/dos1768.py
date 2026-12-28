#!/usr/bin/env python3
"""DOS op de 1768 (ontwerp met de macro DOS): zet BIOS en schijf in het DDR4, toont het scherm (tekst en VGA) in de browser en bewaart wat DOS op de schijf schrijft.
Laadt zelf nooit een ontwerp op de kaart.

  dos1768.py start dos.img --vrtjtag fpga1768/host/linux/op_afstand.sh     scherm en toetsenbord op http://localhost:8769
  dos1768.py toets --vrtjtag ..        draait pc/test_dos.asm op de kaart; overschrijft de pc in het DDR4, raakt geen bestand aan (vereist yasm)
  dos1768.py voodoo [beeld.png] --vrtjtag ..   ontwerp met VOODOO: laat pc/voodoo_demo.asm op de kaart tekenen en vergelijkt het beeld; overschrijft de pc net als toets
  dos1768.py geluid [uit.pcm] --vrtjtag ..     ontwerp met GELUID: draait pc/geluid.asm op de kaart en bekijkt elk monster dat over de kabel komt; overschrijft de pc net als toets
Met --netwerk CODE is de pagina ook op een iPad op hetzelfde netwerk te openen, op http://<adres van de Mac>:8769/CODE/; wie de code heeft, kan ook typen.
Met --geladen blijft de schijf staan die er al in het DDR4 staat; niet doen vlak na het laden van een ontwerp, dan is hij deels vervaagd. Met --qemu in plaats van --vrtjtag speelt QEMU voor kaart: om de pagina te proberen.
De BIOS'en komen uit pc/dos/ (van derden, niet meegeleverd; zie pc/README.md). Sectoren die DOS schrijft, gaan binnen een seconde naar het schijfbestand.
"""
import argparse, base64, http.server, json, os, queue, signal, subprocess, sys, tempfile, threading, time
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
RAM, SCHIJF, LOGBOEK, LOGN, STUK = 0x80000000, 0x90000000, 0x8FF80000, 65536, 1 << 20
JPEG = 0x01200000                                          # in kanaal 1, na de twee VGA-beelden van pc/vga.sv
RING = 0x8FF00000                                          # 256 KB geluid, kanaal 2
VOODOO = 0x01800000                                       # 8 MB van de Voodoo in kanaal 1
import mjpeg

WISTIJD = 20                                                 # seconden na het aanzetten


class Pc1768:
    """De pc op kanaal 2 van het DDR4 (versie 2: met VGA, 3: ook met de Vérité als PCI-kaart). Alleen de draad die deze klasse gebruikt mag van de kaart lezen; toetsen mogen van overal."""
    def __init__(self, kaart, stand=0): self.k, self.gezien, self.sectoren, self.stand, self.geluid, self.klank = kaart, 0, 0, stand, False, None

    def zoek(self):
        v = self.k.st(10); self.versie = v & 0xFF; self.geluid = bool(v >> 8 & 1)     # macro GELUID: met Sound Blaster
        if v >> 24 != 0x444F535043: raise SystemExit("dit ontwerp heeft geen DOS-pc (macro DOS)")
        if self.k.ddr(2) is None: raise SystemExit("kanaal 2 van het DDR4 antwoordt niet")

    def uit(self): self.k.op(13, 0); self.k.op(13, 2 * self.stand); self.gezien = 0      # de klok wisselt alleen als de pc uit staat

    def aan(self, sectoren): self.sectoren = sectoren; self.k.op(14, sectoren); self.k.op(15, sectoren // 1008); self.k.op(13, 1 + 2 * self.stand)

    def vul(self):
        """Alles eenmaal beschrijven en de tellers wissen: onbeschreven DDR4 heeft willekeurige pariteit, hierna is elke pariteitsfout echt."""
        for a in range(0, 16 << 20, STUK): self.k.schrijf(RAM + a, bytes(STUK))
        if self.geluid: self.k.schrijf(RING, bytes(0x40000 + 4096))     # ook de regel erna: die wordt vooruit gelezen
        self.k.schrijf(LOGBOEK, bytes(8 * LOGN)); self.k.st(9); self.k.op(11)

    def rom(self, bios, vga=b""):
        """BIOS bovenaan, video-BIOS op C0000 en daartussen FF: in het DDR4 staat willekeur, en de BIOS zoekt daar naar meer ROM's."""
        if len(bios) != 65536 or len(vga) > 0x30000: raise SystemExit("de BIOS moet 64 KB zijn")
        if self.versie > 2:                                  # ontwerp met de Vérité als PCI-kaart (macro VRTPCI): onze ROM op C8000
            import vrtbios
            if len(vga) > 0x8000: raise SystemExit("de video-BIOS loopt over C8000 heen, daar hoort de ROM van de Vérité")
            with tempfile.TemporaryDirectory() as t: vga = vga.ljust(0x8000, b"\xFF") + vrtbios.maak(os.path.join(t, "r"))
        self.k.schrijf(RAM + 0xC0000, vga.ljust(0x30000, b"\xFF") + bios)
        self.k.schrijf(RAM, bytes(0x1000)); self.k.schrijf(RAM + 0xB8000, b" \x07" * 0x4000)

    def schijf(self, f, n, stop, meld=print):
        t = time.time(); f.seek(0)
        for a in range(0, n, STUK):
            if stop.is_set(): raise SystemExit("gestopt tijdens het laden")
            self.k.schrijf(SCHIJF + a, f.read(min(STUK, n - a)))
            if a // STUK % 8 == 7: self.k.st(9); meld("schijf laden: %d van %d MB, %.0f s" % ((a // STUK) + 1, n // STUK, time.time() - t))
        self.k.st(9)                                         # pas klaar als dit antwoord er is

    def scherm(self):
        v = self.k.st(8); a = v >> 48 & 0x3FFF; return self.k.lees(RAM + 0xB8000 + 2 * a, 4000), (v >> 32 & 0xFFFF) - a

    def vraag(self, altijd=False): self.k.zend("v %x %d" % (JPEG, altijd + 2 * bool(self.klank)))

    def antwoord(self):
        """Het antwoord op een vraag(): (geschreven sectoren, None of (tekst van 4000 bytes, cursor) of (stroom van de encoder, breed, hoog))."""
        r = self.antwoord_beeld()
        if self.klank:                                       # het geluid komt achter elk beeld aan: {aantal, nummer van de eerste} en regels van 64 bytes
            d = self.k.haal(8); n = int.from_bytes(d[:4], "big")
            if n: self.klank(int.from_bytes(d[4:], "big"), self.k.haal(64 * n))
        return r

    def antwoord_beeld(self):
        d = self.k.haal(16); n = int.from_bytes(d[:4], "big") - 8; b, h = int.from_bytes(d[4:6], "big"), int.from_bytes(d[6:8], "big"); log = int.from_bytes(d[8:12], "big")
        if not n: return log, None
        d = self.k.haal(n)
        if h: return log, (d, b, h)
        v = int.from_bytes(d[:8], "big"); return log, (d[8:], (v >> 32 & 0xFFFF) - (v >> 48 & 0x3FFF))

    def bewaar(self, f):
        """Haalt de sectoren op die sinds de vorige keer geschreven zijn; het logboek is een ring van 65536 plaatsen. Geeft het aantal sectoren terug."""
        n = self.k.st(9) >> 32
        if n == self.gezien: return 0
        if n - self.gezien > LOGN: s = set(range(self.sectoren))   # te lang niet gekeken: alles
        else:
            s, i = set(), self.gezien
            while i < n:
                m = min(n - i, LOGN - i % LOGN); d = self.k.lees(LOGBOEK + 8 * (i % LOGN), 8 * m); i += m
                s |= {int.from_bytes(d[j:j + 8], "little") for j in range(0, len(d), 8)}
        if s and max(s) >= self.sectoren: raise SystemExit("onmogelijk sectornummer in het logboek; het schijfbestand is niet aangeraakt")
        r = sorted(s); i = 0
        while i < len(r):                                    # aaneengesloten stukken in één keer
            j = i + 1
            while j < len(r) and r[j] == r[j - 1] + 1 and j - i < 512: j += 1
            d = self.k.lees(SCHIJF + 512 * r[i], 512 * (j - i)); f.seek(512 * r[i]); f.write(d); i = j
        f.flush(); self.gezien = n; return len(r)


class Qemu:
    """Speelt de kaart, voor de pagina: hetzelfde scherm en dezelfde toetsen, met de schijf van QEMU zelf."""
    def __init__(self, schijf, bios, vga): import dos; self.pc = dos.Pc(schijf, bios, vga); self.e0 = False

    def geheugen(self, a, n):
        p = os.path.join(self.pc.d.name, "w"); self.pc.zeg("pmemsave", val=a, size=n, filename=p); return open(p, "rb").read()

    def scherm(self):
        p = os.path.join(self.pc.d.name, "p"); self.pc.zeg("screendump", filename=p); d = open(p, "rb").read(); b, h = map(int, d.split(b"\n", 3)[1].split())
        if (b, h) != (720, 400):                              # geen tekst: het plaatje zelf
            self.pc.zeg("screendump", filename=p, format="png"); return open(p, "rb").read(), 0, "j"
        b = self.geheugen(0x44E, 4); begin = int.from_bytes(b[:2], "little") // 2; return self.geheugen(0xB8000 + 2 * begin, 4000), b[3] * 80 + b[2], "s"

    def toets(self, *codes):
        for c in codes:
            if c == 0xE0: self.e0 = True; continue
            self.pc.zeg("input-send-event", events=[{"type": "key", "data": {"down": c < 128, "key": {"type": "number", "data": c & 127 | (128 if self.e0 else 0)}}}]); self.e0 = False


PAGINA = r"""<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1,user-scalable=no"><title>DOS op de 1768</title><style>
body{margin:0;background:#111;color:#bbb;font:14px system-ui;display:flex;flex-direction:column;align-items:center;justify-content:center;height:100vh;gap:.7em}
canvas{width:min(96vw,146vh);aspect-ratio:720/400;background:#000}button{font:inherit;color:#ddd;background:#333;border:1px solid #555;border-radius:5px;padding:.3em .8em}
#t{display:none;gap:.4em;flex-wrap:wrap;justify-content:center;touch-action:none}#t button{min-width:3.1em;padding:.75em .6em;user-select:none;-webkit-user-select:none;touch-action:none}@media(pointer:coarse){#t{display:flex}body{user-select:none;-webkit-user-select:none}}#i{position:absolute;left:-99px;width:1px;opacity:0;font-size:16px}
</style><canvas id=c width=1440 height=800></canvas><canvas id=v style="display:none;width:min(96vw,122vh);aspect-ratio:4/3;image-rendering:pixelated"></canvas><div><button data-w=cad>Ctrl-Alt-Del</button> <button data-w=uit>Uit en aan</button> <button data-k=geluid id=l style="display:none">Geluid aan</button> &nbsp; <span id=m>verbinden</span></div><div id=t></div><input id=i autocapitalize=off autocorrect=off autocomplete=off spellcheck=false><script>
const CP='\0☺☻♥♦♣♠•◘○◙♂♀♪♫☼►◄↕‼¶§▬↨↑↓→←∟↔▲▼'+[...Array(95)].map((_,i)=>String.fromCharCode(32+i)).join('')+'⌂ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■\xa0';
const KL=['#000','#00a','#0a0','#0aa','#a00','#a0a','#a50','#aaa','#555','#55f','#5f5','#5ff','#f55','#f5f','#ff5','#fff'],c=document.getElementById('c'),g=c.getContext('2d'),m=document.getElementById('m');
let oud=[],cur=-1,laatst=null;g.font='29px Menlo,Consolas,"DejaVu Sans Mono",monospace';g.textBaseline='middle';g.textAlign='center';
function teken(s,p){for(let i=0;i<2000;i++){const v=s.charCodeAt(2*i)<<8|s.charCodeAt(2*i+1),h=v|(i==p?65536:0);if(oud[i]===h)continue;oud[i]=h;const x=i%80*18,y=(i/80|0)*32,t=v>>8,a=v&255;
g.fillStyle=KL[a>>4&7];g.fillRect(x,y,18,32);g.fillStyle=KL[a&15];
if(t==219)g.fillRect(x,y,18,32);else if(t==220)g.fillRect(x,y+16,18,16);else if(t==223)g.fillRect(x,y,18,16);else if(t==221)g.fillRect(x,y,9,32);else if(t==222)g.fillRect(x+9,y,9,32);
else if(t&&t!=32&&t!=255){g.save();g.beginPath();g.rect(x,y,18,32);g.clip();if(t>=179&&t<=218){g.translate(x+9,y+16);g.scale(1.05,1.12);g.fillText(CP[t],0,0)}else g.fillText(CP[t],x+9,y+17);g.restore()}
if(i==p)g.fillRect(x,y+27,18,4)}}
const v=document.getElementById('v');let laatste=0,klaar_=0;const toon=x=>{v.style.display=x?'':'none';c.style.display=x?'none':'';if(!x)laatste=++klaar_};
async function plaat(j){const n=++klaar_,b=await createImageBitmap(new Blob([Uint8Array.from(atob(j),x=>x.charCodeAt(0))]));if(n<laatste)return;laatste=n;v.style.display='';c.style.display='none';if(v.width!=b.width||v.height!=b.height){v.width=b.width;v.height=b.height}v.getContext('2d').drawImage(b,0,0)}
const e=new EventSource('scherm');e.onmessage=q=>{const d=JSON.parse(q.data);m.textContent=d.m;if(d.s){toon(0);teken(atob(d.s),d.c)}else plaat(d.j)};e.onerror=()=>m.textContent='geen verbinding met dos1768.py';
// geluid: elk stuk {n: nummer van de eerste regel van 16 paren, d: 16 bits stereo op 44100 Hz} krijgt een vaste plaats in de tijd; komt het te laat of loopt het te ver
// voor, dan schuift alles op. Stilte wordt niet gestuurd. Het geluid begint pas na een tik: dat eisen browsers.
const G=document.getElementById('l');let ac=null,ge=null,nul=null,marge=.08;if(/*GELUID*/0)G.style.display='';
function klank(q){const i=q.data.indexOf(' '),n=+q.data.slice(0,i)*16/44100,b=Uint8Array.from(atob(q.data.slice(i+1)),x=>x.charCodeAt(0)),s=new Int16Array(b.buffer),f=ac.createBuffer(2,s.length/2,44100);
for(let k=0;k<2;k++){const u=f.getChannelData(k);for(let j=0;j<u.length;j++)u[j]=s[2*j+k]/32768}
const nu=ac.currentTime;if(ac.state!='running')return;if(nul===null||nul+n<nu+.004||nul+n>nu+marge+.35){if(nul!==null&&nul+n<nu+.004&&nul+n>nu-1)marge=Math.min(.3,marge*1.25);nul=Math.round((nu+marge-n)*ac.sampleRate)/ac.sampleRate}
const p=ac.createBufferSource();p.buffer=f;p.connect(ac.destination);p.start(nul+n)}
G.onclick=()=>{G.blur();if(ge){ge.close();ac.close();ge=ac=null;G.textContent='Geluid aan';return}
if(navigator.audioSession)navigator.audioSession.type='playback';ac=new(window.AudioContext||webkitAudioContext)({sampleRate:44100});ac.resume();nul=null;ge=new EventSource('geluid');ge.onmessage=klank;G.textContent='Geluid uit'};
const K={};'Escape Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0 Minus Equal Backspace Tab KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight Enter ControlLeft KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote Backquote ShiftLeft Backslash KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash ShiftRight NumpadMultiply AltLeft Space CapsLock F1 F2 F3 F4 F5 F6 F7 F8 F9 F10 NumLock ScrollLock Numpad7 Numpad8 Numpad9 NumpadSubtract Numpad4 Numpad5 Numpad6 NumpadAdd Numpad1 Numpad2 Numpad3 Numpad0 NumpadDecimal'.split(' ').forEach((k,i)=>K[k]=[i+1]);
Object.assign(K,{IntlBackslash:[0x56],F11:[0x57],F12:[0x58]});for(const[k,v]of Object.entries({NumpadEnter:0x1c,ControlRight:0x1d,NumpadDivide:0x35,AltRight:0x38,Home:0x47,ArrowUp:0x48,PageUp:0x49,ArrowLeft:0x4b,ArrowRight:0x4d,End:0x4f,ArrowDown:0x50,PageDown:0x51,Insert:0x52,Delete:0x53}))K[k]=[0xe0,v];
let rij=Promise.resolve();const stuur=(p,b)=>rij=rij.then(()=>fetch(p,{method:'POST',body:b})).catch(()=>{}),neer=new Set(),hex=a=>a.map(x=>x.toString(16)).join(' '),los=k=>K[k].map((x,i,a)=>i==a.length-1?x|128:x);
// Shift, Ctrl en Alt volgen ook de vlaggen van het bericht: een toets die buiten de pagina is ingedrukt of losgelaten blijft zo niet hangen
const mod=q=>{for(const[v,n]of[['shiftKey','Shift'],['ctrlKey','Control'],['altKey','Alt']]){const l=n+'Left',r=n+'Right',in_=neer.has(l)||neer.has(r);if(q.code==l||q.code==r||q[v]==in_)continue;
if(q[v]){neer.add(l);stuur('toets',hex(K[l]))}else for(const k of[l,r])if(neer.delete(k))stuur('toets',hex(los(k)))}};
addEventListener('keydown',q=>{if(!K[q.code]||q.metaKey)return;q.preventDefault();mod(q);if(q.code=='CapsLock'){stuur('toets',hex([0x3a,0xba]));return}neer.add(q.code);stuur('toets',hex(K[q.code]))});
addEventListener('keyup',q=>{if(q.code=='CapsLock')stuur('toets',hex([0x3a,0xba]));if(neer.delete(q.code)){q.preventDefault();stuur('toets',hex(los(q.code)))}if(q.key=='Meta')alles()});
const alles=()=>{for(const k of neer)stuur('toets',hex(los(k)));neer.clear()};addEventListener('blur',alles);
// aanraakscherm (iPad): knoppen die ingedrukt blijven zolang de vinger erop staat, en het schermtoetsenbord voor tekst
const T=document.getElementById('t'),I=document.getElementById('i');for(const[n,k]of[['Esc','Escape'],['Enter','Enter'],['◀','ArrowLeft'],['▲','ArrowUp'],['▼','ArrowDown'],['▶','ArrowRight'],['Vuur','ControlLeft'],['Spring','Space'],['Ren','ShiftLeft'],['Y','KeyY'],['~','Backquote']]){
const b=document.createElement('button');b.type='button';b.dataset.k=k;b.textContent=n;T.append(b);b.onpointerdown=q=>{q.preventDefault();b.setPointerCapture(q.pointerId);neer.add(k);stuur('toets',hex(K[k]))};b.onpointerup=b.onpointercancel=()=>{if(neer.delete(k))stuur('toets',hex(los(k)))};b.oncontextmenu=q=>q.preventDefault()}
const B=document.createElement('button');B.textContent='Typen';B.dataset.k='typen';B.onclick=()=>I.focus();T.append(B);
const L={};for(const[a,c]of[["1234567890-=",2],["qwertyuiop[]\n",16],["asdfghjkl;'`",30],["\\zxcvbnm,./",43],[" ",57],["\b",14]])[...a].forEach((x,i)=>L[x]=[c+i,0]);[...'!@#$%^&*()_+{}:"~|<>?'].forEach((x,i)=>L[x]=[L["1234567890-=[];'`\\,./"[i]][0],1]);
const tik=x=>{const l=L[x]||(L[x.toLowerCase()]&&[L[x.toLowerCase()][0],1]);if(l)stuur('toets',hex(l[1]?[42,l[0],l[0]|128,170]:[l[0],l[0]|128]))};
I.addEventListener('keydown',q=>q.stopPropagation());I.addEventListener('keyup',q=>q.stopPropagation());I.addEventListener('beforeinput',q=>{q.preventDefault();if(q.inputType=='deleteContentBackward')tik('\b');else if(q.inputType=='insertLineBreak')tik('\n');else for(const x of(q.data||'').replace(/[\u2018\u2019]/g,"'").replace(/[\u201c\u201d]/g,'"'))tik(x)});
document.querySelectorAll('button:not([data-k])').forEach(b=>b.onclick=()=>{b.blur();b.dataset.w=='cad'?stuur('toets','1d 38 e0 53 e0 d3 b8 9d'):stuur('uit','')});
</script>"""


class Klanken:
    """De laatste stukken geluid; elke luisteraar leest in zijn eigen tempo. Wie meer dan 64 stukken achterloopt, slaat over."""
    def __init__(self): self.slot, self.rij, self.n = threading.Condition(), [], 0

    def erbij(self, nummer, d):
        with self.slot: self.rij = (self.rij + [(nummer, d)])[-64:]; self.n += 1; self.slot.notify_all()

    def nu(self): return self.n

    def vanaf(self, n):
        with self.slot: self.slot.wait_for(lambda: self.n > n, 5); return self.n, self.rij[len(self.rij) - min(self.n - n, len(self.rij)):]


def serveer(poort, toets, uit, netwerk=None, klanken=None):
    """Met netwerk (een geheime code) ook te openen vanaf andere apparaten op het eigen netwerk, alleen op http://<adres>:<poort>/<code>/. Webserver: /scherm is een stroom van gebeurtenissen, /toets krijgt codes van set 1 in hex. Met klanken (een Klanken) ook /geluid. Geeft (beeld, zet) terug."""
    slot = threading.Condition(); beeld = [None, 0]; basis = "/%s/" % netwerk if netwerk else "/"

    class Pagina(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a): pass

        def do_POST(self):
            d = self.rfile.read(min(200, int(self.headers.get("Content-Length") or 0))).decode("ascii", "replace")
            if not self.path.startswith(basis): self.send_error(404); return
            if self.path == basis + "toets":
                try: c = [int(x, 16) for x in d.split()]
                except ValueError: c = []
                if c and max(c) < 256 and min(c) >= 0: toets(*c)
            if self.path == basis + "uit": uit()
            self.send_response(204); self.end_headers()

        def do_GET(self):
            if not self.path.startswith(basis): self.send_error(404); return
            if klanken is not None and self.path == basis + "geluid": self.geluid(); return
            if self.path != basis + "scherm":
                d = PAGINA.replace("/*GELUID*/0", str(int(klanken is not None))).encode(); self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(d))); self.end_headers(); self.wfile.write(d); return
            self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.send_header("Cache-Control", "no-store"); self.end_headers(); gezien = 0
            try:
                while True:
                    with slot: slot.wait_for(lambda: beeld[1] > gezien, 5); d, n = beeld
                    self.wfile.write(b": leeft\n\n" if n == gezien or d is None else b"data: " + d + b"\n\n"); self.wfile.flush(); gezien = n
            except OSError: pass

        def geluid(self):
            self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.send_header("Cache-Control", "no-store"); self.end_headers(); n = klanken.nu()
            try:
                self.wfile.write(b": begin\n\n"); self.wfile.flush()
                while True:
                    n, d = klanken.vanaf(n)
                    self.wfile.write(b"".join(b"data: %d %s\n\n" % (k, base64.b64encode(x)) for k, x in d) or b": leeft\n\n"); self.wfile.flush()
            except OSError: pass

    s = http.server.ThreadingHTTPServer(("0.0.0.0" if netwerk else "127.0.0.1", poort), Pagina); s.daemon_threads = True; threading.Thread(target=s.serve_forever, daemon=True).start()

    def zet(b, cursor, tekst, soort="s"):
        """soort s: tekst van B8000 met de plaats van de cursor; j: een plaatje (JPEG of PNG)."""
        d = json.dumps({soort: base64.b64encode(b).decode(), "c": cursor, "m": tekst}).encode()
        with slot:
            if d != beeld[0]: beeld[:] = [d, beeld[1] + 1]; slot.notify_all()
    print("open http://localhost:%d%s - stoppen met Ctrl-C" % (poort, basis if netwerk else ""), flush=True)
    if netwerk:
        import socket
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as x:
            try: x.connect(("192.0.2.1", 9)); print("op het eigen netwerk (iPad): http://%s:%d%s" % (x.getsockname()[0], poort, basis), flush=True)     # stuurt niets; kiest alleen het adres
            except OSError: print("geen netwerk gevonden", flush=True)
    return zet


def start(kaart, a, bios, vga, stop):
    """stop is een Event. Midden in een lezing afbreken mag niet: dan loopt de kabel uit de pas en zou er rommel in het schijfbestand komen."""
    n = os.path.getsize(a.schijf); f = open(a.schijf, "r+b"); opdracht = queue.Queue(); pc = Pc1768(kaart, a.stand)
    if n % 512 or not 1008 * 512 <= n <= 0x70000000 - 2 * STUK: raise SystemExit("een schijfbestand is hele sectoren, van 0,5 tot 1790 MB")
    pc.zoek(); pc.uit(); time.sleep(.01); pc.vul(); pc.rom(bios, vga)
    if not a.geladen: pc.schijf(f, n, stop)
    kaart.schrijf(SCHIJF + n, bytes(4096)); kaart.st(9); kaart.op(11)     # de regel na de schijf wordt vooruit gelezen; tellen vanaf hier
    klanken = Klanken() if pc.geluid and kaart.stroomt else None; pc.klank = klanken and klanken.erbij
    zet = serveer(a.poort, kaart.toets, lambda: opdracht.put("uit"), a.netwerk, klanken); pc.aan(n // 512); totaal, t, open_, vers, laatste, getoond, d = 0, 0, 0, True, None, None, None; aan = time.time()
    snel = pc.versie > 1 and kaart.stroomt; q = mjpeg.kwant(a.kwaliteit); kaart.kwant(q); telt, sinds, bps = 0, time.time(), 0       # zonder VGA in het ontwerp of met de Mac-versie van vrtjtag: alleen tekst
    with f:
        while not stop.is_set():
            if snel:                                          # steeds twee vragen onderweg: dan kost de afstand tot de kaart geen tijd
                while open_ < 2: pc.vraag(vers); vers = False; open_ += 1
                log, d = pc.antwoord(); open_ -= 1; laatste = d or laatste
            else: laatste = pc.scherm(); log = kaart.st(9) >> 32; time.sleep(.02)
            weg = not opdracht.empty()
            if weg or (log != pc.gezien and time.time() - t > .5):   # het logboek lezen kan pas als er niets meer onderweg is
                while open_: log, d = pc.antwoord(); open_ -= 1; laatste = d or laatste
                totaal += pc.bewaar(f); t = time.time()
            if weg: opdracht.get(); pc.uit(); time.sleep(.01); pc.rom(bios, vga); pc.aan(n // 512); vers = True
            if aan and time.time() - aan > WISTIJD:           # onze ROM heeft dan het geheugen boven 16 MB beschreven (de host doet alleen de eerste 16): vanaf nu telt elke pariteitsfout
                while open_: log, d = pc.antwoord(); open_ -= 1; laatste = d or laatste
                print("DDR4 kanaal 2 tijdens de opstart: %s" % kaart.ddr(2), flush=True); kaart.op(11); aan = 0
            m = "%d sectoren bewaard in %s" % (totaal, os.path.basename(a.schijf)) if totaal else "schijf nog niet gewijzigd"
            if laatste and len(laatste) == 3:
                if d or laatste is not getoond: s, b, h = laatste; jpeg = mjpeg.jpeg(s, b, h, q); getoond = laatste; telt += 1
                if time.time() - sinds >= 2: bps, telt, sinds = telt / (time.time() - sinds), 0, time.time()
                zet(jpeg, 0, "%s - %dx%d, %.0f beelden per seconde" % (m, b, h, bps), "j")
            elif laatste: zet(*laatste, m)
        while open_: pc.antwoord(); open_ -= 1
        totaal += pc.bewaar(f); print("%d sectoren bewaard in %s; DDR4 kanaal 2: %s" % (totaal, a.schijf, kaart.ddr(2)), flush=True)


def proefkleur(x, y):
    """Kleur (0-255) die pc/test_dos.asm op dat punt van 320x200 zet."""
    i = x + 2 * y; return [((k if k < 128 else 255 - k) >> 1) * 255 // 63 for k in ((i + d) & 255 for d in (0, 85, 170))]


def beeldtoets(kaart):
    """Het beeld dat het testprogramma laat staan via de encoder ophalen en met de bedoeling vergelijken."""
    q = mjpeg.kwant(80); kaart.kwant(q); kaart.op(9, JPEG); kaart.op(10); v = kaart.st(4)
    while v & 1: v = kaart.st(4)
    n, b, h = v >> 32, v >> 13 & 0x7FF, v >> 2 & 0x7FF
    if v & 2 or not 0 < n <= 0x40000 or (b, h) != (320, 200): print("FOUT  VGA-beeld: %dx%d, %d bytes" % (b, h, n)); return False
    d = mjpeg.jpeg(kaart.lees(JPEG, n), b, h, q)
    try: from PIL import Image
    except ImportError: print("OK    VGA-beeld van 320x200, %d bytes (inhoud niet bekeken: Pillow ontbreekt)" % n); return True
    import io
    im = Image.open(io.BytesIO(d)).convert("RGB"); e = sum((a - c) ** 2 for y in range(h) for x in range(b) for a, c in zip(im.getpixel((x, y)), proefkleur(x, y))) / (3 * b * h); ok = e < 100
    print("%s  VGA-beeld van 320x200 via de encoder: %d bytes, gemiddelde fout %.1f van 255" % ("OK  " if ok else "FOUT", n, e ** .5)); return ok


def toets(kaart, tijd=20, stand=0):
    with tempfile.TemporaryDirectory() as t:
        rom = os.path.join(t, "r"); subprocess.run(["yasm", "-f", "bin", "-o", rom, os.path.join(R, "pc", "test_dos.asm")], check=True); b = open(rom, "rb").read()
    pc = Pc1768(kaart, stand); pc.zoek(); pc.uit(); time.sleep(.01); pc.vul(); kaart.schrijf(SCHIJF, bytes(STUK + 4096)); pc.rom(b); kaart.schrijf(RAM + 0xB9000, bytes(1024)); goed = True
    for m in range(17, 128): kaart.schrijf(RAM + (m << 20) + 0x12200, bytes(512))     # met 128 MB raakt het programma elke MB op een plek aan (kan ook geen kwaad met 16 MB)
    kaart.st(9); kaart.op(11)                                # na het laden van een ontwerp is het DDR4 deels vervaagd: pas tellen als ook dit stuk beschreven is
    if kaart.lees(RAM + 0xF0000, 65536) != b: print("FOUT  het programma kwam niet goed in het DDR4"); return False
    pc.aan(8064); t = time.time(); u = ""
    while "KLAAR" not in u and time.time() - t < tijd:
        kaart.toets(0x1E, 0x9E); time.sleep(.2); u = kaart.lees(RAM + 0xB9000, 1024).split(b"\0")[0].decode("ascii", "replace")
    print(u.replace("\r", "").rstrip()); goed &= "KLAAR" in u and u.count("OK    ") == (13 if pc.versie > 2 else 11) and "FOUT" not in u
    v = kaart.st(9); w = kaart.lees(LOGBOEK, 16); s = kaart.lees(SCHIJF + 51200, 1024); x, d = 0x5A17, bytearray()
    for _ in range(512): d += x.to_bytes(2, "little"); x = (x * 25173 + 13849) & 0xFFFF
    ok = v >> 32 == 2 and [int.from_bytes(w[i:i + 8], "little") for i in (0, 8)] == [100, 101] and s == d; print(("OK    " if ok else "FOUT  ") + "de host vindt beide sectoren via het logboek")
    if pc.versie > 1 and "KLAAR" in u: ok &= beeldtoets(kaart)
    if "KLAAR" not in u: print("stand %016x %016x" % (kaart.st(8), v))
    pc.uit(); d = kaart.ddr(2); print("DDR4 kanaal 2: %s" % d); return goed and ok and not d["pariteitsfouten"]


def voodootoets(kaart, plaatje=None, tijd=20, stand=0):
    """Laat de Voodoo het proefbeeld tekenen en vergelijkt het met het rekenmodel: zoals het in het DDR4 staat en na de encoder."""
    import voodoo_demo as V
    from PIL import Image, ImageChops, ImageStat
    import io, math
    with tempfile.TemporaryDirectory() as t:
        rom = os.path.join(t, "r"); V.tabel(t + "/voodoo.inc"); subprocess.run(["yasm", "-f", "bin", "-I", t + "/", "-o", rom, os.path.join(R, "pc", "voodoo_demo.asm")], check=True); b = open(rom, "rb").read()
    pc = Pc1768(kaart, stand); pc.zoek()
    if pc.versie < 4: raise SystemExit("dit ontwerp heeft geen Voodoo (macro VOODOO)")
    pc.uit(); time.sleep(.01); pc.vul(); pc.rom(b); kaart.schrijf(RAM + 0xB9000, bytes(1024)); kaart.schrijf(VOODOO, bytes(8 << 20)); kaart.schrijf(JPEG, bytes(STUK)); kaart.st(9); kaart.op(11)
    pc.aan(8064); t = time.time(); u = ""
    while "KLAAR" not in u and time.time() - t < tijd: time.sleep(.2); u = kaart.lees(RAM + 0xB9000, 1024).split(b"\0")[0].decode("ascii", "replace")
    print(u.replace("\r", "").rstrip()); goed = "KLAAR" in u and u.count("OK    ") == 7 and "FOUT" not in u
    if "KLAAR" not in u: print("stand %016x %016x %016x" % (kaart.st(8), kaart.st(9), kaart.st(11)))
    v = kaart.st(11); ok = v >> 49 & 1; goed &= ok; print(("OK    " if ok else "FOUT  ") + "de Voodoo heeft de monitor (status 11: %016x)" % v)
    d = kaart.lees(VOODOO + V.MAAT * 4096, 2 * V.B * V.H); k = [d[i] << 8 | d[i + 1] for i in range(0, len(d), 2)]; m, zeker = V.model(); n = sum(zeker)
    f = [i for i in range(len(m)) if zeker[i] and m[i] != k[i]]; goed &= not f; print("%s%d van de %d punten die het model zeker weet verschillen" % ("FOUT  " if f else "OK    ", len(f), n))
    if f: print("      eerste:", [(i % V.B, i // V.B, hex(k[i]), hex(m[i])) for i in f[:6]])
    q = mjpeg.kwant(80); kaart.kwant(q); kaart.op(9, JPEG); kaart.op(10); v = kaart.st(4); t = time.time()
    while v & 1 and time.time() - t < 5: v = kaart.st(4)
    n, br, h = v >> 32, v >> 13 & 0x7FF, v >> 2 & 0x7FF
    if v & 3 or not 0 < n <= 0x40000 or (br, h) != (V.B, V.H): print("FOUT  beeld via de encoder: %dx%d, %d bytes" % (br, h, n)); goed = False
    else:
        d = mjpeg.jpeg(kaart.lees(JPEG, n), br, h, q); na = Image.open(io.BytesIO(d)).convert("RGB"); wat = Image.new("RGB", (br, h)); wat.putdata([((x >> 11) * 255 // 31, (x >> 5 & 63) * 255 // 63, (x & 31) * 255 // 31) for x in m])
        if plaatje: na.save(plaatje)
        db = 10 * math.log10(65025 / max(sum(x * x for x in ImageStat.Stat(ImageChops.difference(wat, na)).rms) / 3, 1e-9)); goed &= db > 28; print("%sbeeld van %dx%d via de encoder: %d bytes, %.1f dB" % ("OK    " if db > 28 else "FOUT  ", br, h, n, db))
    pc.uit(); d = [kaart.ddr(i) for i in (1, 2)]; print("DDR4:", d); return bool(goed) and not any(x["pariteitsfouten"] for x in d)


def geluidtoets(kaart, bestand=None, tijd=20, stand=0):
    """Draait pc/geluid.asm en haalt het geluid op zoals start dat doet: achter de beelden aan. tests/geluid_test.py --pcm bekijkt het."""
    with tempfile.TemporaryDirectory() as t:
        rom = os.path.join(t, "r"); subprocess.run(["yasm", "-f", "bin", "-o", rom, os.path.join(R, "pc", "geluid.asm")], check=True); b = open(rom, "rb").read()
        pc = Pc1768(kaart, stand); pc.zoek()
        if not pc.geluid or not kaart.stroomt: raise SystemExit("dit ontwerp heeft geen geluid (macro GELUID), of vrtjtag is te oud")
        pc.uit(); time.sleep(.01); pc.vul(); pc.rom(b); kaart.schrijf(RAM + 0xB9000, bytes(1024)); kaart.kwant(mjpeg.kwant(80)); kaart.st(9); kaart.op(11)
        stuk = []; pc.klank = lambda n, d: stuk.append((n, d)); pc.vraag(True); pc.antwoord()     # vrtjtag telt vanaf de eerste vraag
        pc.aan(8064); t0 = time.time(); u = ""; eind = None
        while time.time() - t0 < tijd and (eind is None or time.time() < eind):
            pc.vraag(); pc.antwoord()
            if eind is None:
                u = kaart.lees(RAM + 0xB9000, 1024).split(b"\0")[0].decode("ascii", "replace")
                if "KLAAR" in u: eind = time.time() + .5     # de laatste regels nog ophalen
        print(u.replace("\r", "").rstrip()); goed = "KLAAR" in u and u.count("OK    ") == 6 and "FOUT" not in u; pcm = bytearray()
        for n, d in stuk: pcm += bytes(max(0, 64 * (n - stuk[0][0]) - len(pcm))) + d     # stilte wordt niet gestuurd
        print("%d stukken, %d regels van 16 paren, laatste nummer %d; status 15: %016x" % (len(stuk), sum(len(d) for _, d in stuk) // 64, stuk[-1][0] if stuk else -1, kaart.st(15)))
        f = bestand or os.path.join(t, "uit.pcm"); open(f, "wb").write(pcm); goed &= subprocess.run([sys.executable, os.path.join(R, "tests", "geluid_test.py"), "--pcm", f, "kaart"]).returncode == 0
    pc.uit(); d = kaart.ddr(2); print("DDR4 kanaal 2: %s" % d); return goed and not d["pariteitsfouten"]


def main():
    d = os.path.join(R, "pc", "dos"); ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter); ap.add_argument("wat", choices=("start", "toets", "voodoo", "geluid")); ap.add_argument("schijf", nargs="?")
    ap.add_argument("--bios", default=os.path.join(d, "boot0.rom")); ap.add_argument("--vga", default=os.path.join(d, "VGABIOS-lgpl-latest.bin")); ap.add_argument("--stand", type=int, choices=range(4), default=0, help="klok van de processor: 0 = getoetst door Quartus, 1 tot 3 = 1,11, 1,25 en 1,33 keer zo snel, op eigen risico"); ap.add_argument("--geladen", action="store_true")
    ap.add_argument("--qemu", action="store_true"); ap.add_argument("--poort", type=int, default=8769); ap.add_argument("--mhz", type=float, default=10); ap.add_argument("--netwerk", metavar="CODE", help="ook voor andere apparaten op het eigen netwerk, op /CODE/"); ap.add_argument("--vrtjtag"); ap.add_argument("--kwaliteit", type=int, default=80); a = ap.parse_args()
    if a.wat == "start" and not a.schijf: ap.error("geef een schijfbestand")
    stop = threading.Event()
    if a.wat == "start":
        for s in (signal.SIGTERM, signal.SIGINT): signal.signal(s, lambda *_: stop.set())
    if a.qemu:
        q = Qemu(a.schijf, a.bios, a.vga); r = queue.Queue(); zet = serveer(a.poort, lambda *c: r.put(c), lambda: r.put("uit"), a.netwerk)
        try:
            while not stop.is_set():
                while not r.empty(): c = r.get(); q.pc.zeg("system_reset") if c == "uit" else q.toets(*c)
                b, c, s = q.scherm(); zet(b, c, "QEMU speelt de kaart", s); time.sleep(.03)
        finally: q.pc.stop()
        return
    from kaart1768 import Kaart
    kaart = Kaart(a.vrtjtag, a.mhz)
    if a.wat == "voodoo": sys.exit(not voodootoets(kaart, a.schijf, stand=a.stand))
    if a.wat == "geluid": sys.exit(not geluidtoets(kaart, a.schijf, stand=a.stand))
    if a.wat == "toets": sys.exit(not toets(kaart, stand=a.stand))
    try: start(kaart, a, open(a.bios, "rb").read(), open(a.vga, "rb").read(), stop)
    finally: kaart.dicht()


if __name__ == "__main__": main()
