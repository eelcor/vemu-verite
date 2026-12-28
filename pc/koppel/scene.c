/* scene.c - de proefscene van tools/koppel_demo.py in C: een kamer met een draaiende knoop, als opdrachten voor microcode/koppel.s.
 * De punten staan vast en worden een keer gemaakt; per beeld veranderen alleen de twee matrices en het licht. */
#include <math.h>
#include "koppel.h"
#include "tabel.h"                                                       /* gemaakt door tools/koppel_dos.py */
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif
static uint32_t *o; int scene_kort;
static void f(double x) { union { float f; uint32_t u; } v; v.f = (float)x; *o++ = v.u; }
static void w(uint32_t x) { *o++ = x; }
static void door(int n) { w(2 | (uint32_t)n << 9); }                    /* n registers, elk met reg() */
static void reg(uint32_t r, uint32_t d) { w(r | 1u << 24); w(d); }

static void vak(double p[4][5], int om) { int i, j; w(1 | 4 << 8 | (uint32_t)(HERHAAL | KEER | scene_kort) << 24); for (i = 0; i < 4; i++) for (j = 0; j < 5; j++) f(p[om ? 3 - i : i][j]); }
int scene_kamer(uint32_t *uit) {
    static const int H[4][2] = { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } }; int i, j, k, m, t; double p[4][5]; o = uit;
    door(2); reg(0x30C, 0); reg(0x104, ALLEENTEX);
    for (i = -256; i < 256; i += 128) for (j = -256; j < 256; j += 128) for (t = 0; t < 2; t++) {
        for (k = 0; k < 4; k++) { double a = i + 128 * H[k][0], b = j + 128 * H[k][1]; p[k][0] = a; p[k][1] = b; p[k][2] = 160 * t; p[k][3] = a / 128; p[k][4] = b / 128; }
        vak(p, t);
    }
    door(2); reg(0x30C, TEXSTAP); reg(0x104, ALLEENTEX);
    for (i = -256; i < 256; i += 128) for (m = 0; m < 4; m++) {
        for (k = 0; k < 4; k++) {
            double a = i + 128 * H[k][0], c = 160 * H[k][1];
            p[k][0] = m == 0 ? a : m == 1 ? -a : m == 2 ? -256 : 256; p[k][1] = m == 0 ? 256 : m == 1 ? -256 : m == 2 ? a : -a; p[k][2] = c; p[k][3] = a / 128; p[k][4] = -c / 128;
        }
        vak(p, 0);
    }
    return o - uit;
}

static void plek(double t, double *p) { p[0] = (2 + cos(3 * t)) * cos(2 * t); p[1] = (2 + cos(3 * t)) * sin(2 * t); p[2] = 1.25 * sin(3 * t); }
static void norm(double *v) { double l = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]); v[0] /= l; v[1] /= l; v[2] /= l; }
int scene_knoop(uint32_t *uit) {
    int i, j, e, k; o = uit;
    for (i = 0; i < NU; i++) {
        double c[2][3], n[2][3], b[2][3];
        for (e = 0; e < 2; e++) {
            double t = (i + e) * 2 * M_PI / NU, v[3], a[3], d[3], q; plek(t, c[e]); plek(t + 1e-3, v); plek(t - 1e-3, a);
            for (k = 0; k < 3; k++) { d[k] = v[k] - a[k]; n[e][k] = v[k] + a[k] - 2 * c[e][k]; }
            norm(d); q = n[e][0] * d[0] + n[e][1] * d[1] + n[e][2] * d[2]; for (k = 0; k < 3; k++) n[e][k] -= d[k] * q;
            norm(n[e]); for (k = 0; k < 3; k++) b[e][k] = d[(k + 1) % 3] * n[e][(k + 2) % 3] - d[(k + 2) % 3] * n[e][(k + 1) % 3];
        }
        w(1 | (2 * NV + 2) << 8 | (uint32_t)(STROOK | LICHT | HERHAAL | KEER | scene_kort) << 24);
        for (j = 0; j <= NV; j++) for (e = 1; e >= 0; e--) {
            double a = j * 2 * M_PI / NV, m[3]; for (k = 0; k < 3; k++) m[k] = n[e][k] * cos(a) + b[e][k] * sin(a);
            for (k = 0; k < 3; k++) f(c[e][k] * 26 + 8 * m[k]);
            f((i + e) / 8.0); f((double)j / NV); for (k = 0; k < 3; k++) f(m[k]);
        }
    }
    return o - uit;
}

