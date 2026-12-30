// kern.c - zie kern.h. In dit bestand staat geen enkel kommagetal; de toets vertaalt het ook zonder kommaregisters.
//
// Waarom dit klein kan: een RMSNorm gevolgd door afronden op int8 is  q = rond(127 x g / max|x g|).  De wortel uit het gemiddelde kwadraat valt weg uit de
// getallen en komt alleen in de schaal terecht: een wortel en twee delingen per vector, geen per getal. Voor het kwadraat na ReLU geldt hetzelfde.
#include "kern.h"
#include <stdlib.h>
#include <string.h>

int64_t meet_max[M_N];
const char *const meet_naam[M_N] = {"reststroom x (16.16)", "som ternaire rij, attention", "som ternaire rij, FFN", "q en k na de draaiing", "ReLU in het kwadraat",
    "som van kwadraten", "x * g (normalisatie)", "q . k", "score, basis 2 (.10)", "som van de kansen", "weging van v", "som weging * v", "wat bij x komt (16.16)", "h . embedding", "logit"};
static inline void meet(int i, int64_t v) { if (v < 0) v = -v; if (v > meet_max[i]) meet_max[i] = v; }

// ------------------------------------------------------------ schalen
static int bits(uint64_t v) { int n = 0; while (v) { n++; v >>= 1; } return n; }
Schaal s_van(uint64_t v, int e) {
    Schaal r = {0, 0};
    if (!v) return r;
    int k = bits(v) - 24;
    if (k > 0) { v = ((v >> (k - 1)) + 1) >> 1; if (v >> 24) { v >>= 1; k++; } } else v <<= -k;
    r.m = (uint32_t)v; r.e = e + k;
    return r;
}
Schaal s_maal(Schaal a, Schaal b) { return s_van((uint64_t)a.m * b.m, a.e + b.e); }
Schaal s_deel(Schaal a, Schaal b) { return b.m ? s_van(((uint64_t)a.m << 26) / b.m, a.e - b.e - 26) : b; }
static uint32_t wortel(uint64_t v) {                                    // bit voor bit, naar beneden afgerond
    uint64_t r = 0, b = 1ull << 62;
    while (b > v) b >>= 2;
    for (; b; b >>= 2) if (v >= r + b) { v -= r + b; r = (r >> 1) + b; } else r >>= 1;
    return (uint32_t)r;
}
Schaal s_1wortel(Schaal a) {
    static const Schaal een = {1u << 23, -23};
    int k = 38 - (a.e & 1);                                             // zodat de exponent even wordt
    return a.m ? s_deel(een, s_van(wortel((uint64_t)a.m << k), (a.e - k) / 2)) : a;
}
int64_t s_pas(int64_t a, Schaal s, int breuk) {
    int k = -(s.e + breuk);
    int64_t p;
    if (!s.m || !a) return 0;
    int te = bits(a < 0 ? -(uint64_t)a : (uint64_t)a) - 38;             // meer dan 38 bits past niet naast de 24 van de schaal
    if (te > 0 && k > 0) { a /= (int64_t)1 << te; k -= te; }
    if (k <= 0) return bits(a < 0 ? -a : a) + 24 - k > 62 ? (a < 0 ? -INT64_MAX : INT64_MAX) : a * (int64_t)s.m * ((int64_t)1 << -k);
    if (k > 62) return 0;
    p = a * (int64_t)s.m;
    return p < 0 ? -((-p + ((int64_t)1 << (k - 1))) >> k) : (p + ((int64_t)1 << (k - 1))) >> k;
}

// ------------------------------------------------------------ vectoren
static int64_t grootste(const int64_t *x, int n) { int64_t m = 0; for (int i = 0; i < n; i++) { int64_t a = x[i] < 0 ? -x[i] : x[i]; if (a > m) m = a; } return m; }
static int64_t schuif(int64_t v, int k) { return k <= 0 ? v * ((int64_t)1 << -k) : v < 0 ? -((-v + ((int64_t)1 << (k - 1))) >> k) : (v + ((int64_t)1 << (k - 1))) >> k; }

