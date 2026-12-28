#!/usr/bin/env python3
"""KOP.EXE (pc/koppel): de Vérité rekent, de Voodoo tekent, onder DOS.

  python3 tools/koppel_dos.py bouw [uitvoermap]            vertalen met DJGPP (in het PATH of via DJGPP=<map>)
  python3 tools/koppel_dos.py schijf dos.img doel.img CWSDPMI.EXE [uitvoermap]     (CWSDPMI is de DPMI-beheerder van DJGPP, niet meegeleverd)
  python3 tools/koppel_dos.py rom uitvoermap STAND BEELDEN [k]  hetzelfde programma zonder DOS en zonder texturen te laden, voor +bios en +dmemin van pc/tb_dos.sv
  python3 tools/koppel_dos.py opstart schijf.img doel.img STAND BEELDEN     KOP.EXE in plaats van de opdrachtregel, voor de simulatie
  python3 tools/koppel_dos.py qemu schijf.img [beelden] [stand]    stand 3 (of 5 of 7) in QEMU met vemu als Vérité: elk woord dat het programma terugkrijgt, telt mee in een controlesom
  python3 tools/koppel_dos.py beeld dmem.txt uit.png [begin]   het beeld uit het geheugen van de Voodoo (+dmem van pc/tb_dos.sv) naast het rekenmodel"""
import os, subprocess, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(R, "tools"))
import koppel_demo as K, voodoo_demo as V


def tabel(map_):
    os.makedirs(map_, exist_ok=True); r = K.ram()[0x100:].rstrip(b"\0"); r += bytes(-len(r) % 4 + 8); w = [int.from_bytes(r[i:i + 4], "big") for i in range(0, len(r), 4)]; paar = lambda q: ", ".join("{0x%X, 0x%Xu}" % x for x in q)
    open(map_ + "/tabel.h", "w").write("/* gemaakt door tools/koppel_dos.py */\n#include <stdint.h>\nenum { METDIEPTE = 0x%X, ALLEENTEX = 0x%X, METKLEUR = 0x%X, TEXSTAP = 0x%X };\nstatic const uint32_t KOPPEL_UC[] = { %s };\nstatic const uint32_t BEGIN[][2] = { %s };\n" %
                                       (K.WBUF, V.PAD_T | 1 << 26, K.KLEURTEX, K.TEXSTAP, ", ".join("0x%Xu" % x for x in w), paar((r, w & 0xFFFFFFFF) for r, w in K.begin())))


def eigen():
    """scene.c en reken.c als bibliotheek voor de eigen computer"""
    import ctypes as C, tempfile
    with tempfile.TemporaryDirectory() as d:
        tabel(d); open(d + "/log.c", "w").write('#include "koppel.h"\nuint32_t lijst[400000][2]; int lijst_n;\n')
        subprocess.run(["cc", "-O2", "-shared", "-fPIC", "-DKOPPEL_LOG", "-I", d, "-I", os.path.join(R, "pc/koppel"), "-o", d + "/r.so", d + "/log.c"] + [os.path.join(R, "pc/koppel", f) for f in ("scene.c", "reken.c")] + ["-lm"], check=True)
        l = C.CDLL(d + "/r.so"); l.scene_begin.argtypes = l.scene_midden.argtypes = [C.c_double, C.c_void_p]; return l
LIB = []
def kort(w, stuk=0):
    """kort() uit reken.c op de uitvoer van de Vérité met KORT: (register, waarde); met stuk in brokken, zoals KOP.EXE leest"""
    import ctypes as C; LIB or LIB.append(eigen()); l = LIB[0]; n = C.c_int.in_dll(l, "lijst_n"); n.value = 0; i = 0; e = stuk or len(w); q = ((C.c_uint32 * 2) * 400000).in_dll(l, "lijst")
    while i < len(w):
        d = w[i:e]; k = l.kort((C.c_uint32 * len(d))(*d), len(d)); i += k
        if e >= len(w) and not k: raise SystemExit("kapotte stroom bij %d" % i)
        e = min(len(w), e + (stuk or 1))
    return [(q[k][0], q[k][1]) for k in range(n.value)]
