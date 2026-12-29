/* gl_voodoo2.c - kleine OpenGL voor GLQuake op de Voodoo 2, zonder Glide en zonder Mesa: transformeren, afknippen en pakketten voor de CMDFIFO maken.
 *
 * De chip zet zelf de driehoeken op uit hoekpunten in kommagetallen: een veelhoek is een waaier in een pakket van soort 3. Muur en belichting gaan in een doorgang: de muur zit in de
 * tweede textuureenheid (TMU1, die eerst rekent) en de belichting in de eerste. Texturen staan in het geheugen van de pc en gaan pas naar een eenheid als die ze nodig heeft.
 * Diepte is de W-buffer: 4/w, dus geen apart woord per hoekpunt. glDepthRange (het wapen) wordt een eigen W voor de diepte, naast die voor de textuur.
 * Muren van de wereld worden verzameld (v2_muur) en per textuur gesorteerd getekend (v2_stort), door de processor of door de Vérité (microcode/muur.s).
 * Registers en pakketten zoals Glide en MAME ze beschrijven [B]; zie tools/voodoo2_model.py. */
#include <GL/gl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include "gl_voodoo2.h"
#define RIJ 0x200000                                                     /* venster van de CMDFIFO, 256 KB */
#define RIJN 65536
#define BASIS 0x300                                                      /* de rij staat vanaf 3 MB in het beeldgeheugen (bladzijden van 4 KB) */
#define MAX_TEX 2048
#define MAX_PUNT 1024
#define MAX_MUUR 4096
#ifdef V2_PROEF
uint32_t v2_lees(uint32_t a); void v2_zet(uint32_t a, uint32_t w);
void v2p_uit(uint32_t w); uint32_t v2p_in(void); int v2p_stand(int uit);
#define LEES(a) v2_lees(a)
#define ZET(a, w) v2_zet(a, w)
#define VRT_UIT(w) v2p_uit(w)
#define VRT_IN() v2p_in()
#define VRT_STAND(i) v2p_stand(i)
#else
#define LEES(a) (v2_kaart[(a) / 4])
#define ZET(a, w) (v2_kaart[(a) / 4] = (w))
#define VRT_UIT(w) (*vrt_fifo = (w))
#define VRT_IN() (*vrt_fifo)
#define VRT_STAND(i) (vrt_stand[i])
#endif
int vrt_mb; volatile uint32_t *vrt_fifo; volatile uint8_t *vrt_stand; v2_tel_t v2_tel; volatile uint32_t *v2_kaart; int v2_terugslag = 1;
static int B, H; static volatile uint32_t *rij, *rij_0, *grens;           /* tot grens mag er zonder kijken geschreven worden */
/* Elk woord precies een keer schrijven, op volgorde: ons bord telt de woorden. gcc 12 schreef het laatste woord van een lus soms twee keer, ook met volatile; vandaar de vaste instructies */
#if defined(__i386__) && !defined(V2_PROEF)
#define UIT(w) do { uint32_t w_ = (w); __asm__ volatile("movl %0, (%1)" : : "ri"(w_), "r"(rij) : "memory"); rij++; } while (0)
#define UITF(f) do { float f_ = (f); __asm__ volatile("fstps (%0)" : : "r"(rij), "t"(f_) : "memory", "st"); rij++; } while (0)
static inline void UITN(const uint32_t *w, int n) { volatile uint32_t *r = rij; __asm__ volatile("cld; rep; movsl" : "+c"(n), "+S"(w), "+D"(r) : : "memory", "cc"); rij = r; }
static inline void HAALN(int n) { volatile uint32_t *r = rij; int k; __asm__ volatile("1: movl (%3), %2; movl %2, (%0); addl $4, %0; decl %1; jnz 1b" : "+r"(r), "+r"(n), "=&r"(k) : "r"(vrt_fifo) : "memory", "cc"); rij = r; }
static inline void VULN(const uint32_t *w, int n) { volatile uint32_t *r = vrt_fifo; __asm__ volatile("cld; rep; movsl" : "+c"(n), "+S"(w), "+D"(r) : : "memory", "cc"); }     /* het venster van de FIFO is groot genoeg voor oplopende adressen */
#else
#define UIT(w) (*rij++ = (uint32_t)(w))
#define UITF(f) (*(volatile float *)rij++ = (f))
static void UITN(const uint32_t *w, int n) { while (n--) UIT(*w++); }
static void HAALN(int n) { while (n--) UIT(VRT_IN()); }
static void VULN(const uint32_t *w, int n) { while (n--) VRT_UIT(*w++); }
#endif
typedef union { float f; int32_t i; uint32_t u; } getal;