// Breng x op hooguit b bits (met teken erbij b + 1): y = rond(top * x / max). Geeft de waarde van een stap in y, in stappen van x.
static Schaal rond_af(const int64_t *x, int n, int b, int16_t *y) {
    int64_t m = grootste(x, n), top = ((int64_t)1 << (b - 1)) - 1;
    if (!m) { memset(y, 0, n * sizeof *y); return s_van(0, 0); }
    int k = bits(m) - 30;                                               // eerst op 30 bits, dan is de deler altijd even nauwkeurig
    int64_t mk = schuif(m, k), r = (top << 40) / mk;
    for (int i = 0; i < n; i++) { int64_t v = schuif(schuif(x[i], k) * r, 40); y[i] = (int16_t)(v > top ? top : v < -top ? -top : v); }
    return s_deel(s_van(m, 0), s_van(top, 0));
}

// RMSNorm en afronden in een keer. nm: het aantal waarover het gemiddelde loopt. Geeft de echte waarde van een stap in y.
static Schaal norm(const Model *mo, const int64_t *x, Schaal sx, const Norm *g, int nm, int b, int16_t *y, int64_t *p) {
    int n = g->n, k;
    int64_t m = grootste(x, n);
    uint64_t som = 0;
    if (!m) { memset(y, 0, n * sizeof *y); return s_van(0, 0); }
    k = bits(m) - 15;                                                   // op 15 bits en een teken, past in een DSP van 18x19
    for (int i = 0; i < n; i++) { int64_t v = schuif(x[i], k); som += (uint64_t)(v * v); p[i] = v * g->g[i]; meet(M_PROD, p[i]); }
    sx.e += k;
    int64_t extra = s_pas(nm, s_deel(mo->eps, s_maal(sx, sx)), 0);      // eps, in dezelfde maat als de kwadraten
    som += extra > ((int64_t)1 << 60) ? (uint64_t)1 << 60 : (uint64_t)extra;
    meet(M_SOM2, (int64_t)som);
    Schaal r = s_1wortel(s_deel(s_van(som, 0), s_van(nm, 0)));
    return s_maal(s_maal(rond_af(p, n, b, y), g->s), r);
}

static void maal(const Matrix *w, const int16_t *x, int64_t *y, int plek) {
    for (int i = 0; i < w->rij; i++) {
        const int8_t *t = w->w + (size_t)i * w->kol;
        int32_t s = 0;
        for (int j = 0; j < w->kol; j++) s += t[j] * x[j];
        y[i] = s; meet(plek, s);
    }
}

// ------------------------------------------------------------ het model
struct Stand {
    const Model *m;
    Breedte b;
    int plaats;
    int16_t *k, *v;                                                     // [laag][plaats][d]
    Schaal *ks, *vs;                                                    // [laag][plaats][kop]
    int64_t *x, *a, *c, *e, *p, *logit;
    int16_t *q;
    int32_t *w, *sc;
};
Stand *stand_nieuw(const Model *m, Breedte b) {
    Stand *s = calloc(1, sizeof *s);
    size_t n = (size_t)m->lagen * m->ctx, br = m->ffn > m->d ? m->ffn : m->d;
    if (!s) return 0;
    s->m = m; s->b = b;
    s->k = calloc(n * m->d, 2); s->v = calloc(n * m->d, 2); s->ks = calloc(n * m->koppen, sizeof(Schaal)); s->vs = calloc(n * m->koppen, sizeof(Schaal));
    s->x = calloc(m->d, 8); s->a = calloc(br, 8); s->c = calloc(br, 8); s->e = calloc(br, 8); s->p = calloc(br, 8); s->logit = calloc(m->vocab, 8);
    s->q = calloc(br, 2); s->w = calloc(m->ctx, 4); s->sc = calloc(m->ctx, 4);
    if (!s->k || !s->v || !s->ks || !s->vs || !s->x || !s->a || !s->c || !s->e || !s->p || !s->logit || !s->q || !s->w || !s->sc) { stand_weg(s); return 0; }
    return s;
}
void stand_weg(Stand *s) {
    if (!s) return;
    free(s->k); free(s->v); free(s->ks); free(s->vs); free(s->x); free(s->a); free(s->c); free(s->e); free(s->p); free(s->logit); free(s->q); free(s->w); free(s->sc); free(s);
}
void stand_leeg(Stand *s) { s->plaats = 0; }

