#!/usr/bin/env python3
"""uc_patch - zet eigen routines (microcode/*.s) in een LOKALE kopie van de microcode.

Gebruik: python3 tools/uc_patch.py drv/V20002D.UC drv/V20002D_snel.UC     (snelblt.s: plaatjes en video)
         python3 tools/uc_patch.py drv/V2000GL.UC drv/V2000GL_snel.UC     (snellijn.s: gladde lijnen;
                                                                          uc_plan: driehoeken in snellere volgorde)

De uitvoer bevat microcode van Rendition: alleen lokaal gebruiken, niet verspreiden. Dit script en de bronnen in
microcode/ bevatten zelf geen code van Rendition. Een patch hoort bij precies één versie; de som van het
bestand bepaalt daarom welke routine erin gaat.
"""
import hashlib
import os
import struct
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import uc_plan
import vasm

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BEKEND = {                                              # SHA-256 van het origineel (rv2200-nt5) -> eigen routine
    "00ded90de57169663b421335c5f85ac98f0aa40d036c6f19b13202cf589403f2": "snelblt.s",     # V20002D.UC
    "23357718949a6aa819fa79f0800933909a7ebdacd09138a2cc3e3d8d91b65c03": "snellijn.s",    # V2000GL.UC
}

# Begin van de voorbereiding per hoekpuntformaat in V2000GL.UC; uc_plan zet die blokken in een snellere volgorde.
DRIEHOEKEN = (0xAB94, 0xAC44, 0xAD54, 0xAE74, 0xB394, 0xB4C4, 0xB604, 0xB6E4, 0xBB94, 0xBCD4, 0xBDD4, 0xC394,
              0xC4F4, 0xC634, 0xCB94, 0xCD34, 0xCE94, 0xD394, 0xD544, 0xDB94, 0xDCD4, 0xDE94, 0xE394, 0xE564)


def segmenten(elf):
    if elf[:6] != b"\x7fELF\x01\x02":
        raise ValueError("geen big-endian ELF32-bestand")
    phoff, = struct.unpack(">I", elf[28:32])
    size, num = struct.unpack(">HH", elf[42:46])
    segs = [struct.unpack(">8I", elf[phoff + i * size:phoff + i * size + 32]) for i in range(num)]
    return [(off, va, filesz) for typ, off, va, _, filesz, *_ in segs if typ == 1]


def lees(elf, a):
    """Het woord op adres a."""
    for off, va, filesz in segmenten(elf):
        if va <= a and a + 4 <= va + filesz:
            return struct.unpack(">I", elf[off + a - va:off + a - va + 4])[0]
    raise ValueError("adres %#x ligt buiten het bestand" % a)


def patch(elf, words):
    """Schrijft {adres: woord} in de geladen segmenten van een big-endian ELF32-bestand."""
    out, segs = bytearray(elf), segmenten(elf)
    for a, w in words.items():
        for off, va, filesz in segs:
            if va <= a and a + 4 <= va + filesz:
                out[off + a - va:off + a - va + 4] = struct.pack(">I", w)
                break
        else:
            raise ValueError("adres %#x ligt buiten het bestand" % a)
    return bytes(out)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    src, dst = sys.argv[1:]
    elf = open(src, "rb").read()
    asm = BEKEND.get(hashlib.sha256(elf).hexdigest())
    if not asm:
        sys.exit("%s is geen versie waarvoor een patch bestaat; er is niets geschreven" % src)
    if os.path.realpath(src) == os.path.realpath(dst):
        sys.exit("kies een andere naam voor de uitvoer; het origineel blijft ongewijzigd")
    words, _ = vasm.assemble(open(os.path.join(R, "microcode", asm)).read())
    if asm == "snellijn.s":
        blokken = uc_plan.patch_blokken(lambda a: lees(elf, a), DRIEHOEKEN)
        assert not set(blokken) & set(words)
        words = {**words, **blokken}
        asm += " + %d driehoekblokken" % len(DRIEHOEKEN)
    open(dst, "wb").write(patch(elf, words))
    print("%s: %d woorden gezet -> %s (alleen lokaal gebruiken)" % (asm, len(words), dst))


if __name__ == "__main__":
    main()