/* ---- de opdrachtenrij: een kring. De chip meldt tot waar hij gelezen heeft; aan het eind springt een pakket van soort 0 terug naar het begin */
#if defined(__i386__) && !defined(V2_PROEF)
static inline uint64_t klokslag(void) { uint64_t k; __asm__ volatile("rdtsc" : "=A"(k)); return k; }       /* alleen om te meten; een Pentium of beter */
#elif defined(__riscv)
uint64_t bord_klok(void);
#define klokslag bord_klok
#else
static uint64_t klokslag(void) { return 0; }
#endif
static int gelezen(void) { return ((LEES(0x1E8) >> 2) - (BASIS << 10)) & (RIJN - 1); }
static void wacht(int n) {
    long t = 0; int w = rij - rij_0, r; uint64_t sinds = klokslag();
    if (w + n + 2 > RIJN) {
        while ((r = gelezen()) == 0 || r > w) { v2_tel.wachten++; if (++t > 50000000) goto vast; }        /* eerst moet hij van het begin weg zijn */
        UIT(3 << 3 | (BASIS << 10) << 6); v2_tel.woorden += w; rij = rij_0; w = 0;
    }
    for (;;) {
        r = gelezen(); if (r <= w && !(w == 0 && r != 0)) { grens = rij_0 + RIJN - 2; break; }
        if (r > w + n + 1) { grens = rij_0 + r - 1; break; }
        v2_tel.wachten++; if (++t > 50000000) goto vast;
    }
    v2_tel.t_rij += klokslag() - sinds; return;
vast: v2_eind(); printf("de Voodoo neemt niets meer aan (%d, %d)\n", w, r); exit(1);
}
#define RUIMTE(n) do { if (rij + (n) > grens) wacht(n); } while (0)
static void reg1(int r, uint32_t w) { RUIMTE(2); UIT(1 | r << 3 | 1 << 15 | 1 << 16); UIT(w); }
#ifdef V2_PROEF
int v2_plaats(void) { return rij - rij_0; }
#endif
void v2_rust(void) { int k = 0; long t = 0; while (k < 3 && ++t < 50000000) k = LEES(0) >> 7 & 7 ? 0 : k + 1; }

