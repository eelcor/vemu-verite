#!/usr/bin/env python3
"""Haalt een bestand (standaard QUAKE/ID1/PAK0.PAK) uit de tweede partitie van een eigen schijfbeeld. Gebruik: pak_uit_schijf.py schijf.img uit.pak [pad]"""
import struct, sys


def lees(d, pad, deel=1):
    q = 446 + 16 * deel; b = struct.unpack("<I", d[q + 8:q + 12])[0] * 512; s = d[b:]
    bps, spc, res, nf, nr = struct.unpack("<HBHBH", s[11:19]); spf = struct.unpack("<H", s[22:24])[0]; fat = res * bps; wortel = fat + nf * spf * bps; data = wortel + nr * 32
    def keten(c):
        r = b""
        while 2 <= c < 0xFFF8: r += s[data + (c - 2) * spc * bps:data + (c - 1) * spc * bps]; c = struct.unpack("<H", s[fat + 2 * c:fat + 2 * c + 2])[0]
        return r
    m = s[wortel:data]
    for n in pad.upper().split("/"):
        a, _, e = n.partition("."); k = (a.ljust(8) + e.ljust(3)).encode()
        x = next((m[i:i + 32] for i in range(0, len(m), 32) if m[i:i + 11] == k), None)
        if x is None: raise SystemExit(n + ": niet gevonden")
        m = keten(struct.unpack("<H", x[26:28])[0]); lang = struct.unpack("<I", x[28:32])[0]
    return m[:lang]


if __name__ == "__main__":
    if len(sys.argv) < 3: raise SystemExit(__doc__)
    r = lees(open(sys.argv[1], "rb").read(), sys.argv[3] if len(sys.argv) > 3 else "QUAKE/ID1/PAK0.PAK"); open(sys.argv[2], "wb").write(r); print(len(r), "bytes")
