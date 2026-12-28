/* Kleine OpenGL voor GLQuake op de Verite: transformeren, afknippen en opdrachten voor de GL-microcode (V2000GL.UC) maken.
 * Opdrachten gaan als woorden naar de FIFO (hier: een buffer, die de host in vemu afspeelt), texturen rechtstreeks in het geheugen van de kaart.
 * Hoekpunten: formaat 19 = x y z u v q, 21 = r a g b x y z u v q; q = 1/w, de microcode doet zelf u*q. Z loopt van 0 tot 65535. */
#include <GL/gl.h>
#include <stdint.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include "bord.h"
#include "gl_verite.h"

#define MEM ((uint8_t *)VRT_MEM)
static uint32_t *fifo = (uint32_t *)VRT_FIFO; uint32_t gv_max; gv_tel_t gv_tel;
static int B, H, achter; static uint32_t beeld[GV_BEELDEN], zbuf, vrij, begin;
#define UIT(w) (*fifo++ = (w))
#ifdef GV_FIFO
static uint32_t weg;                                                                    /* al verstuurd, dit beeld */
static void spoel(void) { int n = fifo - VRT_FIFO; if (n) { gv_spoel(VRT_FIFO, n); weg += n; fifo = VRT_FIFO; } }
#define RUIMTE() do { if (fifo - VRT_FIFO > GV_VOL) spoel(); } while (0)
#else
#define weg 0
#define RUIMTE() do { } while (0)
#endif
static inline uint32_t fb(float x) { union { float f; uint32_t u; } v = { x }; return v.u; }
static void spr(int reg, uint32_t w) { UIT(0x1000 | reg); UIT(w); }

/* ---- toestand ---- */
typedef struct { uint32_t adres; uint16_t b, h, stap, blok; uint32_t *data, gebruik; } laag_t;   /* stap = code voor SrcStride; data = eigen kopie, alleen met GV_FIFO */
typedef struct { laag_t l[10]; uint8_t fmt, bpp, lagen, lineair, mip; uint32_t ruimte; } tex_t;
static tex_t tex[MAX_TEX]; static int gebonden, env = 1, actief_tex = -1, actief_laag;
static int aan_tex = 1, aan_blend, aan_diepte, aan_alfa, aan_cull, zfunc = 3, zmasker = 1, cullkant = GL_BACK, bs = 2, bd = 3;
static uint32_t src_nu = ~0u, dst_nu = ~0u, kleur_nu = ~0u; static float z0 = 0, z1 = 1;
static int vx, vy, vb, vh;
static uint32_t stap_code(int n) {                                                       /* tabel 4.3a: som van twee termen */
    static const short A[8] = { 0, 256, 512, 1024, 4, 768, 576, 1152 }, C[8] = { 0, 16, 32, 64, 128, 1024, 2048, 4096 };
    for (int i = 0; i < 8; i++) for (int k = 0; k < 8; k++) if (A[i] + C[k] == n) return i | k << 4;
    return ~0u;
}
#ifdef GV_FIFO
/* Alle texturen staan in het geheugen van de pc; op de kaart staan alleen de lagen die gebruikt zijn. Alles gaat op volgorde door de FIFO, dus een plek mag
 * opnieuw gevuld worden terwijl er nog driehoeken van ervoor onderweg zijn. */