/* ---- texturen: 565, 1555 (alfa 0 of 255), 4444 of 8 bits helderheid */
typedef struct { uint8_t fmt, n, lagen, lineair, mip, aspect; uint16_t b, h; float sb, sh; uint32_t bytes, tlod, voor; uint8_t *d[9]; int32_t adr[2]; uint32_t gebruik[2]; short keten; } tex_t;
static tex_t tex[MAX_TEX]; static uint32_t klok = 1;
static struct { int n; short t[MAX_TEX]; } op[2];                        /* wat er in elke eenheid staat, op volgorde van adres */
static struct { uint32_t modus, tlod, basis; } tmu_nu[2];
#define TEXMAAT (4 << 20)
#define LOKAAL (1u << 12 | 1 << 18 | 1 << 21 | 1 << 27)                  /* alleen de eigen textuur */
#define DONKER (1u << 14)                                                /* wat van TMU1 komt x (1 - eigen kleur): Quake bewaart de belichting omgekeerd */
static int breed16(const tex_t *t) { return t->fmt & 8 ? 2 : 1; }
static void eraf(int u, int i) { tex[op[u].t[i]].adr[u] = -1; memmove(op[u].t + i, op[u].t + i + 1, (--op[u].n - i) * sizeof(short)); }
static void weg(int u, int nr) { int i; if (tex[nr].adr[u] >= 0) for (i = 0; i < op[u].n; i++) if (op[u].t[i] == nr) { eraf(u, i); return; } }
static void plaats(int u, int nr) {                                      /* eerste gat dat groot genoeg is en niet over de grens van 2 MB loopt [B]; anders gaat de langst ongebruikte eruit */
    tex_t *t = &tex[nr]; int n = t->bytes, i, a, oud;
    for (;;) {
        for (i = 0, a = 0;; i++) {
            int tot = i < op[u].n ? tex[op[u].t[i]].adr[u] : TEXMAAT; if (a < 2 << 20 && a + n > 2 << 20) a = 2 << 20;
            if (tot - a >= n) { memmove(op[u].t + i + 1, op[u].t + i, (op[u].n - i) * sizeof(short)); op[u].t[i] = nr; op[u].n++; t->adr[u] = a; return; }
            if (i == op[u].n) break;
            if (tot + (int)tex[op[u].t[i]].bytes > a) a = tot + tex[op[u].t[i]].bytes;
        }
        for (oud = 0, i = 1; i < op[u].n; i++) if (tex[op[u].t[i]].gebruik[u] < tex[op[u].t[oud]].gebruik[u]) oud = i;
        eraf(u, oud); v2_tel.gewisseld++;
    }
}
static void regels(int u, tex_t *t, int l, int y, int h) {               /* regels van een laag, elk een pakket van soort 5 */
    int b = t->b >> l ? t->b >> l : 1, n = b * breed16(t), k = (n + 3) / 4; const uint32_t *w = (const uint32_t *)(t->d[l] + y * k * 4);
    for (; h; h--, y++) { RUIMTE(k + 2); UIT(5 | k << 3 | 3u << 30); UIT(u << 21 | (t->n + l) << 17 | y << 9); UITN(w, k); w += k; }
    v2_tel.texbytes += n * h;
}
static void tmu(int u, int nr, uint32_t meng) {                          /* eenheid u gaat textuur nr gebruiken; laden als hij er nog niet staat */
    tex_t *t = &tex[nr]; int l, nieuw = 0; uint32_t m, b;
    if (!t->lagen) return;
    if (t->adr[u] < 0) { plaats(u, nr); nieuw = 1; v2_tel.geladen++; }
    t->gebruik[u] = klok; m = 1 | (t->lineair ? 6 : 0) | t->fmt << 8 | (t->fmt & 8 ? 0 : 1u << 31) | meng; b = (t->adr[u] - t->voor) >> 3 & 0x7FFFF;
    if (tmu_nu[u].modus != m || tmu_nu[u].tlod != t->tlod) { RUIMTE(5); UIT(1 | (2 << u << 8 | 0xC0) << 3 | 1 << 15 | 4 << 16); UIT(m); UIT(t->tlod); UIT(0); UIT(b); tmu_nu[u].modus = m; tmu_nu[u].tlod = t->tlod; tmu_nu[u].basis = b; }
    else if (tmu_nu[u].basis != b) { reg1(2 << u << 8 | 0xC3, b); tmu_nu[u].basis = b; }
    if (nieuw) for (l = 0; l < t->lagen; l++) regels(u, t, l, 0, t->h >> l ? t->h >> l : 1);
}
static int eenheid, gebonden[2], env[2] = { GL_MODULATE, GL_MODULATE }, aan_tex[2];
void glKiesTextuur(GLenum e) { eenheid = e & 1 ? 1 : 0; }                /* 0x835E en 0x835F */
void glBindTexture(GLenum d, GLuint n) { if (n >= MAX_TEX) { printf("te veel texturen: %u\n", n); n = 0; } gebonden[eenheid] = n; }
static void maat(tex_t *t) {                                             /* na elke nieuwe laag: hoeveel geheugen, en waar de grootste laag zou beginnen als hij 256 breed was */
    int w = 256, h = 256, l; if (t->b >= t->h) h >>= t->aspect; else w >>= t->aspect;
    for (t->voor = 0, l = 0; l < t->n; l++) t->voor += (w >> l) * (h >> l) * breed16(t);
    for (t->bytes = 0, l = 0; l < t->lagen; l++) t->bytes += (t->b >> l ? t->b >> l : 1) * (t->h >> l ? t->h >> l : 1) * breed16(t);
    t->bytes = (t->bytes + 7) & ~7; t->sb = t->b >= t->h ? 256 : 256 >> t->aspect; t->sh = t->b >= t->h ? 256 >> t->aspect : 256;
    t->tlod = t->n << 2 | (t->n + (t->mip ? t->lagen - 1 : 0)) << 8 | (t->b >= t->h ? 1 << 20 : 0) | t->aspect << 21;
}
void glTexParameterf(GLenum d, GLenum w, float x) {
    tex_t *t = &tex[gebonden[eenheid]]; if (w == GL_TEXTURE_MAG_FILTER) t->lineair = x == GL_LINEAR; if (w == GL_TEXTURE_MIN_FILTER) t->mip = x >= GL_NEAREST_MIPMAP_NEAREST; if (t->lagen) maat(t);
}
static void vul(tex_t *t, int l, int y0, int hd, int b, int h, const uint8_t *d) {      /* omzetten; past de maat niet, dan het dichtstbijzijnde punt */
    int bd = t->b >> l ? t->b >> l : 1, n = (bd * breed16(t) + 3) & ~3, x, y;
    for (y = 0; y < hd; y++) {
        uint8_t *r = t->d[l] + (y0 + y) * n; const uint8_t *q = d + (hd == h ? y : y * h / hd) * b * (t->fmt == 3 ? 1 : 4);
        if (t->fmt == 3) { if (b == bd) memcpy(r, q, b); else for (x = 0; x < bd; x++) r[x] = q[x * b / bd]; continue; }
        for (x = 0; x < bd; x++) {
            const uint8_t *c = q + 4 * (b == bd ? x : x * b / bd);
            ((uint16_t *)r)[x] = t->fmt == 10 ? (c[0] >> 3) << 11 | (c[1] >> 2) << 5 | c[2] >> 3 : t->fmt == 11 ? (c[3] >> 7) << 15 | (c[0] >> 3) << 10 | (c[1] >> 3) << 5 | c[2] >> 3 : (c[3] >> 4) << 12 | (c[0] >> 4) << 8 | (c[1] >> 4) << 4 | c[2] >> 4;
        }
    }
}
static int macht(int x) { int m = 1; while (m < x && m < 256) m <<= 1; return m; }
void glTexImage2D(GLenum doel, int l, int intern, int b, int h, int rand, GLenum vorm, GLenum type, const void *d) {
    int nr = gebonden[eenheid], i, u, bd, hd; tex_t *t = &tex[nr]; if (l > 8) return;
    v2_stort();
    if (l == 0) {
        int fmt = 10, x = macht(b), y = macht(h), a = 0, g; if (vorm == GL_LUMINANCE || vorm == GL_INTENSITY) fmt = 3;
        else if (intern == 4 || intern == GL_RGBA) { const uint8_t *p = d; for (fmt = 11, i = 0; i < b * h; i++) if (p[4 * i + 3] != 0 && p[4 * i + 3] != 255) { fmt = 12; break; } }
        while (x > 8 * y) y <<= 1;                                       /* langer dan 8 op 1 kan de chip niet */
        while (y > 8 * x) x <<= 1;
        while (x << a < y || y << a < x) a++;
        for (g = x > y ? x : y, i = 0; 256 >> i > g; i++);
        if (!t->lagen || t->fmt != fmt || t->b != x || t->h != y || t->lagen > 1) { for (u = 0; u < 2; u++) if (t->lagen) weg(u, nr); for (u = 0; u < 9; u++) { free(t->d[u]); t->d[u] = 0; } }
        if (!t->lagen) t->adr[0] = t->adr[1] = -1;
        t->fmt = fmt; t->b = x; t->h = y; t->aspect = a; t->n = i; t->lagen = 1;
    } else if (l == t->lagen && t->n + l < 9) { t->lagen++; for (u = 0; u < 2; u++) weg(u, nr); } else return;
    bd = t->b >> l ? t->b >> l : 1; hd = t->h >> l ? t->h >> l : 1;
    if (!t->d[l] && !(t->d[l] = calloc(hd, (bd * breed16(t) + 3) & ~3))) { v2_eind(); printf("te weinig geheugen voor texturen\n"); exit(1); }
    maat(t); vul(t, l, 0, hd, b, h, d);
    if (l == 0) for (u = 0; u < 2; u++) if (t->adr[u] >= 0) { tmu(u, nr, LOKAAL); regels(u, t, 0, 0, hd); }     /* zelfde maat als eerst: op zijn plaats vervangen */
}
void v2_licht(int nr, int y, int h, const uint8_t *d) {
    tex_t *t = &tex[nr]; int u; if (!t->lagen || h <= 0) return;
    vul(t, 0, y, h, t->b, h, d); for (u = 0; u < 2; u++) if (t->adr[u] >= 0) { tmu(u, nr, u ? LOKAAL : DONKER); regels(u, t, 0, y, h); }
}
void glTexSubImage2D(GLenum doel, int l, int x, int y, int b, int h, GLenum vorm, GLenum type, const void *d) {
    tex_t *t = &tex[gebonden[eenheid]]; int u, j; if (!t->lagen || l) return;
    v2_stort();
    if (x == 0 && b == t->b) { vul(t, 0, y, h, b, h, d); }
    else { static uint8_t r[256 * 4]; for (j = 0; j < h; j++) { tex_t k = *t; uint8_t *q = t->d[0] + (y + j) * ((t->b * breed16(t) + 3) & ~3) + x * breed16(t); k.b = b; k.d[0] = r; vul(&k, 0, 0, 1, b, 1, (const uint8_t *)d + j * b * (t->fmt == 3 ? 1 : 4)); memcpy(q, r, b * breed16(t)); } }
    for (u = 0; u < 2; u++) if (t->adr[u] >= 0) { tmu(u, gebonden[eenheid], LOKAAL); regels(u, t, 0, y, h); }
}

