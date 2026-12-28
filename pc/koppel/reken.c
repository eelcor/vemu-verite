/* reken.c - hetzelfde werk als microcode/koppel.s, met dezelfde invoer, op de processor: omrekenen, belichten, afknippen, projecteren, hellingen.
 * Hiermee is te zien wat de Vérité de processor scheelt. Schrijft rechtstreeks naar de registers van de Voodoo. */
#include <math.h>
#include "koppel.h"
typedef struct { float x, y, w, s, t, r, g, b; float iw, S, T; int X, Y, kant; } hoek;
static float m[12], hb, hh, mx, my, l[5], kr, kg, kb; static int ka;
#define I(x) ((int32_t)lrintf(x))
uint32_t ruil[2] = { 0x80, 0x124 };
static float fl(uint32_t w) { union { uint32_t u; float f; } v; v.u = w; return v.f; }

static void beeldplaats(hoek *h) {
    h->kant = (h->x > h->w) | (h->x < -h->w) << 1 | (h->y > h->w) << 2 | (h->y < -h->w) << 3 | (h->w < 4) << 4; if (h->kant) return;
    { float q = 1 / h->w; h->iw = 4 * q; h->X = I(h->x * q * hb + mx); h->Y = I(h->y * q * hh + my); h->S = h->s * h->iw * 67108864.f; h->T = h->t * h->iw * 67108864.f; h->iw *= 1073741824.f; }
}

static void driehoek(const hoek *a, const hoek *b, const hoek *c, int vlag, int om) {
    int x1 = b->X - a->X, y1 = b->Y - a->Y, x2 = c->X - a->X, y2 = c->Y - a->Y, o = x1 * y2 - y1 * x2, lang; float ax, ay, bx, by, k, d, e; const hoek *t;
    if (!o || ((vlag & KEER) && (om ? o < 0 : o > 0))) return;
    if (a->Y > b->Y) { t = a; a = b; b = t; o = -o; }
    if (b->Y > c->Y) { t = b; b = c; c = t; o = -o; if (a->Y > b->Y) { t = a; a = b; b = t; o = -o; } }
    lang = x1 | x1 >> 31; lang = (x1 < 0 ? -x1 : x1) | (x2 < 0 ? -x2 : x2) | (y1 < 0 ? -y1 : y1) | (y2 < 0 ? -y2 : y2);
    if ((o < 0 ? -o : o) < lang >> 2) return;                            /* dunner dan 1/64 punt */
    k = 16.f / o; ax = (a->X - b->X) * k; ay = (a->Y - b->Y) * k; bx = (b->X - c->X) * k; by = (b->Y - c->Y) * k;
#define PERX(v) (d = a->v - b->v, e = b->v - c->v, d * by - e * ay)
#define PERY(v) (e * ax - d * bx)
    ZET(0x08, a->X); ZET(0x0C, a->Y); ZET(0x10, b->X); ZET(0x14, b->Y); ZET(0x18, c->X); ZET(0x1C, c->Y);
    if (vlag & (KLEUR | LICHT)) {
        ZET(0x20, I(a->r)); ZET(0x24, I(a->g)); ZET(0x28, I(a->b)); ZET(0x30, ka << 12);
        ZET(0x40, I(PERX(r))); ZET(0x60, I(PERY(r))); ZET(0x44, I(PERX(g))); ZET(0x64, I(PERY(g))); ZET(0x48, I(PERX(b))); ZET(0x68, I(PERY(b))); ZET(0x50, 0); ZET(0x70, 0);
    }
    ZET(0x34, I(a->S)); ZET(0x38, I(a->T)); ZET(0x3C, I(a->iw));
    ZET(0x54, I(PERX(S))); ZET(0x74, I(PERY(S))); ZET(0x58, I(PERX(T))); ZET(0x78, I(PERY(T))); ZET(0x5C, I(PERX(iw))); ZET(0x7C, I(PERY(iw)));
    ZET(ruil[0], o < 0 ? 0x80000000u : 0);
}

static float afstand(const hoek *h, int k) { return k == 4 ? h->w - 4 : k == 0 ? h->w - h->x : k == 1 ? h->w + h->x : k == 2 ? h->w - h->y : h->w + h->y; }
static void knip(const hoek *a, const hoek *b, const hoek *c, int vlag, int om) {
    static const char R[5] = { 4, 0, 1, 2, 3 }; hoek p[2][10]; int n = 3, i, j, k, z = 0, kant = a->kant | b->kant | c->kant; p[0][0] = *a; p[0][1] = *b; p[0][2] = *c;
    for (k = 0; k < 5; k++) if (kant >> R[k] & 1) {
        const hoek *q = p[z], *v = q + n - 1; hoek *u = p[z ^ 1]; float dv = afstand(v, R[k]); j = 0;
        for (i = 0; i < n; i++) {
            const hoek *h = q + i; float dh = afstand(h, R[k]);
            if ((dv < 0) != (dh < 0)) { float f = dv / (dv - dh); hoek *g = u + j++;
                g->x = v->x + (h->x - v->x) * f; g->y = v->y + (h->y - v->y) * f; g->w = v->w + (h->w - v->w) * f; g->s = v->s + (h->s - v->s) * f; g->t = v->t + (h->t - v->t) * f;
                g->r = v->r + (h->r - v->r) * f; g->g = v->g + (h->g - v->g) * f; g->b = v->b + (h->b - v->b) * f; }
            if (dh >= 0) u[j++] = *h;
            v = h; dv = dh;
        }
        n = j; z ^= 1; if (n < 3) return;
    }
    for (i = 0; i < n; i++) { hoek *h = &p[z][i]; if (h->w < 4) h->w = 4; if (h->x > h->w) h->x = h->w; if (h->x < -h->w) h->x = -h->w; if (h->y > h->w) h->y = h->w; if (h->y < -h->w) h->y = -h->w; beeldplaats(h); }
    for (i = 2; i < n; i++) driehoek(&p[z][0], &p[z][i - 1], &p[z][i], vlag, om);
}