int gv_mb = 16; static laag_t **opkaart; static int n_op, m_op; static uint32_t klok;
static void eraf(int i) { opkaart[i]->adres = 0; memmove(opkaart + i, opkaart + i + 1, (--n_op - i) * sizeof *opkaart); }
static void weg_laag(laag_t *l) { for (int i = 0; l->adres && i < n_op; i++) if (opkaart[i] == l) { eraf(i); break; } free(l->data); l->data = 0; }
static void plaats(laag_t *l) {                                                          /* eerste gat dat groot genoeg is; opkaart staat op volgorde van adres */
    uint32_t n = ((uint32_t)l->blok * l->h + 15) & ~15u, eind = (uint32_t)gv_mb << 20;
    if (begin + n > eind) { printf("textuur %d x %d past niet op een kaart van %d MB\n", l->b, l->h, gv_mb); exit(1); }
    if (n_op == m_op) { m_op += 256; if (!(opkaart = realloc(opkaart, m_op * sizeof *opkaart))) exit(1); }
    for (;;) {
        uint32_t a = begin; int i, oud = 0;
        for (i = 0; i < n_op; i++) { if (opkaart[i]->adres - a >= n) break; a = opkaart[i]->adres + (((uint32_t)opkaart[i]->blok * opkaart[i]->h + 15) & ~15u); }
        if (i < n_op || eind - a >= n) { memmove(opkaart + i + 1, opkaart + i, (n_op - i) * sizeof *opkaart); opkaart[i] = l; n_op++; l->adres = a; if (a + n > vrij) vrij = a + n; return; }
        for (i = 1; i < n_op; i++) if (opkaart[i]->gebruik < opkaart[oud]->gebruik) oud = i;
        eraf(oud); gv_tel.weggezet++;
    }
}
/* opdracht 10: adres, regelafstand, breedte in bytes, hoogte, en dan de woorden. x en b in woorden */
static void stuur(laag_t *l, int x, int y, int b, int h) {
    RUIMTE(); UIT(10); UIT(l->adres + y * l->blok + x * 4); UIT(l->blok); UIT(b * 4); UIT(h);
    for (int j = 0; j < h; j++) { const uint32_t *r = l->data + (y + j) * (l->blok / 4) + x; for (int i = 0; i < b; i++) UIT(r[i]); RUIMTE(); }
    gv_tel.texbytes += b * h * 4;
}
#define BASIS (gv_mb <= 4 ? 0x40000u : 0x100000u)                                        /* de microcode gebruikt tot 0x12F7C [M] */
int gv_over(void) { return (gv_mb << 20) - (int)begin; }                                 /* bytes voor texturen */
#else
#define BASIS 0x100000u
#endif
void gv_begin(int b, int h) {
    B = b; H = h; uint32_t v = (b * h * 2 + 4095) & ~4095u; for (int i = 0; i < GV_BEELDEN; i++) beeld[i] = BASIS + i * v; zbuf = BASIS + GV_BEELDEN * v; begin = vrij = zbuf + v;
    vx = vy = 0; vb = b; vh = h; achter = 0;
}
void gv_beeld_klaar(void) {
    uint32_t n = fifo - (uint32_t *)VRT_FIFO + weg; if (n > gv_max) gv_max = n; gv_tel.woorden += n; gv_tel.beelden++; gv_tel.geheugen = vrij;
}
void gv_beeld_begin(void) {
#ifdef GV_FIFO
    spoel(); weg = 0;
#endif
    fifo = (uint32_t *)VRT_FIFO; src_nu = dst_nu = kleur_nu = ~0u; actief_tex = -1;
    uint32_t s = stap_code(B * 2); spr(4, beeld[achter]); spr(16, zbuf); spr(6, 4); spr(3, s << 8 | s << 16); spr(14, B); spr(15, H); spr(29, 0xAA); }     /* elk beeld staat op zichzelf */
int gv_woorden(void) { return fifo - (uint32_t *)VRT_FIFO; }
uint32_t gv_adres(void) { return beeld[achter]; }
#ifdef GV_FIFO
/* De chip wisselt zelf: wachten tot alles getekend is en dat melden (8), wachten tot het vorige beeld echt te zien was (6), en het nieuwe adres zetten (4).
 * Met drie beelden is het volgende dan altijd vrij. Opdracht 4 schrijft bij 320 breed ook op het adres dat toevallig in %160 staat [M]; daar dus 5, de
 * stereostand, met twee keer hetzelfde beeld. */
void gv_wissel(void) {
    uint32_t a = beeld[achter]; UIT(8); UIT(6); if (B == 320) { UIT(5); UIT(0); UIT(a); UIT(a); } else { UIT(4); UIT(a); } spoel(); achter = (achter + 1) % GV_BEELDEN;
}
#else
void gv_wissel(void) { achter ^= 1; }
#endif