/* ---- toestand */
static int aan_blend, aan_diepte, aan_alfa, aan_cull, zfunc = 1, zmasker = 1, cullkant = GL_BACK, bs = 4, bd = 0; static uint32_t reg_nu[4];
static void pad(uint32_t kleur, uint32_t alfa, uint32_t fbz) {           /* fbzColorPath, fogMode, alphaMode en fbzMode */
    if (kleur == reg_nu[0] && alfa == reg_nu[2] && fbz == reg_nu[3]) return;
    RUIMTE(5); UIT(1 | 0x41 << 3 | 1 << 15 | 4 << 16); UIT(kleur); UIT(0); UIT(alfa); UIT(fbz); reg_nu[0] = kleur; reg_nu[2] = alfa; reg_nu[3] = fbz;
}
#define PAD_TEX (1u | 1 << 2 | 1 << 26 | 1 << 27)
#define PAD_MAAL (PAD_TEX | 1 << 10 | 1 << 13 | 1 << 19 | 1 << 22)
#define ALTIJD (1u | 1 << 3 | 1 << 8 | 1 << 9 | 1 << 14)                 /* knippen, W-buffer, stippelen, kleur schrijven, achterste beeld */
static uint32_t fbz(void) { return ALTIJD | (aan_diepte ? 1 << 4 | zfunc << 5 | (zmasker ? 1 << 10 : 0) : 0); }
static uint32_t velden, kop_modus; static int met_kleur, met_w0, twee; static float s0, t0, s1, t1, dA, dB = 1;
static void toestand(void) {
    int tx = aan_tex[0]; tex_t *t = &tex[gebonden[0]]; twee = tx && aan_tex[1]; met_kleur = !tx || env[0] == GL_MODULATE;
    pad(!tx ? 1 << 26 : met_kleur ? PAD_MAAL : PAD_TEX, (aan_alfa ? 1u | 4 << 1 | 170u << 24 : 0) | (aan_blend ? 1 << 4 | bs << 8 | bd << 12 | 4 << 16 : 0), fbz());
    if (twee) { tmu(1, gebonden[0], LOKAAL); tmu(0, gebonden[1], DONKER); s1 = t->sb; t1 = t->sh; t = &tex[gebonden[1]]; s0 = t->sb; t0 = t->sh; }
    else if (tx) { tmu(0, gebonden[0], LOKAAL); s0 = t->sb; t0 = t->sh; }
    velden = (met_kleur ? 3 : 0) | 8 | (met_w0 && tx ? 16 : 0) | (tx ? 32 : 0) | (twee ? 128 : 0); kop_modus = (aan_cull ? 2 | (cullkant == GL_FRONT ? 4 : 0) : 0);
}
static void zet(GLenum w, int a) { switch (w) { case GL_TEXTURE_2D: aan_tex[eenheid] = a; break; case GL_BLEND: aan_blend = a; break; case GL_DEPTH_TEST: aan_diepte = a; break; case GL_ALPHA_TEST: aan_alfa = a; break; case GL_CULL_FACE: aan_cull = a; break; } }
void glEnable(GLenum w) { zet(w, 1); }
void glDisable(GLenum w) { zet(w, 0); }
void glCullFace(GLenum k) { cullkant = k; }
void glDepthFunc(GLenum f) { zfunc = f & 7; }
void glDepthMask(int m) { zmasker = m; }
static int factor(GLenum f) { switch (f) { case GL_ZERO: return 0; case GL_ONE: return 4; case GL_SRC_ALPHA: return 1; case GL_ONE_MINUS_SRC_ALPHA: return 5; case GL_DST_ALPHA: return 3; case GL_ONE_MINUS_DST_ALPHA: return 7; case GL_SRC_COLOR: case GL_DST_COLOR: return 2; default: return 6; } }
void glBlendFunc(GLenum s, GLenum d) { bs = factor(s); bd = factor(d); }
void glTexEnvf(GLenum a, GLenum b, float m) { env[eenheid] = m; }
void glClear(unsigned w) {
    v2_stort(); pad(reg_nu[0], reg_nu[2], 1 | (w & GL_COLOR_BUFFER_BIT ? 1 << 9 : 0) | (w & GL_DEPTH_BUFFER_BIT ? 1 << 10 : 0) | 1 << 14);
    reg1(0x4C, 0xFFFF); reg1(0x49, 0);
}
void glClearColor(float r, float g, float b, float a) {}
void glAlphaFunc(GLenum f, GLclampf r) {}                                /* altijd > 0,666 */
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

