#!/usr/bin/env python3
"""Telt waar Quake op RISC-V zijn instructies aan besteedt: per functie en per soort. Gebruik: profiel.py <map> <elf> [opties van Quake]"""
import collections, os, struct, subprocess, sys
import bouw
H = os.path.dirname(os.path.abspath(__file__))


def soort(c):
    o, f7 = c & 127, c >> 25
    if o in (3,): return "laden"
    if o == 35: return "opslaan"
    if o == 7: return "laden float" if c >> 12 & 7 == 2 else "laden double"
    if o == 39: return "opslaan float" if c >> 12 & 7 == 2 else "opslaan double"
    if o in (0x43, 0x47, 0x4B, 0x4F): return "maal-plus float" if not f7 & 3 else "maal-plus double"
    if o == 0x53:
        k = {0: "plus/min", 1: "plus/min", 2: "maal", 3: "delen", 11: "wortel"}.get(f7 >> 2, "omzetten en vergelijken"); return k + (" double" if f7 & 3 else " float")
    if o == 99: return "sprong op voorwaarde"
    if o in (0x67, 0x6F): return "sprong"
    if o == 51 and f7 == 1: return "maal geheel" if c >> 12 & 7 < 4 else "delen geheel"
    return "geheel"


def main():
    d, elf = sys.argv[1:3]; so = os.path.abspath(d) + "/profiel.so"
    glib = subprocess.run(["pkg-config", "--cflags", "glib-2.0"], capture_output=True, text=True).stdout.split(); inc = "/opt/homebrew/include" if os.path.exists("/opt/homebrew/include/qemu-plugin.h") else "/usr/include"
    subprocess.run(["cc", "-O2", "-w", "-shared", "-fPIC", *(["-undefined", "dynamic_lookup"] if sys.platform == "darwin" else []), *glib, "-I" + inc, "-o", so, H + "/profiel.c"], check=True)
    r = subprocess.run([H + "/draai.sh", d, "-stop", *sys.argv[3:], "+timedemo", "demo1"], env={**os.environ, "ELF": elf, "PLUGIN": "%s,uit=%s/profiel.bin" % (so, os.path.abspath(d))}, capture_output=True, text=True, timeout=300)
    b = open(d + "/profiel.bin", "rb").read(); n = len(b) // 12; tel = struct.unpack("<%dQ" % n, b[:8 * n]); code = struct.unpack("<%dI" % n, b[8 * n:])
    nm = [l.split() for l in subprocess.run([bouw.LL + "/llvm-nm", "-n", d + "/" + elf], capture_output=True, text=True).stdout.split("\n")]; nm = [(int(x[0], 16), x[2]) for x in nm if len(x) == 3 and x[1] in "tT"]
    per, srt, k = collections.Counter(), collections.Counter(), -1
    for i in range(n):
        a = 0x80000000 + 4 * i
        while k + 1 < len(nm) and nm[k + 1][0] <= a: k += 1
        if tel[i]: per[nm[k][1]] += tel[i]; srt[soort(code[i])] += tel[i]
    s = sum(tel); print([l for l in (r.stdout + r.stderr).split("\n") if "fps" in l]); print("%.0f miljoen instructies" % (s / 1e6))
    for t in (per, srt): print("\n".join("%6.1f%%  %s" % (100 * v / s, x) for x, v in t.most_common(22)) + "\n")


if __name__ == "__main__": main()