static void toestand(int laag) {
    tex_t *t = &tex[gebonden];
    uint32_t s = aan_tex ? (t->fmt | env << 4 | (t->lineair ? 0x80 : 0)) : 0;
    uint32_t d = 0xC | 1 << 20 | (aan_blend ? 1 << 19 | bs << 4 | bd << 8 : 0) | (aan_diepte ? zfunc << 12 | zmasker << 16 : 0) | (aan_alfa ? 1u << 25 : 0);
    if (s != src_nu) { spr(1, s); src_nu = s; }
    if (d != dst_nu) { spr(5, d); dst_nu = d; }
    if (aan_tex && (actief_tex != gebonden || actief_laag != laag)) {
        laag_t *l = &t->l[laag];
#ifdef GV_FIFO
        if (!l->data) return;
        l->gebruik = ++klok; if (!l->adres) { plaats(l); stuur(l, 0, 0, l->blok / 4, l->h); }
#endif
        UIT(0x4000); UIT(l->adres); UIT(l->stap); UIT((l->h - 1) << 16 | (l->b - 1)); UIT(l->b << 16); UIT(l->h << 16); actief_tex = gebonden; actief_laag = laag; gv_tel.binden++;
    }
}

/* ---- matrices ---- */
static float mv[32][16], pr[16], mvp[16]; static int top, modus = GL_MODELVIEW, vuil = 1;
static float *mat(void) { vuil = 1; return modus == GL_PROJECTION ? pr : mv[top]; }
static void maal(float *r, const float *a, const float *b) {
    float t[16]; for (int k = 0; k < 4; k++) for (int i = 0; i < 4; i++) t[k * 4 + i] = a[i] * b[k * 4] + a[4 + i] * b[k * 4 + 1] + a[8 + i] * b[k * 4 + 2] + a[12 + i] * b[k * 4 + 3];
    memcpy(r, t, sizeof t);
}
void glMatrixMode(GLenum m) { modus = m; }
void glLoadIdentity(void) { float *m = mat(); memset(m, 0, 64); m[0] = m[5] = m[10] = m[15] = 1; }
void glLoadMatrixf(const float *a) { memcpy(mat(), a, 64); }
void glPushMatrix(void) { memcpy(mv[top + 1], mv[top], 64); top++; }
void glPopMatrix(void) { top--; vuil = 1; }
void glGetFloatv(GLenum w, float *d) { if (w == GL_MODELVIEW_MATRIX) memcpy(d, mv[top], 64); }
void glTranslatef(float x, float y, float z) { float *m = mat(); for (int i = 0; i < 4; i++) m[12 + i] += m[i] * x + m[4 + i] * y + m[8 + i] * z; }
void glScalef(float x, float y, float z) { float *m = mat(); for (int i = 0; i < 4; i++) { m[i] *= x; m[4 + i] *= y; m[8 + i] *= z; } }
void glRotatef(float h, float x, float y, float z) {
    if (h == 0) return;
    float s = sin(h * (M_PI / 180)), c = cos(h * (M_PI / 180)), l = sqrt(x * x + y * y + z * z), o = 1 - c; if (l == 0) return; x /= l; y /= l; z /= l;
    float r[16] = { x * x * o + c, y * x * o + z * s, x * z * o - y * s, 0, x * y * o - z * s, y * y * o + c, y * z * o + x * s, 0, x * z * o + y * s, y * z * o - x * s, z * z * o + c, 0, 0, 0, 0, 1 }, *m = mat();
    maal(m, m, r);
}
void glFrustum(double l, double r, double b, double t, double n, double f) {
    float k[16] = { 2 * n / (r - l), 0, 0, 0, 0, 2 * n / (t - b), 0, 0, (r + l) / (r - l), (t + b) / (t - b), -(f + n) / (f - n), -1, 0, 0, -2 * f * n / (f - n), 0 }, *m = mat(); maal(m, m, k);
}
void glOrtho(double l, double r, double b, double t, double n, double f) {
    float k[16] = { 2 / (r - l), 0, 0, 0, 0, 2 / (t - b), 0, 0, 0, 0, -2 / (f - n), 0, -(r + l) / (r - l), -(t + b) / (t - b), -(f + n) / (f - n), 1 }, *m = mat(); maal(m, m, k);
}
void glViewport(int x, int y, int b, int h) { vx = x; vy = H - y - h; vb = b; vh = h; }
void glDepthRange(float a, float b) { z0 = a; z1 = b; }