/* ---- matrices; in Quake staat het voorste vlak op w = 4 */
#define MAT_ANDERS() v2_stort()
#include "../../riscv/gl_matrix.h"
static float hb, hh, mx, my, nabij, schaal; static int vuil_vrt = 1;     /* halve maat en midden van het venster; schaal: W = schaal / w */
void glViewport(int x, int y, int b, int h) { v2_stort(); hb = b * .5f; hh = h * .5f; mx = x + hb; my = H - y - hh; vuil_vrt = 1; }
void glDepthRange(float a, float b) { dA = 1 - b; dB = b - a; met_w0 = a != 0 || b != 1; }
static void matrix(void) { if (!vuil) return; maal(mvp, pr, mv[top]); vuil = 0; vuil_vrt = 1; if (pr[11] != 0) { nabij = 4; schaal = 4; } else { nabij = .5f; schaal = 1; } }

/* ---- hoekpunten */
typedef struct { float x, y, w, s, t, ls, lt; uint32_t k; int uit; } punt_t;
static punt_t P[MAX_PUNT]; static int n_punt, soort; static float cs, ct, cls, clt; static uint32_t kl = ~0u;
static inline uint32_t byte_(float f) { getal g; g.f = f * 255.f + 12582912.f; g.i -= 0x4B400000; return g.i > 255 ? 255 : g.i < 0 ? 0 : g.i; }        /* een groot getal erbij optellen: de onderste bits zijn dan het hele getal */
void glColor4f(float r, float g, float b, float a) { kl = byte_(a) << 24 | byte_(r) << 16 | byte_(g) << 8 | byte_(b); }
void glColor3f(float r, float g, float b) { kl = 255u << 24 | byte_(r) << 16 | byte_(g) << 8 | byte_(b); }
void glColor4fv(const float *c) { glColor4f(c[0], c[1], c[2], c[3]); }
void glColor3ubv(const GLubyte *c) { kl = 255u << 24 | c[0] << 16 | c[1] << 8 | c[2]; }
void glTexCoord2f(float s, float t) { cs = s; ct = t; }
void glTexCoord2fv(const float *s) { cs = s[0]; ct = s[1]; }
void glMTexCoord2f(GLenum e, float s, float t) { if (e & 1) { cls = s; clt = t; } else { cs = s; ct = t; } }
/* 1 rechts, 2 links, 4 boven, 8 onder, 16 te dichtbij; kommagetallen vergelijken als hele getallen */
static inline int kant(const float *p) {
    const int32_t *i = (const int32_t *)p; int u = 0, w = i[2]; if (p[2] < nabij) u = 16, w = w < 0 ? 0 : w;
    if ((i[0] & 0x7FFFFFFF) > w) u |= i[0] < 0 ? 2 : 1;
    if ((i[1] & 0x7FFFFFFF) > w) u |= i[1] < 0 ? 8 : 4;
    return u;
}
static inline void draai(float *d, float x, float y, float z) {
    const float *m = mvp; d[0] = m[0] * x + m[4] * y + m[8] * z + m[12]; d[1] = m[1] * x + m[5] * y + m[9] * z + m[13]; d[2] = m[3] * x + m[7] * y + m[11] * z + m[15];
}
static float afstand(const punt_t *p, int v) { switch (v) { case 0: return p->w - p->x; case 1: return p->w + p->x; case 2: return p->w - p->y; case 3: return p->w + p->y; default: return p->w - nabij; } }
static int knip(const punt_t **in, int n, int vlakken) {                 /* Sutherland-Hodgman, het voorste vlak eerst */
    static punt_t nieuw[96]; static const punt_t *b1[96], *b2[96]; int k = 0, z, z0, i, j; const punt_t **a = in, **b = b1;
    for (z0 = 0; z0 < 5; z0++) if (vlakken >> (z = (z0 + 4) % 5) & 1) {   /* zelfde volgorde als microcode/muur.s */
        int m = 0; const punt_t *p = a[n - 1]; float dp = afstand(p, z);
        for (i = 0; i < n; i++) {
            const punt_t *q = a[i]; float dq = afstand(q, z);
            if ((dp >= 0) != (dq >= 0) && k < 96) {
                punt_t *r = &nieuw[k++]; float f = dp / (dp - dq); const float *fp = &p->x, *fq = &q->x; float *fr = &r->x; for (j = 0; j < 7; j++) fr[j] = fp[j] + (fq[j] - fp[j]) * f;
                if (p->k == q->k) r->k = p->k; else for (r->k = 0, j = 0; j < 32; j += 8) { int e = p->k >> j & 255, g = q->k >> j & 255; r->k |= (uint32_t)(e + (int)((g - e) * f)) << j; }
                b[m++] = r;
            }
            if (dq >= 0) b[m++] = q;
            p = q; dp = dq;
        }
        n = m; a = b; b = b == b1 ? b2 : b1; if (n < 3) return 0;
    }
    if (a != in) for (i = 0; i < n; i++) in[i] = a[i];
    return n;
}
static inline void punt_uit(const punt_t *p, float ds, float dt) {
    float q = 1 / p->w, W = q * schaal; UITF(mx + p->x * q * hb); UITF(my - p->y * q * hh);
    if (met_kleur) UIT(p->k);
    if (met_w0) { UITF(dA + dB * W); if (velden & 16) UITF(W); } else UITF(W);
    if (twee) { UITF(p->ls * s0 * W); UITF(p->lt * t0 * W); UITF((p->s - ds) * s1 * W); UITF((p->t - dt) * t1 * W); }
    else if (velden & 32) { UITF((p->s - ds) * s0 * W); UITF((p->t - dt) * t0 * W); }
}
#define KOP(code, n, modus) (3u | (code) << 3 | (n) << 6 | velden << 10 | (modus) << 22 | (velden & 3 ? 1u << 28 : 0))
static void reeks(const punt_t **v, int n, int code, int modus) {        /* code 1: waaier of strook, 0: losse driehoeken; hooguit 15 hoekpunten per pakket */
    float ds = 0, dt = 0; getal g; g.f = v[0]->s; if ((g.i & 0x7FFFFFFF) > 0x41800000) ds = (int)v[0]->s; g.f = v[0]->t; if ((g.i & 0x7FFFFFFF) > 0x41800000) dt = (int)v[0]->t;    /* ver weg van 0: hele herhalingen eraf */
    if (!code) ds = dt = 0;
    v2_tel.hoekpunten += n; v2_tel.driehoeken += code ? n - 2 : n / 3;
    while (n) { int k = n > 15 ? 15 : n; RUIMTE(1 + 10 * k); UIT(KOP(code, k, modus)); n -= k; while (k--) punt_uit(*v++, ds, dt); if (code) code = 2; }
}
static void veelhoek(const punt_t **v, int n) {
    int i, of = 0, en = 31; for (i = 0; i < n; i++) { of |= v[i]->uit; en &= v[i]->uit; }
    if (en || (of && (n = knip(v, n, of)) < 3)) return;
    reeks(v, n, 1, kop_modus | 1);
}
void glBegin(GLenum s) { matrix(); toestand(); soort = s; n_punt = 0; }
static void teken(void) {
    const punt_t *v[MAX_PUNT]; int n = n_punt, i, k, of = 0; if (n < 3) return;
    for (i = 0; i < n; i++) { v[i] = &P[i]; of |= P[i].uit; }
    switch (soort) {
    case GL_POLYGON: case GL_TRIANGLE_FAN: veelhoek(v, n); break;
    case GL_QUADS: for (i = 0; i + 3 < n; i += 4) veelhoek(v + i, 4); break;
    case GL_TRIANGLES: if (!of) reeks(v, n / 3 * 3, 0, kop_modus); else for (i = 0; i + 2 < n; i += 3) veelhoek(v + i, 3); break;
    case GL_TRIANGLE_STRIP:
        if (!of) reeks(v, n, 1, kop_modus);
        else for (i = 0; i + 2 < n; i++) { const punt_t *q[96]; k = i & 1; q[0] = &P[i + k]; q[1] = &P[i + !k]; q[2] = &P[i + 2]; veelhoek(q, 3); }
    }
}
void glVertex3f(float x, float y, float z) {
    punt_t *p = &P[n_punt]; draai(&p->x, x, y, z); p->s = cs; p->t = ct; p->ls = cls; p->lt = clt; p->k = kl; p->uit = kant(&p->x);
    if (++n_punt == 300 && soort == GL_TRIANGLES) { teken(); n_punt = 0; } else if (n_punt == MAX_PUNT) n_punt--;
}
void glVertex3fv(const float *v) { glVertex3f(v[0], v[1], v[2]); }
void glVertex2f(float x, float y) { glVertex3f(x, y, 0); }
void glEnd(void) { teken(); n_punt = 0; }
void v2_strook(int waaier, int n, const float *st, const uint8_t *q, const float *licht, float sterkte) {
    static float f[256]; punt_t *p = P; const punt_t *v[MAX_PUNT]; int i, of = 0; if (!f[1]) for (i = 0; i < 256; i++) f[i] = i;
    matrix(); toestand(); soort = waaier ? GL_TRIANGLE_FAN : GL_TRIANGLE_STRIP; if (n > MAX_PUNT) n = MAX_PUNT;
    for (i = 0; i < n; i++, p++, q += 4, st += 2) { draai(&p->x, f[q[0]], f[q[1]], f[q[2]]); p->s = st[0]; p->t = st[1]; p->k = 0xFF000000u | byte_(licht[q[3]] * sterkte) * 0x10101u; of |= p->uit = kant(&p->x); v[i] = p; }
    n_punt = n; if (of) teken(); else if (n > 2) reeks(v, n, 1, kop_modus | !!waaier);
}

