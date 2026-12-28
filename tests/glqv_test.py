#!/usr/bin/env python3
"""Toetst de FIFO-kant van de tekenlaag (riscv/gl_verite.c met GV_FIFO, zoals GLQuake voor DOS hem gebruikt) op deze computer: textuur via opdracht 10,
hoekpunten, het beeld wisselen met drie beelden, en dat het tussendoor versturen niets verandert. Zonder driver, Quake of DOS."""
import os, struct, subprocess, sys, tempfile
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); fout = 0; n = 0
C = r'''
#include <GL/gl.h>
#include <stdio.h>
#include <stdlib.h>
#include "gl_verite.h"
uint32_t gv_buffer[GV_VOL + 8192]; static int keren;
void gv_spoel(const uint32_t *w, int n) { keren++; while (n--) printf("%08x\n", *w++); }
int main(int c, char **a) {
    static unsigned char t[64 * 64 * 4]; int b = atoi(a[1]), h = atoi(a[2]), i, k; for (i = 0; i < 64 * 64 * 4; i++) t[i] = i * 37 + (i >> 8) * 11;
    gv_begin(b, h); glMatrixMode(GL_MODELVIEW); glLoadIdentity(); glDisable(GL_CULL_FACE); glBindTexture(GL_TEXTURE_2D, 5);
    for (k = 0; k < 4; k++) {
        gv_beeld_begin();
        if (k == 0) { for (i = 3; i < 64 * 64 * 4; i += 4) t[i] = 255; glTexImage2D(GL_TEXTURE_2D, 0, 3, 64, 64, 0, GL_RGBA, GL_UNSIGNED_BYTE, t); }
        if (k == 1) { glBindTexture(GL_TEXTURE_2D, 6); glTexImage2D(GL_TEXTURE_2D, 0, GL_LUMINANCE, 32, 16, 0, GL_LUMINANCE, GL_UNSIGNED_BYTE, t); glTexSubImage2D(GL_TEXTURE_2D, 0, 4, 2, 8, 3, GL_LUMINANCE, GL_UNSIGNED_BYTE, t); }
        glMatrixMode(GL_PROJECTION); glLoadIdentity(); glOrtho(0, b, h, 0, -1, 1); glClear(GL_COLOR_BUFFER_BIT);
        for (i = 0; i < (k == 2 ? 100 : 1); i++) { glBegin(GL_TRIANGLES); glTexCoord2f(0, 0); glVertex2f(8 + i, 8); glTexCoord2f(1, 0); glVertex2f(72 + i, 8); glTexCoord2f(0, 1); glVertex2f(8 + i, 72); glEnd(); }
        gv_beeld_klaar(); gv_wissel(); printf("beeld %d %d\n", gv_woorden(), keren);
    }
    printf("woorden %llu\n", (unsigned long long)gv_tel.woorden); return 0;
}
'''
def toets(naam, goed):
    global n, fout; n += 1; fout += not goed; print(("ok   " if goed else "FOUT ") + naam)
def main():
    d = tempfile.mkdtemp(); open(d + "/t.c", "w").write(C); inc = d + "/inc"; os.makedirs(inc); os.symlink(R + "/riscv/libc/GL", inc + "/GL")
    subprocess.run([os.environ.get("CC", "cc"), "-O1", "-w", "-DGV_FIFO", "-I" + inc, "-I" + R + "/riscv", "-o", d + "/t", d + "/t.c", R + "/riscv/gl_verite.c", "-lm"], check=True)
    rauw = bytearray((i * 37 + (i >> 8) * 11) & 255 for i in range(64 * 64 * 4)); rauw[3::4] = b"\xff" * 4096
    for b, h in ((640, 480), (320, 200)):
        uit = subprocess.run([d + "/t", str(b), str(h)], capture_output=True, text=True, check=True).stdout.split("\n"); beelden, w = [], []
        for r in uit:
            if r.startswith("beeld"): beelden.append(w); w = []
            elif len(r) == 8: w.append(int(r, 16))
        naam = "%dx%d: " % (b, h); v = (b * h * 2 + 4095) & ~4095; adres = [0x100000 + k * v for k in range(3)]
        i = beelden[0].index(10); kop, px = beelden[0][i + 1:i + 5], beelden[0][i + 5:i + 5 + 2048]; p = lambda k: rauw[4 * k] >> 3 << 11 | rauw[4 * k + 1] >> 2 << 5 | rauw[4 * k + 2] >> 3
        toets(naam + "textuur 565 via de FIFO", kop[1:] == [128, 128, 64] and px == [p(2 * k) << 16 | p(2 * k + 1) for k in range(2048)])
        w = beelden[1]; i = w.index(10); basis = w[i + 1]; toets(naam + "textuur van 8 bits", w[i + 2:i + 5] == [32, 32, 16] and struct.pack(">128I", *w[i + 5:i + 133]) == bytes(rauw[:512]))
        i += 133; toets(naam + "deel van een textuur", w[i:i + 5] == [10, basis + 2 * 32 + 4, 32, 8, 3] and struct.pack(">6I", *w[i + 5:i + 11]) == bytes(rauw[:24]))
        toets(naam + "drie beelden om de beurt", [x[-1] for x in beelden] == [x[1] for x in beelden] == [adres[0], adres[1], adres[2], adres[0]] and all(x[0] == 0x1004 for x in beelden))
        toets(naam + "melden, wachten, wisselen", all(x[-4:-1] == [8, 6, 4] for x in beelden) if b != 320 else all(x[-6:] == [8, 6, 5, 0, x[-1], x[-1]] for x in beelden))
        k = beelden[0].index(19 << 16 | 24); f = struct.unpack("<18f", struct.pack("<18I", *beelden[0][k + 1:k + 19])); toets(naam + "hoekpunten", all(abs(f[j] - g) < 1e-2 for j, g in ((0, 8), (1, 8), (6, 72), (7, 8), (12, 8), (13, 72), (9, 1), (16, 1))))
        toets(naam + "tussendoor versturen", len(beelden[2]) > 1900 and beelden[2].count(19 << 16 | 24) == 100)
    print("%d toetsen, %d fouten" % (n, fout)); sys.exit(fout > 0)
if __name__ == "__main__": main()
