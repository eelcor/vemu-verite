#!/usr/bin/env python3
"""pc_demo - het x86-programma pc/demo.asm bouwen en draaien in QEMU; vemu tekent wat het naar de kaart stuurt.

Gebruik: python3 tools/pc_demo.py uit.png|uit.gif [--beelden n]      beeld n-1, of alle beelden als GIF
         python3 tools/pc_demo.py --rom demo.rom|demo.hex [--stop n]         alleen de ROM bouwen, voor de z86 (--stop: ophouden na n beelden)
Vereist yasm, en voor het draaien qemu-system-i386, numpy en Pillow. QEMU kent de kaart niet: het programma schrijft dan in gewoon geheugen.
"""
import argparse, json, os, shutil, socket, struct, subprocess, sys, tempfile, time
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(R, "tools"))
import vasm
VEN, REG, KADERS, KADER, WOORDEN = 0x01000000, 0x02000000, 0x100000, 320 * 240 * 2, 23


def rom(**keuzes):
    """Vertaalt microcode en programma; geeft de ROM van 64 KB."""
    w, _ = vasm.assemble(open(os.path.join(R, "microcode", "tnl.s")).read())
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, "tnl.bin"), "wb").write(b"".join(w.get(a, 0).to_bytes(4, "big") for a in range(0x100, max(w) + 4, 4)))
        shutil.copy(os.path.join(R, "pc", "demo.asm"), d)
        subprocess.run(["yasm", "-f", "bin", *("-D%s=%d" % q for q in keuzes.items()), "-o", "demo.rom", "demo.asm"], cwd=d, check=True)
        b = open(os.path.join(d, "demo.rom"), "rb").read()
    assert len(b) == 65536
    return b


TOETSEN = [("s", True), ("right", True), ("right", False), ("up", True)]     # de test; tb_pc +toetsen stuurt dezelfde codes


def qemu(beelden, toetsen=False):
    """Draait de droge versie; geeft het geheugen van de kaart (0-1 MB, big-endian zoals de chip het ziet) en de woorden per beeld."""
    with tempfile.TemporaryDirectory(dir="/tmp") as d:             # kort pad: een socketnaam mag niet lang zijn
        p = lambda x: os.path.join(d, x)
        open(p("rom"), "wb").write(rom(DROOG=beelden, **({"TOETSTEST": 1} if toetsen else {})))
        q = subprocess.Popen(["qemu-system-i386", "-M", "pc", "-cpu", "pentium", "-m", "64", "-bios", p("rom"), "-display", "none", "-nic", "none", "-qmp", "unix:%s,server=on,wait=off" % p("s"), "-no-reboot"], stderr=subprocess.DEVNULL)
        try:
            for _ in range(100):
                if os.path.exists(p("s")): break
                time.sleep(.05)
            s = socket.socket(socket.AF_UNIX); s.connect(p("s")); s.settimeout(10); f = s.makefile("rw"); f.readline()
            def zeg(wat, **arg):
                f.write(json.dumps({"execute": wat, "arguments": arg}) + "\n"); f.flush()
                while True:
                    r = json.loads(f.readline())
                    if "error" in r: raise SystemExit("QEMU: " + r["error"]["desc"])
                    if "return" in r: return r["return"]
            zeg("qmp_capabilities")
            if toetsen: time.sleep(.5); zeg("input-send-event", events=[{"type": "key", "data": {"down": neer, "key": {"type": "qcode", "data": t}}} for t, neer in TOETSEN])
            for _ in range(200):
                t = zeg("human-monitor-command", **{"command-line": "info registers"})
                if "HLT=1" in t: break
                time.sleep(.05)
            else: raise SystemExit("het programma stopt niet in QEMU:\n" + t)
            zeg("pmemsave", val=VEN, size=0x100000, filename=p("ven")); zeg("pmemsave", val=REG, size=0x8000, filename=p("reg"))
            ven, reg = open(p("ven"), "rb").read(), open(p("reg"), "rb").read()
        finally: q.terminate(); q.wait()
    # Zonder kaart draait niemand de bytes om. De microcode ging er als bytes in, de rest als hele woorden.
    w = struct.unpack("<%dI" % (len(ven) // 4), ven); eind = 0x100 + len(ucode())
    ram = ven[:eind] + struct.pack(">%dI" % (len(w) - eind // 4), *w[eind // 4:])
    f = struct.unpack("<%dI" % (WOORDEN * beelden), reg[:4 * WOORDEN * beelden])
    return ram, [list(f[k * WOORDEN:(k + 1) * WOORDEN]) for k in range(beelden)]


def ucode():
    w, _ = vasm.assemble(open(os.path.join(R, "microcode", "tnl.s")).read()); return bytes(max(w) + 4 - 0x100)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("uit", nargs="?"); ap.add_argument("--beelden", type=int, default=0); ap.add_argument("--rom"); ap.add_argument("--stop", type=int, default=0); ap.add_argument("--wisseltest", action="store_true"); ap.add_argument("--toetstest", action="store_true")
    a = ap.parse_args()
    if a.rom:
        b = rom(**({"WISSELTEST": 1} if a.wisseltest else {**({"BEELDEN": a.stop} if a.stop else {}), **({"TOETSTEST": 1} if a.toetstest else {})}))         # .hex: regels van 16 bytes voor $readmemh, laagste adres rechts
        open(a.rom, "wb").write("".join(b[k:k + 16][::-1].hex() + "\n" for k in range(0, len(b), 16)).encode() if a.rom.endswith(".hex") else b)
    if not a.uit: return
    import numpy as np; from PIL import Image; import tnl_demo
    lus = a.uit.endswith(".gif"); n = a.beelden or (128 if lus else 10); ram, f = qemu(n); beelden = []
    for k in range(0 if lus else n - 1, n):
        m, _ = tnl_demo.vemu(ram, f[k], 1, ((KADERS + k % 2 * KADER, KADER),)); q = np.frombuffer(m, ">u2").reshape(240, 320).astype(np.uint32)
        beelden.append(Image.fromarray(np.stack([(q >> 11) * 255 // 31, (q >> 5 & 63) * 255 // 63, (q & 31) * 255 // 31], -1).astype(np.uint8)))
    beelden[0].save(a.uit, **({"save_all": True, "append_images": beelden[1:], "duration": 50, "loop": 0} if lus else {}))
    print("%d beeld(en) -> %s" % (len(beelden), a.uit))


if __name__ == "__main__":
    main()
