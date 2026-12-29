/* Proef van de Voodoo 2 en de Vérité naast de RISC-V op de 1768, of in simulatie van het hele bord: een kamer van muren met twee texturen per muur, eerst omgerekend door de
 * processor en dan door de Vérité (microcode/muur.s). Zonder driverbestanden en zonder Quake. Beide beelden moeten op een paar punten na gelijk zijn. Zie tools/rv1768.py toets2. */
#include <GL/gl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include "bord.h"
#include "bord_1768.h"
#include "gl_voodoo2.h"
#include "v2_dos.h"
#define N 60
static int slecht; static uint32_t hand[N]; static float V[N][4][7]; static uint16_t een[384][512];
void bord_stil(void) {}                                                          /* het beeld blijft staan voor de host */
static void meld(int goed, const char *s) { printf("%s%s\n", goed ? "OK    " : "FOUT  ", s); slecht += !goed; }
/* het geheugen van de kaart lezen: het zichtbare beeld, twee punten per woord, regels van 2048 bytes */
static void wissel(void) { v2_wissel(); v2_rust(); while (v2_kaart[0] >> 28 & 7) ; }
static void texturen(void) {
    static uint8_t t[64 * 64 * 4]; int n, l, i;
    for (n = 1; n <= 2; n++) { glBindTexture(GL_TEXTURE_2D, n); for (l = 0; 64 >> l; l++) { int b = 64 >> l; for (i = 0; i < b * b; i++) { int x = (i % b) << l, y = (i / b) << l, a = (x >> 4 ^ y >> 4) & 1; t[4 * i] = a ? 230 : 70; t[4 * i + 1] = n == 1 ? 60 + x * 2 : 150; t[4 * i + 2] = n == 1 ? 90 : 60 + y * 2; t[4 * i + 3] = 255; }
        glTexImage2D(GL_TEXTURE_2D, l, 3, b, b, 0, GL_RGBA, GL_UNSIGNED_BYTE, t); } glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_NEAREST); glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR); }
    glBindTexture(GL_TEXTURE_2D, 10); for (i = 0; i < 128 * 128; i++) { int x = i % 128 - 64, y = i / 128 - 64, q = (x * x + y * y) / 32; t[i] = q > 200 ? 200 : q; }     /* Quake bewaart de belichting omgekeerd */
    glTexImage2D(GL_TEXTURE_2D, 0, 1, 128, 128, 0, GL_LUMINANCE, GL_UNSIGNED_BYTE, t); glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR); glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
}
static void muren(void) {                                                       /* een ring van vakken rond het oog, in drie rijen */
    int i, k; for (i = 0; i < N; i++) for (k = 0; k < 4; k++) { float a = (i % 20 + (k == 1 || k == 2)) * 6.2831853f / 20, *p = V[i][k], r = 200 + 40 * (i % 3); p[0] = cos(a) * r; p[1] = sin(a) * r; p[2] = (i / 20 - 1.5f + (k >> 1)) * 110;
        p[3] = (k == 1 || k == 2) * 1.5f + 3; p[4] = (k >> 1) * 1.5f - 2; p[5] = .1f + .8f * (k == 1 || k == 2); p[6] = .1f + .8f * (k >> 1); hand[i] = 0; }
    for (i = 0; i < N; i++) hand[i] = v2_poly(V[i][0], 4, 1 + (i & 1));
}
static void teken(float draai) {
    int i; glMatrixMode(GL_PROJECTION); glLoadIdentity(); glFrustum(-4, 4, -3, 3, 4, 4096); glMatrixMode(GL_MODELVIEW); glLoadIdentity(); glRotatef(-90, 1, 0, 0); glRotatef(90, 0, 0, 1); glRotatef(-10, 0, 1, 0); glRotatef(draai, 0, 0, 1);
    glEnable(GL_DEPTH_TEST); glDepthFunc(GL_LEQUAL); glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT); for (i = 0; i < N; i++) v2_muur(V[i][0], 4, hand[i], 1 + (i & 1), 10); v2_stort();
}
static uint32_t beeld(int vergelijk, int *ver, int *ergst) {
    int x, y, k; uint32_t s = 0, w = 0; *ver = *ergst = 0;
    for (y = 0; y < 384; y += 4) for (x = 0; x < 512; x++) { uint16_t c; if (!(x & 1)) w = v2_kaart[(0x400000 + y * 2048 + x * 2) / 4]; c = x & 1 ? w >> 16 : w; s = s * 31 + c;
        if (vergelijk) { int d[3] = { (c >> 11) - (een[y][x] >> 11), (c >> 5 & 63) - (een[y][x] >> 5 & 63), (c & 31) - (een[y][x] & 31) }; if (c != een[y][x]) ++*ver; for (k = 0; k < 3; k++) if (abs(d[k]) > *ergst) *ergst = abs(d[k]); } else een[y][x] = c; }
    return s;
}
int main(void) {
    char r[110]; int ver, erg, kleur, i; uint32_t s; uint64_t u;
    printf("RISC-V met Voodoo 2 en Verite: proef\n"); v2_open(512, 384, 16); sprintf(r, "Voodoo 2 en Verite gevonden, %d MB", vrt_mb); meld(vrt_mb >= 4, r);
    texturen(); muren(); for (kleur = 1, i = 0; i < N; i++) kleur &= hand[i] != 0; meld(kleur, "alle muren staan in het geheugen van de Verite");
    i = vrt_mb; vrt_mb = 0; teken(18); u = bord_us(); teken(18); wissel(); u = bord_us() - u; s = beeld(0, &ver, &erg); { static uint8_t g[8192]; for (kleur = 0, ver = 0; ver < 384; ver += 4) for (erg = 0; erg < 512; erg++) { int c = een[ver][erg]; if (!(g[c >> 3] >> (c & 7) & 1)) { g[c >> 3] |= 1 << (c & 7); kleur++; } } }
    sprintf(r, "door de processor: %d muren, %d kleuren, %u us, som %08x", (int)v2_tel.muren, kleur, (unsigned)u, (unsigned)s); meld(kleur > 300 && v2_tel.muren == 36 /* twee beelden met elk 18 zichtbare muren */, r);
    vrt_mb = i; u = bord_us(); teken(18); wissel(); u = bord_us() - u; s = beeld(1, &ver, &erg);
    sprintf(r, "door de Verite: %d muren, %d woorden, %u us, %d punten anders, hooguit %d stappen", (int)v2_tel.vrt_muren, (int)v2_tel.vrt_woorden, (unsigned)u, ver, erg); meld(v2_tel.vrt_muren == N /* de Vérité krijgt ze allemaal en gooit zelf weg */ && ver < 1500, r);
    printf("%s, %d fouten\nKLAAR\n", slecht ? "NIET GOED" : "ALLES GOED", slecht); return slecht;
}