def stroom(p, vsync=0, ingekort=0, bewaard=0):
    """de woorden van beeld p zoals KOP.EXE ze maakt; bewaard=1: met de vormen al in de Vérité, bewaard=None: de woorden die ze daar zetten"""
    import ctypes as C; LIB or LIB.append(eigen()); l = LIB[0]; C.c_int.in_dll(l, "scene_kort").value = K.KORT * ingekort; b = (C.c_uint32 * 40000)(); o = []
    if bewaard is None: return b[:l.scene_bewaar(b)]
    for f, a in ((l.scene_begin, (p,)), (l.scene_speel_kamer if bewaard else l.scene_kamer, ()), (l.scene_midden, (p,)), (l.scene_speel_knoop if bewaard else l.scene_knoop, ()), (l.scene_eind, (vsync,))): o += b[:f(*a, b)]
    return o
def reken(w):
    """reken.c op deze woorden: (register, waarde)"""
    import ctypes as C; LIB or LIB.append(eigen()); l = LIB[0]; n = C.c_int.in_dll(l, "lijst_n"); n.value = 0; l.reken((C.c_uint32 * len(w))(*w), len(w)); q = ((C.c_uint32 * 2) * 400000).in_dll(l, "lijst")
    return [(q[k][0], q[k][1]) for k in range(n.value)]


def bouw(uit):
    tabel(uit); cc = (os.path.join(os.environ["DJGPP"], "bin", "") if "DJGPP" in os.environ else "") + "i586-pc-msdosdjgpp-"
    subprocess.run([cc + "gcc", "-O2", "-march=pentium", "-fomit-frame-pointer", "-ffast-math", "-std=gnu99", "-I" + uit, "-o", uit + "/kop.exe"] + [os.path.join(R, "pc/koppel", f) for f in ("koppel.c", "scene.c", "reken.c")] + ["-lm"], check=True)
    subprocess.run([cc + "strip", "-o", uit + "/KOP.EXE", uit + "/kop.exe"], check=True); return uit + "/KOP.EXE"


def rom(uit, stand, beelden, klein=False):
    """hetzelfde programma als ROM, zonder DOS (pc/koppel/kaal.asm)"""
    tabel(uit); cc = (os.path.join(os.environ["DJGPP"], "bin", "") if "DJGPP" in os.environ else "") + "i586-pc-msdosdjgpp-"; src = [os.path.join(R, "pc/koppel", f) for f in ("koppel.c", "scene.c", "reken.c")]
    subprocess.run([cc + "gcc", "-O2", "-march=pentium", "-fomit-frame-pointer", "-ffast-math", "-fno-builtin-exit", "-fno-toplevel-reorder", "-std=gnu99", "-DKAAL", "-DGEENTEX"] + ["-DKLEIN"] * klein + ["-DSTAND=%d" % stand, "-DBEELDEN=%d" % beelden, "-nostdlib", "-Wl,-Ttext,0x10000,-e,begin_kaal", "-I" + uit, "-o", uit + "/kaal.o"] + src + ["-lm", "-lgcc", "-lc"], check=True)
    subprocess.run([cc + "objcopy", "-O", "binary", uit + "/kaal.o", uit + "/kop.bin"], check=True); n = uit + "/kop%d.rom" % stand
    subprocess.run(["yasm", "-f", "bin", "-I", uit + "/", "-o", n, os.path.join(R, "pc/koppel/kaal.asm")], check=True); return n


