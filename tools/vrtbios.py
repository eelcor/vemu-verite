#!/usr/bin/env python3
"""Assembleert pc/vrtbios.asm (yasm) en maakt de som van alle bytes nul, zoals een BIOS het van een ROM verwacht. Gebruik: vrtbios.py uit.rom"""
import os, subprocess, sys

R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


def maak(uit):
    subprocess.run(["yasm", "-f", "bin", "-o", uit, os.path.join(R, "pc", "vrtbios.asm")], check=True)
    d = bytearray(open(uit, "rb").read())
    assert d[:2] == b"\x55\xaa" and len(d) == d[2] * 512
    d[-1] = -sum(d[:-1]) & 255
    open(uit, "wb").write(d)
    return bytes(d)


if __name__ == "__main__":
    print("%s: %d bytes" % (sys.argv[1], len(maak(sys.argv[1]))))