/* de vormen in het geheugen van de Vérité: vloer en plafond (32 vakken), muren (16) en de knoop (96 stroken). Per beeld gaan er dan alleen matrices, licht en textuurkeuze heen */
enum { LIJST1 = 0x10000, LIJST2 = 0x12000, LIJST3 = 0x14000, VLOER = 32 * (1 + 4 * 5), MUUR = 16 * (1 + 4 * 5) };
int scene_bewaar(uint32_t *uit) {
    static uint32_t k[1024]; int i; uint32_t *q = uit; scene_kamer(k);
    *q++ = 6 | 32 << 8; *q++ = LIJST1; for (i = 0; i < VLOER; i++) *q++ = k[5 + i];
    *q++ = 6 | 16 << 8; *q++ = LIJST2; for (i = 0; i < MUUR; i++) *q++ = k[10 + VLOER + i];
    *q++ = 6 | NU << 8; *q++ = LIJST3; return q - uit + scene_knoop(q);
}
int scene_speel_kamer(uint32_t *uit) { o = uit; door(2); reg(0x30C, 0); reg(0x104, ALLEENTEX); w(7); w(LIJST1); door(2); reg(0x30C, TEXSTAP); reg(0x104, ALLEENTEX); w(7); w(LIJST2); return o - uit; }
int scene_speel_knoop(uint32_t *uit) { o = uit; w(7); w(LIJST3); return o - uit; }

static void matrix(double m[3][4]) { int k; w(3); for (k = 0; k < 4; k++) { f(m[0][k]); f(m[1][k]); } for (k = 0; k < 4; k++) f(m[2][k]); }
/* het begin van beeld p (0 tot 1): wissen, beeldmaat, kijkrichting */
static double M[3][4];
int scene_begin(double p, uint32_t *uit) {
    double a = 2 * M_PI * p, oog[3], h = a + 25 * M_PI / 180 * sin(3 * a), c = -6 * M_PI / 180, v[3], r[3], u[3]; int k; o = uit;
    oog[0] = 170 * sin(a); oog[1] = -170 * cos(a); oog[2] = 70 + 25 * sin(2 * a);
    v[0] = -sin(h) * cos(c); v[1] = cos(h) * cos(c); v[2] = sin(c); r[0] = cos(h); r[1] = sin(h); r[2] = 0;
    for (k = 0; k < 3; k++) { u[k] = r[(k + 1) % 3] * v[(k + 2) % 3] - r[(k + 2) % 3] * v[(k + 1) % 3]; M[0][k] = r[k]; M[1][k] = u[k] / (480.0 / 640); M[2][k] = v[k]; }
    for (k = 0; k < 3; k++) M[k][3] = -(M[k][0] * oog[0] + M[k][1] * oog[1] + M[k][2] * oog[2]);
    door(4); reg(0x110, METDIEPTE); reg(0x148, 0x102040); reg(0x130, 0xFFFF); reg(0x124, 0);
    w(4); w(640 * 8); w((uint32_t)(-480 * 8)); w(640 * 8); w(480 * 8); matrix(M); return o - uit;
}
/* tussen kamer en knoop: de stand en het licht van de knoop */
int scene_midden(double p, uint32_t *uit) {
    double a = 2 * M_PI * p, s = sin(3 * a), c = cos(3 * a), r[3][3], m[3][4], l[3] = { .5, -.4, .75 }; int i, k; o = uit;
    r[0][0] = c; r[0][1] = 0; r[0][2] = s; r[1][0] = s; r[1][1] = 0; r[1][2] = -c; r[2][0] = 0; r[2][1] = 1; r[2][2] = 0;
    for (i = 0; i < 3; i++) { for (k = 0; k < 3; k++) m[i][k] = M[i][0] * r[0][k] + M[i][1] * r[1][k] + M[i][2] * r[2][k]; m[i][3] = 80 * M[i][2] + M[i][3]; }
    matrix(m); norm(l); w(5); for (k = 0; k < 3; k++) f(r[0][k] * l[0] + r[1][k] * l[1] + r[2][k] * l[2]);
    f(.3); f(.7); w(0xFFFFB040); door(2); reg(0x30C, 2 * TEXSTAP); reg(0x104, METKLEUR); return o - uit;
}
int scene_eind(uint32_t wissel, uint32_t *uit) { o = uit; door(1); reg(0x128, wissel); return o - uit; }

/* textuur k, 256 x 256 in 565: tegels, stenen of schubben */
uint16_t scene_textuur(int k, int s, int t) {
    int r = ((uint32_t)((s * 73) ^ (t * 151)) * 2654435761u) >> 13 & 15, c, g, b;
    if (k == 0) { c = 110 + 60 * ((s >> 6 ^ t >> 6) & 1) + r - 40 * ((s & 63) < 3 || (t & 63) < 3); g = c - 10; b = c - 25; }
    else if (k == 1) { int q = (s + 32 * (t >> 5 & 1)) & 63; c = q < 4 || (t & 31) < 3 ? 60 : 150 + r - (t & 31); g = c * 6 / 10; b = c / 2; }
    else c = g = b = 235 - 2 * r - 90 * ((s >> 4 ^ t >> 4) & 1);
    return c >> 3 << 11 | g >> 2 << 5 | b >> 3;
}