/* ---- muren van de wereld: x y z, plaats in de textuur, plaats in de lichtkaart */
typedef struct { const float *v; uint32_t hand; short n, licht, verder; } muur_t;
static muur_t muur[MAX_MUUR]; static int n_muur, n_rij; static short begin_[MAX_TEX];
void v2_muur(const float *v, int n, uint32_t hand, int t, int licht) {
    muur_t *m; if (n_muur == MAX_MUUR || n > 64) v2_stort();
    if (!tex[t].keten) begin_[n_rij++] = t;                                /* keten: nummer van de laatste muur + 1, 0 = nog geen */
    m = &muur[n_muur]; m->v = v; m->n = n; m->hand = hand; m->licht = licht; m->verder = tex[t].keten - 1; tex[t].keten = ++n_muur;
}
static void muur_cpu(const muur_t *m) {
    float d[64][3]; const float *v = m->v; int n = m->n, i, of = 0, en = 31;
    if (n > 64) n = 64;
    for (i = 0; i < n; i++, v += 7) { int u; draai(d[i], v[0], v[1], v[2]); u = kant(d[i]); of |= u; en &= u; }
    if (en) return;
    v2_tel.muren++; v = m->v;
    if (of || n > 15) { const punt_t *r[96]; for (i = 0; i < n; i++, v += 7) { punt_t *p = &P[i]; memcpy(&p->x, d[i], 12); memcpy(&p->s, v + 3, 16); p->k = 0; r[i] = p; } if (of && (n = knip(r, n, of)) < 3) return; reeks(r, n, 1, 1); return; }
    v2_tel.hoekpunten += n; v2_tel.driehoeken += n - 2; RUIMTE(1 + 7 * n); UIT(KOP(1, n, 1));
    for (i = 0; i < n; i++, v += 7) { float q = 1 / d[i][2], W = q * schaal; UITF(mx + d[i][0] * q * hb); UITF(my - d[i][1] * q * hh); UITF(W); UITF(v[5] * s0 * W); UITF(v[6] * t0 * W); UITF(v[3] * s1 * W); UITF(v[4] * t1 * W); }
}