/* ---- hoekpunten ---- */
typedef struct { float x, y, z, w, s, t, k[4]; float sx, sy, sz, q; int uit; } punt_t;
static punt_t P[MAX_PUNT]; static int n_punt, soort, gemengd; static float cs, ct, kl[4] = { 255, 255, 255, 255 };
void glColor4f(float r, float g, float b, float a) { kl[0] = r * 255; kl[1] = g * 255; kl[2] = b * 255; kl[3] = a * 255; for (int i = 0; i < 4; i++) kl[i] = kl[i] > 255 ? 255 : kl[i] < 0 ? 0 : kl[i]; }
void glColor3f(float r, float g, float b) { glColor4f(r, g, b, 1); }
void glColor4fv(const float *c) { glColor4f(c[0], c[1], c[2], c[3]); }
void glColor3ubv(const GLubyte *c) { kl[0] = c[0]; kl[1] = c[1]; kl[2] = c[2]; kl[3] = 255; }
void glTexCoord2f(float s, float t) { cs = s; ct = t; }
void glTexCoord2fv(const float *s) { cs = s[0]; ct = s[1]; }
void glBegin(GLenum s) { soort = s; n_punt = 0; gemengd = 0; if (vuil) { maal(mvp, pr, mv[top]); vuil = 0; } }
void glVertex3f(float x, float y, float z) {
    if (n_punt >= MAX_PUNT - 16) return;
    punt_t *p = &P[n_punt]; const float *m = mvp;
    float X = m[0] * x + m[4] * y + m[8] * z + m[12], Y = m[1] * x + m[5] * y + m[9] * z + m[13], Z = m[2] * x + m[6] * y + m[10] * z + m[14], W = m[3] * x + m[7] * y + m[11] * z + m[15];
    p->x = X; p->y = Y; p->z = Z; p->w = W; p->s = cs; p->t = ct; p->k[0] = kl[0]; p->k[1] = kl[1]; p->k[2] = kl[2]; p->k[3] = kl[3];
    if (n_punt && (kl[0] != P[0].k[0] || kl[1] != P[0].k[1] || kl[2] != P[0].k[2] || kl[3] != P[0].k[3])) gemengd = 1;
    int u = (X < -W) | (X > W) << 1 | (Y < -W) << 2 | (Y > W) << 3 | (Z < -W) << 4 | (Z > W) << 5; p->uit = u;
    if (!(u & 16) && W > 0) {
        float q = 1 / W; p->q = q; p->sx = vx + (X * q + 1) * .5f * vb; p->sy = vy + (1 - Y * q) * .5f * vh; p->sz = (z0 + (Z * q + 1) * .5f * (z1 - z0)) * 65535.f;
    }
    n_punt++; gv_tel.punten++;
}
void glVertex3fv(const float *v) { glVertex3f(v[0], v[1], v[2]); }
void glVertex2f(float x, float y) { glVertex3f(x, y, 0); }