static const uint32_t *veelhoek(const uint32_t *w, int n, int vlag) {
    hoek v[3]; int i, k = 0, om = vlag >> 5 & 1; float bs = 0, bt = 0;
    for (i = 0; i < n; i++) {
        hoek *h = &v[k]; float x = fl(w[0]), y = fl(w[1]), z = fl(w[2]);
        h->x = m[0] * x + m[2] * y + m[4] * z + m[6]; h->y = m[1] * x + m[3] * y + m[5] * z + m[7]; h->w = m[8] * x + m[9] * y + m[10] * z + m[11]; h->s = fl(w[3]); h->t = fl(w[4]); w += 5;
        if (!i && vlag & HERHAAL) { bs = floorf(h->s); bt = floorf(h->t); }
        h->s -= bs; h->t -= bt;
        if (vlag & KLEUR) { uint32_t c = *w++; h->r = (c >> 16 & 255) * 4096.f; h->g = (c >> 8 & 255) * 4096.f; h->b = (c & 255) * 4096.f; ka = c >> 24; }
        else if (vlag & LICHT) { float d = fl(w[0]) * l[0] + fl(w[1]) * l[1] + fl(w[2]) * l[2]; w += 3; d = d > 0 ? l[3] + d * l[4] : l[3]; h->r = kr * d; h->g = kg * d; h->b = kb * d; }
        else h->r = h->g = h->b = 0;
        beeldplaats(h);
        if (i >= 2) {
            if (!(v[0].kant & v[1].kant & v[2].kant)) { if (v[0].kant | v[1].kant | v[2].kant) knip(&v[0], &v[1], &v[2], vlag, om); else driehoek(&v[0], &v[1], &v[2], vlag, om); }
            om ^= 1;                                                      /* de vensters wisselen van plaats: de draairichting keert elke keer om */
        }
        if (++k == 3) k = vlag & STROOK ? 0 : 1;
    }
    return w;
}

void reken(const uint32_t *w, int n) {
    const uint32_t *e = w + n; int i;
    while (w < e) {
        uint32_t k = *w++; int a = k >> 8 & 0xFFFF;
        switch (k & 255) {
        case 1: w = veelhoek(w, a, k >> 24); break;
        case 2: { const uint32_t *q = w + a; while (w < q) { uint32_t r = *w & 0xFFFFFF; for (i = *w++ >> 24; i; i--, r += 4) ZET(doel(r), *w++); } break; }
        case 3: for (i = 0; i < 12; i++) m[i] = fl(*w++); break;
        case 4: hb = (int32_t)w[0]; hh = (int32_t)w[1]; mx = (int32_t)w[2]; my = (int32_t)w[3]; w += 4; break;
        case 5: for (i = 0; i < 5; i++) l[i] = fl(*w++); kr = (*w >> 16 & 255) * 4096.f; kg = (*w >> 8 & 255) * 4096.f; kb = (*w & 255) * 4096.f; ka = *w++ >> 24; break;
        }
    }
}

/* ---- de andere helft van KORT: de Vérité leverde omgerekende hoekpunten, hier komen de hellingen erbij */
int kort_wissels;
int kort(const uint32_t *w, int n) {
    static hoek p[3]; static const uint8_t AANTAL[8] = { 0, 1, 1, 2, 1, 2, 2, 3 }; int i, af = 0; ka = 255;
    while (af < n) {
        uint32_t k = w[af]; int kleur = k >> 3 & 1, l = k >> 31 ? AANTAL[k & 7] * (4 + kleur) : (int)(k >> 24); const uint32_t *q = w + af + 1;
        if (af + 1 + l > n) break;
        af += 1 + l;
        if (!(k >> 31)) { uint32_t r = k & 0xFFFFFF; for (i = 0; i < l; i++, r += 4) { ZET(doel(r), q[i]); if (r == 0x128) kort_wissels++; } continue; }
        for (i = 0; i < 3; i++) if (k >> i & 1) {
            hoek *h = &p[i]; h->X = q[0] >> 16; h->Y = q[0] & 0xFFFF; h->S = (int32_t)q[1]; h->T = (int32_t)q[2]; h->iw = (int32_t)q[3]; q += 4;
            if (kleur) { h->r = (int32_t)(q[0] >> 21 << 9); h->g = (int32_t)((q[0] >> 10 & 0x7FF) << 9); h->b = (int32_t)((q[0] & 0x3FF) << 10); q++; }
        }
        driehoek(&p[0], &p[1], &p[2], kleur ? KLEUR : 0, 0);
    }
    return af;
}