/* ---- de Vérité: hij bewaart de muren, en geeft er pakketten voor de Voodoo van terug. De processor brengt die over; elk pakket moet heel in de rij passen */
static uint32_t vrt_plek = 0x6000; static int nog, klaar; static uint32_t vul_[256]; static int vn;
static void haal(void) {
    int k = VRT_STAND(1) & 15; if (!k) { v2_tel.vrt_leeg++; return; }
    while (k) {
        if (!nog) { uint32_t w = VRT_IN(); k--; if ((w & 7) == 7) { klaar = 1; continue; } nog = (w & 7) == 3 ? (w >> 6 & 15) * 7 : w >> 16; RUIMTE(nog + 1); UIT(w); v2_tel.vrt_woorden += nog + 1; }
        else { int m = k < nog ? k : nog; k -= m; nog -= m; HAALN(m); }
    }
}
static void stuur(void) { int i = 0; while (i < vn) { int k = VRT_STAND(0) & 63; if (k > vn - i) k = vn - i; VULN(vul_ + i, k); i += k; haal(); } vn = 0; }
#define V(w) do { if (vn == 256) stuur(); vul_[vn++] = (w); } while (0)
static inline uint32_t fb(float f) { getal g; g.f = f; return g.u; }
uint32_t v2_poly(float *v, int n, int nr) {
    float ds = floorf(v[3]), dt = floorf(v[4]); int i; uint32_t a = vrt_plek; for (i = 0; i < n; i++) { v[7 * i + 3] -= ds; v[7 * i + 4] -= dt; }
    if (!vrt_mb || n > 40 || a + 8 + 32 * n > (uint32_t)vrt_mb << 20) return 0;
    vrt_plek += 8 + 32 * n; V(4 | n << 8); V(a); for (i = 0; i < n; i++, v += 7) { V(fb(v[0])); V(fb(v[1])); V(fb(v[2])); V(fb(v[3] * tex[nr].sb)); V(fb(v[4] * tex[nr].sh)); V(fb(v[5] * 256)); V(fb(v[6] * 256)); }
    stuur(); return a;
}
void v2_vrt_leeg(void) { vrt_plek = 0x6000; }
static void met_verite(void) {
    int i, j, licht = -1; const float *m = mvp;
    /* eerst alle texturen op hun plaats: laden gaat buiten de Vérité om, en moet voor zijn pakketten in de rij staan */
    klok++; for (i = 0; i < n_rij; i++) { tmu(1, begin_[i], LOKAAL); for (j = tex[begin_[i]].keten - 1; j >= 0; j = muur[j].verder) if (muur[j].licht != licht) tmu(0, licht = muur[j].licht, DONKER); }
    for (i = 0; i < n_rij; i++) { if (tex[begin_[i]].adr[1] < 0) return; for (j = tex[begin_[i]].keten - 1; j >= 0; j = muur[j].verder) if (tex[muur[j].licht].adr[0] < 0) return; }   /* te krap: de processor doet het */
    klaar = nog = 0; if (vuil_vrt) {
        V(1); V(fb(m[0])); V(fb(m[1])); V(fb(m[4])); V(fb(m[5])); V(fb(m[8])); V(fb(m[9])); V(fb(m[12])); V(fb(m[13])); V(fb(m[3])); V(fb(m[7])); V(fb(m[11])); V(fb(m[15]));
        V(2); V((int)(hb * 256)); V((int)(-hh * 256)); V((int)(mx * 256)); V((int)(my * 256)); vuil_vrt = 0; }
    for (i = 0; i < n_rij; i++) {
        tex_t *t = &tex[begin_[i]]; uint32_t md = 1 | (t->lineair ? 6 : 0) | t->fmt << 8 | (t->fmt & 8 ? 0 : 1u << 31) | LOKAAL, b = (t->adr[1] - t->voor) >> 3 & 0x7FFFF;
        if (tmu_nu[1].modus != md || tmu_nu[1].tlod != t->tlod || tmu_nu[1].basis != b) { V(3 | 5 << 8); V(1 | (4 << 8 | 0xC0) << 3 | 1 << 15 | 4 << 16); V(md); V(t->tlod); V(0); V(b); tmu_nu[1].modus = md; tmu_nu[1].tlod = t->tlod; tmu_nu[1].basis = b; }
        for (j = t->keten - 1; j >= 0; j = muur[j].verder) if (muur[j].hand) {
            tex_t *l = &tex[muur[j].licht]; b = (l->adr[0] - l->voor) >> 3 & 0x7FFFF; if (tmu_nu[0].basis != b) { V(3 | 2 << 8); V(1 | (2 << 8 | 0xC3) << 3 | 1 << 15 | 1 << 16); V(b); tmu_nu[0].basis = b; }     /* alle lichtkaarten hebben dezelfde soort en maat */
            V(5 | muur[j].hand << 8); v2_tel.vrt_muren++; muur[j].n = 0;
        }
    }
    V(3 | 1 << 8); V(7); stuur(); { long k = 0; while (!klaar) { haal(); if (++k > 20000000) { v2_eind(); printf("de Verite antwoordt niet\n"); exit(1); } } }
}
void v2_stort(void) {
    int i, j, n = n_muur; uint64_t sinds; if (!n) return;
    sinds = klokslag(); n_muur = 0; matrix(); pad(PAD_TEX, 0, fbz()); velden = 8 | 32 | 128; met_kleur = 0; twee = 1; s0 = t0 = 256; { int w0 = met_w0; met_w0 = 0;
    if (vrt_mb && n > 8 && schaal == 4) { met_verite(); v2_tel.t_vrt += klokslag() - sinds; }
    for (i = 0; i < n_rij; i++) {
        tex_t *t = &tex[begin_[i]]; int eerst = 1;
        for (j = t->keten - 1; j >= 0; j = muur[j].verder) if (muur[j].n) { if (eerst) { tmu(1, begin_[i], LOKAAL); s1 = t->sb; t1 = t->sh; eerst = 0; } tmu(0, muur[j].licht, DONKER); muur_cpu(&muur[j]); }
        t->keten = 0;
    }
    met_w0 = w0; } n_rij = 0; v2_tel.t_muur += klokslag() - sinds;
}