static void projecteer(punt_t *p) {
    float q = 1 / p->w; p->q = q; p->sx = vx + (p->x * q + 1) * .5f * vb; p->sy = vy + (1 - p->y * q) * .5f * vh; p->sz = (z0 + (p->z * q + 1) * .5f * (z1 - z0)) * 65535.f;
}
static float afstand(const punt_t *p, int v) { switch (v) { case 0: return p->w + p->x; case 1: return p->w - p->x; case 2: return p->w + p->y; case 3: return p->w - p->y; case 4: return p->w + p->z; default: return p->w - p->z; } }
/* Sutherland-Hodgman tegen de vlakken waar iemand buiten ligt */
static int knip(const punt_t **in, int n, int vlakken) {
    static punt_t nieuw[64]; static const punt_t *b1[64], *b2[64]; int k = 0; const punt_t **a = in, **b = b1;
    for (int v = 0; v < 6; v++) if (vlakken >> v & 1) {
        int m = 0; const punt_t *p = a[n - 1]; float dp = afstand(p, v);
        for (int i = 0; i < n; i++) {
            const punt_t *q = a[i]; float dq = afstand(q, v);
            if ((dp >= 0) != (dq >= 0) && k < 64) { punt_t *r = &nieuw[k++]; float f = dp / (dp - dq); const float *fp = &p->x, *fq = &q->x; float *fr = &r->x; for (int j = 0; j < 10; j++) fr[j] = fp[j] + (fq[j] - fp[j]) * f; projecteer(r); b[m++] = r; }
            if (dq >= 0) b[m++] = q;
            p = q; dp = dq;
        }
        n = m; a = b; b = b == b1 ? b2 : b1; if (n < 3) return 0;
    }
    if (a != in) for (int i = 0; i < n; i++) in[i] = a[i];
    return n;
}
static inline void punt_uit(const punt_t *p, int kleur, float ds, float dt) {
    uint32_t *f = fifo;
    if (kleur) { f[0] = fb(p->k[0]); f[1] = fb(p->k[3]); f[2] = fb(p->k[1]); f[3] = fb(p->k[2]); f += 4; }
    f[0] = fb(p->sx); f[1] = fb(p->sy); f[2] = fb(p->sz); f[3] = fb(p->s - ds); f[4] = fb(p->t - dt); f[5] = fb(p->q); fifo = f + 6;
}
/* Een bolle veelhoek als waaier: 1 + 3 hoekpunten, daarna per hoekpunt een woord extra */
static void veelhoek(const punt_t **v, int n) {
    int of = 0, en = 63; for (int i = 0; i < n; i++) { of |= v[i]->uit; en &= v[i]->uit; }
    if (en) return;
    if (of) { n = knip(v, n, of); if (n < 3) return; }
    float opp = 0; for (int i = 1; i + 1 < n; i++) opp += (v[i]->sx - v[0]->sx) * (v[i + 1]->sy - v[0]->sy) - (v[i + 1]->sx - v[0]->sx) * (v[i]->sy - v[0]->sy);
    if (opp == 0 || (aan_cull && (opp < 0) == (cullkant == GL_BACK ? 0 : 1))) { gv_tel.achterkant++; return; }        /* y loopt omlaag: tegen de klok in = negatief */
    RUIMTE();
    int laag = 0, kleur = gemengd && (!aan_tex || env != 1); float ds = 0, dt = 0; tex_t *t = &tex[gebonden]; if (opp < 0) opp = -opp;
    if (aan_tex) {
        float ms = v[0]->s, mt = v[0]->t; for (int i = 1; i < n; i++) { if (v[i]->s < ms) ms = v[i]->s; if (v[i]->t < mt) mt = v[i]->t; }
        ds = (float)(int)ms; dt = (float)(int)mt;                                                                       /* hele herhalingen eraf: de engine rekent met vaste komma */
        if (t->mip && t->lagen > 1) {                                                                                   /* de Verite kent geen niveaus per pixel: een niveau per veelhoek */
            float a = 0; for (int i = 1; i + 1 < n; i++) a += (v[i]->s - v[0]->s) * (v[i + 1]->t - v[0]->t) - (v[i + 1]->s - v[0]->s) * (v[i]->t - v[0]->t);
            a = (a < 0 ? -a : a) * t->l[0].b * t->l[0].h; while (laag + 1 < t->lagen && a > opp * 2.5f) { laag++; a *= .25f; }
        }
        if (t->lineair) { ds += .5f / t->l[laag].b; dt += .5f / t->l[laag].h; }
    }
    if (!kleur && !(aan_tex && env == 1)) { uint32_t k = (uint32_t)v[0]->k[3] << 24 | (uint32_t)v[0]->k[0] << 16 | (uint32_t)v[0]->k[1] << 8 | (uint32_t)v[0]->k[2]; if (k != kleur_nu) { spr(19, k); kleur_nu = k; } }
    toestand(laag);
    if (kleur) kleur_nu = ~0u;
    UIT((kleur ? 21 : 19) << 16 | (n == 3 ? 24 : 27));
    for (int i = 0; i < 3; i++) punt_uit(v[i], kleur, ds, dt);
    for (int i = 3; i < n; i++) { UIT(49); punt_uit(v[i], kleur, ds, dt); }
    gv_tel.driehoeken += n - 2; gv_tel.pixels += opp * .5f;
}
void glEnd(void) {
    const punt_t *v[MAX_PUNT]; int n = n_punt;
    switch (soort) {
    case GL_POLYGON: if (n >= 3) { for (int i = 0; i < n; i++) v[i] = &P[i]; veelhoek(v, n); } break;
    case GL_QUADS: for (int i = 0; i + 3 < n; i += 4) { for (int k = 0; k < 4; k++) v[k] = &P[i + k]; veelhoek(v, 4); } break;
    case GL_TRIANGLES: for (int i = 0; i + 2 < n; i += 3) { for (int k = 0; k < 3; k++) v[k] = &P[i + k]; veelhoek(v, 3); } break;
    case GL_TRIANGLE_FAN: for (int i = 1; i + 1 < n; i++) { v[0] = &P[0]; v[1] = &P[i]; v[2] = &P[i + 1]; veelhoek(v, 3); } break;
    case GL_TRIANGLE_STRIP: for (int i = 0; i + 2 < n; i++) { v[0] = &P[i + (i & 1)]; v[1] = &P[i + !(i & 1)]; v[2] = &P[i + 2]; veelhoek(v, 3); } break;
    }
}

