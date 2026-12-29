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
        if (k == 3) glTexSubImage2D(GL_TEXTURE_2D, 0, 4, 2, 8, 3, GL_LUMINANCE, GL_UNSIGNED_BYTE, t + 100);
        glMatrixMode(GL_PROJECTION); glLoadIdentity(); glOrtho(0, b, h, 0, -1, 1); glClear(GL_COLOR_BUFFER_BIT);
        for (i = 0; i < (k == 2 ? 100 : 1); i++) { glBegin(GL_TRIANGLES); glTexCoord2f(0, 0); glVertex2f(8 + i, 8); glTexCoord2f(1, 0); glVertex2f(72 + i, 8); glTexCoord2f(0, 1); glVertex2f(8 + i, 72); glEnd(); }
        gv_beeld_klaar(); gv_wissel(); printf("beeld %d %d\n", gv_woorden(), keren);
    }
    printf("woorden %llu\n", (unsigned long long)gv_tel.woorden); return 0;
}
'''
# Weinig geheugen: 120 texturen van 128 x 128 (32 KB) en kleinere, op een kaart van 4 MB en een van 16 MB, in een vaste maar grillige volgorde
C2 = r'''
#include <GL/gl.h>
#include <stdio.h>
#include <stdlib.h>
#include "gl_verite.h"
uint32_t gv_buffer[GV_VOL + 8192]; void gv_spoel(const uint32_t *w, int n) { while (n--) printf("%08x\n", *w++); }
int main(int c, char **a) {
    static unsigned char t[128 * 128 * 4]; int i, k, x = 1; gv_mb = atoi(a[1]); gv_begin(640, 480); glMatrixMode(GL_PROJECTION); glLoadIdentity(); glOrtho(0, 640, 480, 0, -1, 1); glMatrixMode(GL_MODELVIEW); glLoadIdentity(); glDisable(GL_CULL_FACE);
    for (k = 1; k <= 120; k++) { int b = k % 4 ? 128 : 32; for (i = 0; i < 128 * 128 * 4; i++) t[i] = i & 3 ? i & 1 ? 0 : k >> 5 << 3 : k << 3; glBindTexture(GL_TEXTURE_2D, k); glTexImage2D(GL_TEXTURE_2D, 0, 3, b, b, 0, GL_RGBA, GL_UNSIGNED_BYTE, t); }
    gv_beeld_begin();
    for (i = 0; i < 400; i++) {
        x = (x * 1103515245 + 12345) & 0x7fffffff; k = (i & 1 ? x >> 16 : x >> 16 & 7) % 120 + 1; glBindTexture(GL_TEXTURE_2D, k); fflush(stdout);
        glBegin(GL_TRIANGLES); glTexCoord2f(0, 0); glVertex2f(8, 8); glTexCoord2f(1, 0); glVertex2f(72, 8); glTexCoord2f(0, 1); glVertex2f(8, 72); glEnd(); printf("bind %d\n", k);
    }
    gv_wissel(); printf("weggezet %u over %d\n", gv_tel.weggezet, gv_over()); return 0;
}
'''
# Wit als eerste kleur, met vermenigvuldigen aan: ook die kleur moet verstuurd worden, elk beeld opnieuw
C3 = r'''
#include <GL/gl.h>
#include <stdio.h>
#include "gl_verite.h"
uint32_t gv_buffer[GV_VOL + 8192]; void gv_spoel(const uint32_t *w, int n) { while (n--) printf("%08x\n", *w++); }
int main(void) {
    static unsigned char t[16 * 16 * 4]; int i; for (i = 0; i < 16 * 16 * 4; i++) t[i] = 255; gv_begin(640, 480); glMatrixMode(GL_PROJECTION); glLoadIdentity(); glOrtho(0, 640, 480, 0, -1, 1); glMatrixMode(GL_MODELVIEW); glLoadIdentity();
    glDisable(GL_CULL_FACE); glTexEnvf(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE); glBindTexture(GL_TEXTURE_2D, 5); glTexImage2D(GL_TEXTURE_2D, 0, 3, 16, 16, 0, GL_RGBA, GL_UNSIGNED_BYTE, t);
    for (i = 0; i < 2; i++) { gv_beeld_begin(); glColor4f(1, 1, 1, 1); glBegin(GL_TRIANGLES); glTexCoord2f(0, 0); glVertex2f(8, 8); glTexCoord2f(1, 0); glVertex2f(72, 8); glTexCoord2f(0, 1); glVertex2f(8, 72); glEnd(); gv_wissel(); }
    return 0;
}
'''
def wit(d, bouw):
    bouw("k", C3); w = subprocess.run([d + "/k"], capture_output=True, text=True, check=True).stdout.split(); return sum(a == "00001013" and b == "ffffffff" for a, b in zip(w, w[1:]))
def weinig(d, bouw):
    bouw("w", C2)
    for mb in (4, 16):
        uit = subprocess.run([d + "/w", str(mb)], capture_output=True, text=True, check=True).stdout.split("\n"); w = [int(r, 16) for r in uit if len(r) == 8 and " " not in r]
        binden = [int(r[5:]) for r in uit if r.startswith("bind")]; weggezet, over = [int(x) for x in uit[-2].split()[1::2]]; m = {}; gezien = []; top = 0; i = 0; vol = {19 << 16 | 24: 19}
        while i < len(w):
            if w[i] == 10:
                n = w[i + 3] // 4 * w[i + 4]
                for k in range(n): m[w[i + 1] + 4 * k] = w[i + 5 + k]                          # deze texturen zijn aaneengesloten
                top = max(top, w[i + 1] + 4 * n); i += 5 + n
            elif w[i] == 0x4000: a, n = w[i + 1], ((w[i + 3] >> 16) + 1) * ((w[i + 3] & 0xFFFF) + 1) // 2; gezien.append({m.get(a + 4 * k) for k in range(n)}); i += 6
            elif w[i] >> 12 == 1: i += 2
            else: i += vol.get(w[i], 1)
        p = lambda k: ((k & 31) << 11 | k >> 5) * 0x10001; reeks = [k for j, k in enumerate(binden) if j == 0 or binden[j - 1] != k]
        toets("%d MB: elke driehoek vindt zijn eigen textuur" % mb, gezien == [{p(k)} for k in reeks]); toets("%d MB: binnen de kaart, %d keer gewisseld" % (mb, weggezet), top <= mb << 20 and (weggezet > 0) == (mb == 4))
def toets(naam, goed):
    global n, fout; n += 1; fout += not goed; print(("ok   " if goed else "FOUT ") + naam)
def main():
    d = tempfile.mkdtemp(); inc = d + "/inc"; os.makedirs(inc); os.symlink(R + "/riscv/libc/GL", inc + "/GL")
    def bouw(n, c): open(d + "/%s.c" % n, "w").write(c); subprocess.run([os.environ.get("CC", "cc"), "-O1", "-w", "-DGV_FIFO", "-I" + inc, "-I" + R + "/riscv", "-o", d + "/" + n, d + "/%s.c" % n, R + "/riscv/gl_verite.c", "-lm"], check=True)
    bouw("t", C); weinig(d, bouw); toets("wit als eerste kleur wordt elk beeld verstuurd", wit(d, bouw) == 2)
    rauw = bytearray((i * 37 + (i >> 8) * 11) & 255 for i in range(64 * 64 * 4)); rauw[3::4] = b"\xff" * 4096
    for b, h in ((640, 480), (320, 200)):
        uit = subprocess.run([d + "/t", str(b), str(h)], capture_output=True, text=True, check=True).stdout.split("\n"); beelden, w = [], []
        for r in uit:
            if r.startswith("beeld"): beelden.append(w); w = []
            elif len(r) == 8: w.append(int(r, 16))
        naam = "%dx%d: " % (b, h); v = (b * h * 2 + 4095) & ~4095; adres = [0x100000 + k * v for k in range(3)]
        i = beelden[0].index(10); kop, px = beelden[0][i + 1:i + 5], beelden[0][i + 5:i + 5 + 2048]; p = lambda k: rauw[4 * k] >> 3 << 11 | rauw[4 * k + 1] >> 2 << 5 | rauw[4 * k + 2] >> 3
        toets(naam + "textuur 565 via de FIFO", kop[1:] == [128, 128, 64] and px == [p(2 * k) << 16 | p(2 * k + 1) for k in range(2048)])
        w = beelden[1]; i = w.index(10); basis = w[i + 1]; t8 = bytearray(rauw[:512])
        for j in range(3): t8[(2 + j) * 32 + 4:(2 + j) * 32 + 12] = rauw[8 * j:8 * j + 8]
        toets(naam + "textuur van 8 bits, pas verstuurd bij gebruik", w.count(10) == 1 and w[i + 2:i + 5] == [32, 32, 16] and struct.pack(">128I", *w[i + 5:i + 133]) == bytes(t8))
        w = beelden[3]; i = w.index(10); toets(naam + "deel van een textuur die al op de kaart staat", w[i:i + 5] == [10, basis + 2 * 32 + 4, 32, 8, 3] and struct.pack(">6I", *w[i + 5:i + 11]) == bytes(rauw[100:124]))
        toets(naam + "drie beelden om de beurt", [x[-1] for x in beelden] == [x[1] for x in beelden] == [adres[0], adres[1], adres[2], adres[0]] and all(x[0] == 0x1004 for x in beelden))
        toets(naam + "melden, wachten, wisselen", all(x[-4:-1] == [8, 6, 4] for x in beelden) if b != 320 else all(x[-6:] == [8, 6, 5, 0, x[-1], x[-1]] for x in beelden))
        k = beelden[0].index(19 << 16 | 24); f = struct.unpack("<18f", struct.pack("<18I", *beelden[0][k + 1:k + 19])); toets(naam + "hoekpunten", all(abs(f[j] - g) < 1e-2 for j, g in ((0, 8), (1, 8), (6, 72), (7, 8), (12, 8), (13, 72), (9, 1), (16, 1))))
        toets(naam + "tussendoor versturen", len(beelden[2]) > 1900 and beelden[2].count(19 << 16 | 24) == 100)
    print("%d toetsen, %d fouten" % (n, fout)); sys.exit(fout > 0)
if __name__ == "__main__": main()