if __name__ == "__main__":
    a = sys.argv[1:] or sys.exit(__doc__); std = os.path.join(R, "pc/koppel/uit")
    if a[0] == "bouw": print(bouw(a[1] if len(a) > 1 else std))
    elif a[0] == "rom": print(rom(a[1], int(a[2]), int(a[3]), a[4:] == ["k"]))
    elif a[0] == "schijf":
        import dos; d = bytearray(open(a[1], "rb").read()); dos.zet(d, "CWSDPMI.EXE", open(a[3], "rb").read()); dos.zet(d, "KOP.EXE", open((a[4] if len(a) > 4 else std) + "/KOP.EXE", "rb").read()); open(a[2], "wb").write(d)
    elif a[0] == "opstart":
        import dos; d = bytearray(open(a[1], "rb").read()); dos.vervang(d, "FDCONFIG.SYS", b"!FILES=20\r\nSHELL=\\KOP.EXE %s\r\n" % " ".join(a[3:]).encode()); open(a[2], "wb").write(d)
    elif a[0] == "qemu":
        import re, tempfile, time, dos; n = int(a[2]) if len(a) > 2 else 2; st = int(a[3]) if len(a) > 3 else 3
        with tempfile.TemporaryDirectory() as d:
            pc = dos.Pc(os.path.abspath(a[1]), verite=d, mb=128)
            try:
                if not pc.wacht(40): sys.exit("DOS start niet")
                pc.typ("kop %d %d\n" % (st, n)); t = time.time(); s = ""
                while time.time() - t < 60 and not re.search("controlesom|KOP: |error", s): time.sleep(.5); s = pc.scherm(); s = s if isinstance(s, str) else "\n".join(s)
            finally: pc.stop()
        print("\n".join(x.rstrip() for x in s.split("\n") if x.strip())); h = 2166136261
        if st == 7:
            for w in K.vemu(stroom(0, 0, 1, None) + [x for i in range(n) for x in stroom(.1 + .002 * i, 0, 1, 1)])[0]: h = (h ^ w) * 16777619 & 0xFFFFFFFF
        elif st == 5:
            for w in [x for i in range(n) for x in K.vemu(stroom(.1 + .002 * i, 0, 1))[0]]: h = (h ^ w) * 16777619 & 0xFFFFFFFF
        else:
          for r, w in [x for i in range(n) for x in K.registers(K.vemu(stroom(.1 + .002 * i))[0])]: h = ((h ^ r) * 16777619 & 0xFFFFFFFF ^ w) * 16777619 & 0xFFFFFFFF
        g = re.search(r"controlesom (\w+)", s); goed = g and int(g[1], 16) == h; print("OK    dezelfde stroom als vemu zelf geeft" if goed else "FOUT  verwacht %08x" % h); sys.exit(not goed)
    elif a[0] == "beeld":
        import numpy as np; from PIL import Image
        w = [x for x in open(a[1]).read().split() if x[0] not in "@/"]; p = float(a[3]) if len(a) > 3 else .1; best = None
        m, _ = K.teken(K.driehoeken(K.registers(K.vemu(stroom(p))[0])))
        for b in (0, V.MAAT * 4096 >> 3):                       # twee beelden: neem dat wat het meest lijkt
            q = np.array([int(x, 16) for x in w[b:b + 76800]], dtype=np.uint64); q = np.stack([q >> np.uint64(s) & np.uint64(0xFFFF) for s in (48, 32, 16, 0)], 1).astype(int).reshape(480, 640)
            q = np.stack([(q >> 11) * 255 // 31, (q >> 5 & 63) * 255 // 63, (q & 31) * 255 // 31], -1); f = np.sqrt(((q - m.astype(float)) ** 2).mean()); best = min(best or (1e9,), (f, b, q), key=lambda x: x[0])
        Image.fromarray(best[2].astype(np.uint8)).save(a[2]); db = 20 * np.log10(255 / best[0]); goed = db > 24
        print("%s beeld van de Voodoo naast het rekenmodel (zonder filter): %.1f dB" % ("OK   " if goed else "FOUT ", db)); sys.exit(not goed)
    else: sys.exit(__doc__)