static void draai(const Model *m, int pos, int64_t *x) {
    int h2 = m->hd / 2;
    const int16_t *c = m->cs + (size_t)pos * h2, *s = m->sn + (size_t)pos * h2;
    for (int h = 0; h < m->koppen; h++, x += m->hd)
        for (int i = 0; i < h2; i++) {
            int64_t a = x[i], b = x[i + h2];
            x[i] = schuif(a * c[i] - b * s[i], 14); x[i + h2] = schuif(a * s[i] + b * c[i], 14);
            meet(M_ROPE, x[i]); meet(M_ROPE, x[i + h2]);
        }
}

static void bij(Stand *s, const Matrix *w, Schaal t) {                  // x += W * s->q
    maal(w, s->q, s->c, w->kol == s->m->d ? M_MAT : M_MAT_FFN);
    t = s_maal(t, w->g);
    for (int j = 0; j < s->m->d; j++) { int64_t v = s_pas(s->c[j], t, FX); meet(M_BIJ, v); s->x[j] += v; meet(M_REST, s->x[j]); }
}

static void attention(Stand *s, int laag) {
    static const Schaal log2e = {12102203, -23};                        // 1 / ln 2
    const Model *m = s->m;
    const Laag *l = m->l + laag;
    const int d = m->d, hd = m->hd, pos = s->plaats;
    const size_t bl = (size_t)laag * m->ctx;
    int16_t *k = s->k + bl * d, *v = s->v + bl * d;
    Schaal *ks = s->ks + bl * m->koppen, *vs = s->vs + bl * m->koppen, hs[64], top = {0, 0}, x1 = {1u << 23, -23 - FX};
    Schaal t = norm(m, s->x, x1, &l->an, d, 8, s->q, s->p);
    maal(&l->q, s->q, s->a, M_MAT); maal(&l->k, s->q, s->c, M_MAT); maal(&l->v, s->q, s->e, M_MAT);
    draai(m, pos, s->a); draai(m, pos, s->c);
    Schaal tq = s_maal(s_maal(t, l->q.g), s_1wortel(s_van(hd, 0)));     // 1 / wortel(hd) zit in de schaal van q
    for (int h = 0; h < m->koppen; h++) {
        int o = h * hd;
        ks[pos * m->koppen + h] = s_maal(rond_af(s->c + o, hd, s->b.kv, k + (size_t)pos * d + o), s_maal(t, l->k.g));
        vs[pos * m->koppen + h] = s_maal(rond_af(s->e + o, hd, s->b.kv, v + (size_t)pos * d + o), s_maal(t, l->v.g));
        int16_t *q = s->q + o;
        Schaal qs = s_maal(s_maal(rond_af(s->a + o, hd, s->b.kv, q), tq), log2e);
        int64_t hoogst = INT64_MIN, som = 0;
        int ve = -(1 << 20);
        for (int i = 0; i <= pos; i++) {
            const int16_t *ki = k + (size_t)i * d + o;
            int64_t z = 0;
            for (int j = 0; j < hd; j++) z += (int32_t)q[j] * ki[j];
            meet(M_DOT, z);
            z = s_pas(z, s_maal(qs, ks[i * m->koppen + h]), 10);        // machten van 2, 10 bits achter de komma
            if (z > 1 << 24) z = 1 << 24;
            if (z < -(1 << 24)) z = -(1 << 24);
            meet(M_SCORE, z); s->sc[i] = (int32_t)z;
            if (z > hoogst) hoogst = z;
            if (vs[i * m->koppen + h].m && vs[i * m->koppen + h].e > ve) ve = vs[i * m->koppen + h].e;
        }
        for (int i = 0; i <= pos; i++) {                                // softmax: kans is 2^-(afstand tot de hoogste), 65536 = 1
            int64_t a = hoogst - s->sc[i];
            Schaal u = vs[i * m->koppen + h];
            int64_t p = a >> 10 > 17 ? 0 : m->exp2[a & 1023] >> (a >> 10);
            som += p;
            int n = 24 + ve - u.e;                                      // meteen maal de schaal van v op die plaats: 17 bits
            s->w[i] = !u.m || n > 62 ? 0 : (int32_t)((p * u.m + ((int64_t)1 << (n - 1))) >> n);
            meet(M_WEEG, s->w[i]);
        }
        meet(M_PSOM, som);
        memset(s->a + o, 0, hd * sizeof *s->a);
        for (int i = 0; i <= pos; i++) if (s->w[i]) for (int j = 0; j < hd; j++) s->a[o + j] += (int64_t)s->w[i] * v[(size_t)i * d + o + j];
        for (int j = 0; j < hd; j++) meet(M_ATT, s->a[o + j]);
        hs[h] = s_deel(s_van(1, 24 + ve), s_van((uint64_t)som, 0));
        if (hs[h].e > top.e || (hs[h].e == top.e && hs[h].m > top.m) || !top.m) top = hs[h];
    }
    for (int h = 0; h < m->koppen; h++) { Schaal r = s_deel(hs[h], top); for (int j = 0; j < hd; j++) s->a[h * hd + j] = s_pas(s->a[h * hd + j], r, 0); }
    bij(s, &l->o, norm(m, s->a, top, &l->as, d, 8, s->q, s->p));
}

