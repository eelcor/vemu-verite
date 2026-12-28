#!/usr/bin/env python3
"""Leest de dispatch-tabel uit een Vérité-microcode-ELF en koppelt opdrachtnummers aan symbolen.
Gebruik: uc_table.py bestand.UC [tabeladres]   (standaard: zoek de 'li %224, #...' in Startup)"""
import struct, subprocess, sys
f = sys.argv[1]; b = open(f, 'rb').read()
shoff, = struct.unpack('>I', b[32:36]); shnum, shstr = struct.unpack('>HH', b[48:52])
sh = [struct.unpack('>10I', b[shoff + 40 * i: shoff + 40 * i + 40]) for i in range(shnum)]
nm = lambda s: b[sh[shstr][4] + s[0]: b.index(b'\0', sh[shstr][4] + s[0])].decode()
sec = {nm(s): s for s in sh}
def word(addr):
    for n in ('.text', '.data'):
        s = sec[n]
        if s[3] <= addr < s[3] + s[5]:
            o = s[4] + addr - s[3]; return struct.unpack('>I', b[o:o + 4])[0]
    return None
syms = {}
st, strt = sec['.symtab'], sh[sec['.symtab'][6]]
for q in range(st[5] // 16):
    e = b[st[4] + 16 * q: st[4] + 16 * q + 16]
    n_, val = struct.unpack('>II', e[:8]); name = b[strt[4] + n_: b.index(b'\0', strt[4] + n_)].decode()
    if name and not name.startswith(('.', '_')):
        syms.setdefault(val, name)
if len(sys.argv) > 2:
    tab = int(sys.argv[2], 0)
else:   # zoek li %224 (0x76e0....) in de code: het basisadres van de tabel
    t = sec['.text']; tab = None
    for a in range(t[3], t[3] + t[5], 4):
        w = word(a)
        if w >> 16 == 0x76E0: tab = w & 0xFFFF
lo, hi = sec['.text'][3], sec['.text'][3] + sec['.text'][5]
print("dispatch-tabel op 0x%x" % tab)
i = 0
while True:
    w = word(tab + 4 * i)
    if w is None or not (lo <= w < hi): break
    print("  opdracht %3d (0x%02x) -> 0x%05x  %s" % (i, i, w, syms.get(w, "?")))
    i += 1