/* ---- het beeld */
void v2_begin(int b, int h) {
    int tegels = b / 64, maat_ = (b * h * 2 + 4095) >> 12, i; B = b; H = h;
    /* beeldmaat en plaats van de beelden. Een echte kaart wil ook zijn klok, DAC en beeldstraal ingesteld hebben, zoals Glide doet [A] */
    ZET(0x210, 1); ZET(0x214, tegels << 4); ZET(0x218, maat_ << 11); ZET(0x20C, h << 16 | (b - 1)); ZET(0x248, 0); ZET(0x320 | 2 << 10, 0); ZET(0x320 | 4 << 10, 0);
    for (i = 0; i < 33; i++) { int c = i < 32 ? i * 255 / 32 : 255; ZET(0x228, i << 24 | c * 0x10101); }             /* gammatabel recht */
    ZET(0x118, b); ZET(0x11C, h); ZET(0x108, 0); ZET(0x10C, 0); ZET(0x148, 0); ZET(0x130, 0xFFFF); ZET(0x110, ALTIJD);
    v2_rust(); ZET(0x1E0, BASIS | (BASIS + 63) << 16); ZET(0x1E8, BASIS << 12); ZET(0x24C, 1 << 8);
    rij = rij_0 = v2_kaart + RIJ / 4; grens = rij_0 + RIJN - 2; for (i = 0; i < 4; i++) reg_nu[i] = ~0u; for (i = 0; i < 2; i++) tmu_nu[i].modus = tmu_nu[i].basis = ~0u;
    for (i = 0; i < MAX_TEX; i++) tex[i].adr[0] = tex[i].adr[1] = -1;
    top = 0; memset(mv, 0, sizeof mv); glMatrixMode(GL_PROJECTION); glLoadIdentity(); glMatrixMode(GL_MODELVIEW); glLoadIdentity(); glViewport(0, 0, b, h); aan_tex[0] = 1;
}
void v2_eind(void) { if (!B) return; B = 0; v2_rust(); ZET(0x24C, 0); ZET(0x210, 0); }                             /* de monitor terug naar VGA */
/* Glide schrijft de wissel ook los: dan telt hij meteen mee als wachtend. Hoogstens een wissel vooruit lopen */
void v2_wissel(void) {
    long t = 0; int w = v2_terugslag ? 1 : 0; uint64_t sinds; v2_stort(); klok++; reg1(0x4A, w); ZET(0x128, w); v2_tel.beelden++; sinds = klokslag();
    while ((LEES(0) >> 28 & 7) > 1) { v2_tel.wissel++; if (++t > 50000000) { v2_eind(); printf("de Voodoo wisselt niet meer\n"); exit(1); } }
    v2_tel.t_wissel += klokslag() - sinds;
}