/* ---- toestand zetten ---- */
static void zet(GLenum w, int a) { switch (w) { case GL_TEXTURE_2D: aan_tex = a; break; case GL_BLEND: aan_blend = a; break; case GL_DEPTH_TEST: aan_diepte = a; break; case GL_ALPHA_TEST: aan_alfa = a; break; case GL_CULL_FACE: aan_cull = a; break; } }
void glEnable(GLenum w) { zet(w, 1); }
void glDisable(GLenum w) { zet(w, 0); }
void glCullFace(GLenum k) { cullkant = k; }
void glDepthFunc(GLenum f) { static const uint8_t Z[8] = { 7, 1, 2, 3, 4, 5, 6, 0 }; zfunc = Z[f & 7]; }
void glDepthMask(int m) { zmasker = m; }
static int factor(GLenum f, int doel) {                                                  /* tabel 4.4 */
    switch (f) { case GL_ZERO: return 6; case GL_ONE: return 7; case GL_SRC_ALPHA: return 2; case GL_ONE_MINUS_SRC_ALPHA: return 3; case GL_DST_ALPHA: return 4; case GL_ONE_MINUS_DST_ALPHA: return 5;
        case GL_SRC_COLOR: return doel ? 0 : 10; case GL_ONE_MINUS_SRC_COLOR: return doel ? 1 : 11; case GL_DST_COLOR: return doel ? 10 : 0; default: return doel ? 11 : 1; }
}
void glBlendFunc(GLenum s, GLenum d) { bs = factor(s, 0); bd = factor(d, 1); }
void glTexEnvf(GLenum a, GLenum b, float m) { env = m == GL_REPLACE ? 1 : m == GL_DECAL ? 2 : 3; }
void glClear(unsigned w) {
    RUIMTE();
    if (w & GL_DEPTH_BUFFER_BIT) { UIT(13); UIT(zbuf); UIT(B * 2); UIT(B * 2); UIT(H); UIT(~0u); }
    if (w & GL_COLOR_BUFFER_BIT) { UIT(13); UIT(beeld[achter]); UIT(B * 2); UIT(B * 2); UIT(H); UIT(0); }
}
void glClearColor(float r, float g, float b, float a) {}
void glAlphaFunc(GLenum f, GLclampf r) {}                                                 /* altijd > 0,666: vast in spr 29 */
void glDrawBuffer(GLenum b) {}
void glReadBuffer(GLenum b) {}
void glReadPixels(int x, int y, int b, int h, GLenum f, GLenum t, void *d) {}
void glFinish(void) {}
void glFogf(GLenum a, float b) {}
void glFogfv(GLenum a, const float *b) {}
void glFogi(GLenum a, int b) {}
void glHint(GLenum a, GLenum b) {}
void glPolygonMode(GLenum a, GLenum b) {}
void glShadeModel(GLenum m) {}