static void ffn(Stand *s, int laag) {
    const Model *m = s->m;
    const Laag *l = m->l + laag;
    Schaal x1 = {1u << 23, -23 - FX};
    Schaal t = s_maal(norm(m, s->x, x1, &l->fn, m->d, 8, s->q, s->p), l->op.g);
    maal(&l->op, s->q, s->a, M_MAT);
    for (int i = 0; i < l->op.rij; i++) { s->a[i] = s->a[i] > 0 ? s->a[i] * s->a[i] : 0; meet(M_KWAD, s->a[i]); }
    bij(s, &l->neer, norm(m, s->a, s_maal(t, t), &l->fs, m->ffn, 8, s->q, s->p));
}

const int64_t *stap(Stand *s, int token, Schaal *u) {
    const Model *m = s->m;
    Schaal es, x1 = {1u << 23, -23 - FX};
    if (s->plaats >= m->ctx || token < 0 || token >= m->vocab) return 0;
    es = s_maal(s_van((uint64_t)m->emb_s[token], 0), m->emb_u);
    for (int j = 0; j < m->d; j++) { s->x[j] = s_pas(m->emb[(size_t)token * m->d + j], es, FX); meet(M_REST, s->x[j]); }
    for (int i = 0; i < m->lagen; i++) { attention(s, i); ffn(s, i); }
    es = norm(m, s->x, x1, &m->eind, m->d, s->b.kop, s->q, s->p);
    for (int t = 0; t < m->vocab; t++) {
        const int8_t *e = m->emb + (size_t)t * m->d;
        int64_t z = 0;
        for (int j = 0; j < m->d; j++) z += (int32_t)s->q[j] * e[j];
        meet(M_UITV, z);
        s->logit[t] = z * m->emb_s[t]; meet(M_LOGIT, s->logit[t]);
    }
    *u = s_maal(es, m->emb_u);
    s->plaats++;
    return s->logit;
}