/* ---- texturen: 565, 1555 (alfa 0 of 255), 4444 of 8 bits helderheid; big-endian in het geheugen van de kaart ---- */
void glBindTexture(GLenum d, GLuint n) { if (n >= MAX_TEX) { printf("te veel texturen: %u\n", n); n = 0; } gebonden = n; }
void glTexParameterf(GLenum d, GLenum w, float x) { tex_t *t = &tex[gebonden]; if (w == GL_TEXTURE_MAG_FILTER) t->lineair = x == GL_LINEAR; if (w == GL_TEXTURE_MIN_FILTER) t->mip = x >= GL_NEAREST_MIPMAP_NEAREST; }
static void vul(tex_t *t, laag_t *l, int x, int y, int b, int h, GLenum vorm, const uint8_t *d) {
#ifdef GV_FIFO                                                                          /* in de eigen kopie zetten, en ook op de kaart als de laag daar staat */
    int n = b * t->bpp / 4, x4 = x * t->bpp / 4; if (b * t->bpp & 3 || x * t->bpp & 3) { printf("textuurdeel %d+%d past niet op woorden\n", x, b); return; }
#define P16(d) (t->fmt == 4 ? (d)[0] >> 3 << 11 | (d)[1] >> 2 << 5 | (d)[2] >> 3 : t->fmt == 6 ? (d)[3] >> 7 << 15 | (d)[0] >> 3 << 10 | (d)[1] >> 3 << 5 | (d)[2] >> 3 : (d)[3] >> 4 << 12 | (d)[0] >> 4 << 8 | (d)[1] >> 4 << 4 | (d)[2] >> 4)
    for (int j = 0; j < h; j++) {
        uint32_t *r = l->data + (y + j) * (l->blok / 4) + x4;
        if (t->bpp == 1) for (int i = 0; i < n; i++, d += 4) *r++ = (uint32_t)d[0] << 24 | d[1] << 16 | d[2] << 8 | d[3];
        else for (int i = 0; i < n; i++, d += 8) *r++ = (uint32_t)(P16(d)) << 16 | (P16(d + 4));
    }
    if (l->adres) { l->gebruik = ++klok; stuur(l, x4, y, n, h); }
#else
    for (int j = 0; j < h; j++) {
        uint8_t *r = MEM + l->adres + (y + j) * l->blok + x * t->bpp;
        if (t->bpp == 1) { memcpy(r, d, b); d += b; }
        else for (int i = 0; i < b; i++, d += 4, r += 2) {
            uint32_t v = t->fmt == 4 ? (d[0] >> 3) << 11 | (d[1] >> 2) << 5 | d[2] >> 3 : t->fmt == 6 ? (d[3] >> 7) << 15 | (d[0] >> 3) << 10 | (d[1] >> 3) << 5 | d[2] >> 3 : (d[3] >> 4) << 12 | (d[0] >> 4) << 8 | (d[1] >> 4) << 4 | d[2] >> 4;
            *(uint16_t *)r = v >> 8 | v << 8;
        }
    }
    gv_tel.texbytes += b * h * t->bpp;
#endif
}
void glTexImage2D(GLenum doel, int laag, int intern, int b, int h, int rand, GLenum vorm, GLenum type, const void *d) {
    tex_t *t = &tex[gebonden]; laag_t *l = &t->l[laag]; if (laag >= 10) return;
    if (laag == 0) {
        int fmt = 4; if (vorm == GL_LUMINANCE || vorm == GL_INTENSITY) fmt = 2;
        else if (intern == 4 || intern == GL_RGBA) { const uint8_t *a = d; fmt = 6; for (int i = 0; i < b * h; i++) if (a[4 * i + 3] != 0 && a[4 * i + 3] != 255) { fmt = 5; break; } }
        if (t->fmt != fmt || l->b != b || l->h != h) {
#ifdef GV_FIFO
            for (int i = 0; i < 10; i++) weg_laag(&t->l[i]);
#endif
            memset(t->l, 0, sizeof t->l); t->fmt = fmt; t->bpp = fmt == 2 ? 1 : 2; }
        t->lagen = 1;
    } else if (laag == t->lagen && b >= 8 && h >= 8) t->lagen = laag + 1; else return;     /* kleiner dan 8 x 8 heeft geen zin per veelhoek */
#ifdef GV_FIFO
    if (!l->data) {
        int s = b * t->bpp; if (s < 16) s = 16; l->b = b; l->h = h; l->blok = s; l->stap = stap_code(s); l->data = calloc(h, s); gv_tel.texturen += s * h;
        if (stap_code(s) == ~0u || !l->data) { printf("textuur %d x %d kan niet\n", b, h); exit(1); }
    }
#else
    if (!l->adres) {
        int s = b * t->bpp; if (s < 16) s = 16; l->b = b; l->h = h; l->blok = s; l->stap = stap_code(s); l->adres = vrij; vrij = (vrij + s * h + 15) & ~15u;
        if (stap_code(s) == ~0u || vrij > VRT_MB << 20) { printf("textuur %d x %d past niet (%u bytes in gebruik)\n", b, h, vrij); vrij = l->adres; l->adres = begin; }
    }
#endif
    if (actief_tex == gebonden) actief_tex = -1;
    vul(t, l, 0, 0, b, h, vorm, d);
}
void glTexSubImage2D(GLenum doel, int laag, int x, int y, int b, int h, GLenum vorm, GLenum type, const void *d) { tex_t *t = &tex[gebonden]; if (t->l[laag].b) vul(t, &t->l[laag], x, y, b, h, vorm, d); }
