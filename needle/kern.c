// kern.c - zie kern.h. In dit bestand staat geen enkel kommagetal.
#include "kern.h"
#include <stdlib.h>
#include <string.h>

typedef int64_t I;
int64_t n_max[N_AANTAL];
static inline void meet(int i, I v) { if (v < 0) v = -v; if (v > n_max[i]) n_max[i] = v; }
static const Schaal EEN = {1u << 23, -23}, EPS = {8796093, -43}, X1 = {1u << 23, -23 - FX}, LOG2E = {12102203, -23};    // EPS = 1e-6

static int bits(uint64_t v) { return v ? 64 - __builtin_clzll(v) : 0; }
static I schuif(I v, int k) { return k <= 0 ? v * ((I)1 << -k) : k > 62 ? 0 : v < 0 ? -((-v + ((I)1 << (k - 1))) >> k) : (v + ((I)1 << (k - 1))) >> k; }
static I grootste(const I *x, int n) { I m = 0; for (int i = 0; i < n; i++) { I a = x[i] < 0 ? -x[i] : x[i]; if (a > m) m = a; } return m; }

// Vector op hooguit b bits (met teken) brengen met een schuif; geeft de schuif.
static int krimp(I *x, int n, int b) { int k = bits(grootste(x, n)) - (b - 1); if (k > 0) for (int i = 0; i < n; i++) x[i] = schuif(x[i], k); return k > 0 ? k : 0; }
static Schaal plus(Schaal a, Schaal b) {                                 // a + b, beide niet negatief
    if (!a.m || (b.m && b.e > a.e)) { Schaal c = a; a = b; b = c; }
    int k = a.e - b.e;
    return !b.m || k > 30 ? a : s_van(((uint64_t)a.m << 30) + ((uint64_t)b.m << (30 - k)), a.e - 30);
}
static Schaal hoger(Schaal s, int k) { s.e += k; return s; }

// y = rond(top * x / max), top = 2^(b-1) - 1. Geeft de waarde van een stap in y, in stappen van x.
static Schaal rond_af(const I *x, int n, int b, int16_t *y) {
    I m = grootste(x, n), top = ((I)1 << (b - 1)) - 1;
    if (!m) { memset(y, 0, n * sizeof *y); return s_van(0, 0); }
    int k = bits(m) - 30;
    I r = (top << 40) / schuif(m, k);
    for (int i = 0; i < n; i++) { I v = schuif(schuif(x[i], k) * r, 40); y[i] = (int16_t)(v > top ? top : v < -top ? -top : v); }
    return s_deel(s_van(m, 0), s_van(top, 0));
}
// 1 / wortel(gemiddelde van (x * sx)^2 + eps)
static Schaal een_rms(const I *x, int n, Schaal sx) {
    int k = bits(grootste(x, n)) - 15;
    uint64_t som = 0;
    for (int i = 0; i < n; i++) { I v = schuif(x[i], k); som += (uint64_t)(v * v); }
    if (!som) return s_1wortel(EPS);
    sx = hoger(sx, k); sx = s_maal(sx, sx);
    I extra = s_pas(n, s_deel(EPS, sx), 0);
    som += extra > ((I)1 << 58) ? (uint64_t)1 << 58 : (uint64_t)extra;
    return s_1wortel(s_maal(s_deel(s_van(som, 0), s_van((uint64_t)n, 0)), sx));
}
// y = x / rms(x) * g met b bits; geeft de schaal. x en y mogen dezelfde vector zijn.
static Schaal norm(const I *x, const Rij *g, Schaal sx, int b, I *y) {
    int n = g->n;
    if (x != y) memcpy(y, x, n * sizeof *y);
    sx = hoger(sx, krimp(y, n, 16));
    Schaal r = s_maal(een_rms(y, n, sx), sx);
    for (int i = 0; i < n; i++) y[i] *= g->g[i];
    return hoger(s_maal(r, g->s), krimp(y, n, b));
}

static I sigm(const NModel *m, I v, int f) {                            // sigmoide van v (.f), 65536 = 1
    I a = schuif(v < 0 ? -v : v, f - FS);
    I s = a >= 16 << FS ? 65536 : m->sig[a];
    return v < 0 ? 65536 - s : s;
}
static I exp2n(const NModel *m, I a) { return a >> 10 > 17 ? 0 : m->exp2[a & 1023] >> (a >> 10); }   // 2^-(a/1024)

// ------------------------------------------------------------ gewichten van 2 en 4 bits
static void draai_plat(const int16_t *x, int n, int16_t *y) {           // Walsh-Hadamard per groep, zonder de deling door wortel(128)
    memcpy(y, x, n * sizeof *y);
    for (int g = 0; g < n; g += GROEP)
        for (int h = 1; h < GROEP; h *= 2)
            for (int i = 0; i < GROEP; i += 2 * h)
                for (int j = i; j < i + h; j++) { int a = y[g + j], b = y[g + j + h]; y[g + j] = (int16_t)(a + b); y[g + j + h] = (int16_t)(a - b); }
    for (int i = 0; i < n; i++) meet(N_PLAT, y[i]);
}
static I regel(const CMat *w, int r, const int16_t *p) {
    const int16_t *c = w->c + (size_t)r * w->kol;
    int ng = w->kol / GROEP;
    const int16_t *n = w->n + (size_t)r * ng;
    I s = 0;
    for (int g = 0; g < ng; g++, c += GROEP, p += GROEP) { int32_t t = 0; for (int j = 0; j < GROEP; j++) t += c[j] * p[j]; s += (I)t * n[g]; }
    meet(N_SOM, s);
    return s;
}
static void maal(const CMat *w, const int16_t *p, I *y) { for (int r = 0; r < w->rij; r++) y[r] = regel(w, r, p); }

// ------------------------------------------------------------ de stand
struct NStand {
    const NModel *m; Maten b; int plaats;
    int *ids;
    int16_t *k, *v; Schaal *ks, *vs;                                    // KV-cache in int8
    I *hq, *hk, *hv, *he;                                               // vorige q, k en v (2 terug) en uitkomsten van het n-gramgeheugen (9 terug), alles bewaard
    I *x, *nx, *u, *y, *o, *p, *z, *t, *uit; int16_t *q8, *pl; int32_t *sc, *w;
};
NStand *n_nieuw(const NModel *m, Maten b) {
    NStand *s = calloc(1, sizeof *s);
    size_t c = m->ctx, L = m->lagen, n = 4096;
    s->m = m; s->b = b; s->ids = calloc(c, 4);
    s->k = calloc(L * c * m->kvk * m->qk, 2); s->v = calloc(L * c * m->kvk * m->v, 2); s->ks = calloc(L * c * m->kvk, sizeof(Schaal)); s->vs = calloc(L * c * m->kvk, sizeof(Schaal));
    s->hq = calloc(L * c * m->koppen * m->qk, 8); s->hk = calloc(L * c * m->kvk * m->qk, 8); s->hv = calloc(L * c * m->kvk * m->v, 8); s->he = calloc((size_t)m->plekken * c * m->d + 1, 8);
    I **v[] = {&s->x, &s->nx, &s->u, &s->y, &s->o, &s->p, &s->z, &s->t, &s->uit};
    for (int i = 0; i < 9; i++) *v[i] = calloc(n, 8);
    s->q8 = calloc(n, 2); s->pl = calloc(n, 2); s->sc = calloc(c, 4); s->w = calloc(c, 4);
    return s;
}
void n_weg(NStand *s) {
    void *v[] = {s->ids, s->k, s->v, s->ks, s->vs, s->hq, s->hk, s->hv, s->he, s->x, s->nx, s->u, s->y, s->o, s->p, s->z, s->t, s->uit, s->q8, s->pl, s->sc, s->w, s};
    for (unsigned i = 0; i < sizeof v / sizeof *v; i++) free(v[i]);
}
void n_terug(NStand *s, int plaats) { if (plaats >= 0 && plaats < s->plaats) s->plaats = plaats; }
int n_plaats(const NStand *s) { return s->plaats; }
const int64_t *n_vector(const NStand *s) { return s->uit; }

// ------------------------------------------------------------ n-gramgeheugen: x += sigmoide(x . k) * v
static void gram(NStand *s, const Gram *e, int plek, I *x) {
    const NModel *m = s->m;
    const int d = m->d, pos = s->plaats, per = m->tabellen / 2, ng = GROEP;
    int16_t *c = s->pl; I n[8];
    for (int t = 0; t < m->tabellen; t++) {                              // de opgeslagen regel is al gedraaid: twee keer draaien valt weg
        int orde = 2 + t / per;
        uint32_t a = 0x9E3779B9u * (uint32_t)(t + 1);
        for (int j = 0; j < orde; j++) a = (a ^ (uint32_t)(pos >= j ? s->ids[pos - j] : 0)) * 0x01000193u;
        a ^= a >> 15;
        size_t r = a % (uint32_t)m->vakken + (size_t)t * m->vakken;
        n[t] = pos >= orde - 1 ? e->tab.n[r] : 0;
        for (int j = 0; j < ng; j++) c[t * ng + j] = e->tab.c[r * ng + j];
    }
    Schaal kan = e->tab.g;
    for (int w = 0; w < 2; w++) {
        const CMat *M = w ? &e->v : &e->k;
        I *y = w ? s->he + ((size_t)plek * m->ctx + pos) * d : s->z;
        for (int r = 0; r < d; r++) {
            const int16_t *g = M->c + (size_t)r * M->kol; const int16_t *gn = M->n + (size_t)r * m->tabellen;
            I som = 0;
            for (int t = 0; t < m->tabellen; t++) { int32_t q = 0; for (int j = 0; j < ng; j++) q += g[t * ng + j] * c[t * ng + j]; som += (I)q * schuif(n[t] * gn[t], 8); }
            y[r] = s_pas(som, s_maal(s_maal(kan, M->g), (Schaal){(1u << 23), -23 + 8}), FX + 8);
            meet(N_SOM, som);
        }
    }
    I *p = s->p, *k = s->z, som = 0;
    memcpy(p, x, d * sizeof *p);
    Schaal sx = hoger(X1, krimp(p, d, 16)), sk = hoger(X1, -8 + krimp(k, d, 16));
    // rms(x) . rms(k) / wortel(d)
    uint64_t a = 0, b = 0;
    for (int i = 0; i < d; i++) { som += p[i] * k[i]; a += (uint64_t)(p[i] * p[i]); b += (uint64_t)(k[i] * k[i]); }
    a += (uint64_t)s_pas(d, s_deel(EPS, s_maal(sx, sx)), 0); b += (uint64_t)s_pas(d, s_deel(EPS, s_maal(sk, sk)), 0);
    Schaal r = s_maal(s_maal(s_1wortel(s_van(a, 0)), s_1wortel(s_van(b, 0))), s_deel(EEN, s_1wortel(s_van((uint64_t)d, 0))));
    I al = sigm(m, s_pas(som, r, FS + 4), FS + 4);
    for (int i = 0; i < d; i++) {
        I v = 0;
        for (int j = 0; j < 4 && pos >= 3 * j; j++) v += s->he[((size_t)plek * m->ctx + pos - 3 * j) * d + i] * e->taps.g[j * d + i];
        x[i] += s_pas(schuif(v, 12) * al, s_maal(e->taps.s, (Schaal){1u << 23, -23 + 12 - 16 - FX - 8}), FX);
    }
}

// ------------------------------------------------------------ attention
static void taps(I *hist, int n, int pos, const Rij *t, I *y) {          // y[i] = som van taps[j][i] * vorige[pos - j][i]
    memset(y, 0, n * sizeof *y);
    for (int j = 0; j < 3 && j <= pos; j++) { const I *h = hist + (size_t)(pos - j) * n; for (int i = 0; i < n; i++) y[i] += h[i] * t->g[j * n + i]; }
}
static Schaal kop(const NStand *s, I *x, const Rij *g, Schaal sx, int pos, int16_t *q) {   // normaliseren, draaien naar de plaats, int8
    const NModel *m = s->m; int h = g->n / 2;
    const int16_t *c = m->cs + (size_t)pos * h, *sn = m->sn + (size_t)pos * h;
    Schaal r = norm(x, g, sx, s->b.werk, x);
    for (int i = 0; i < h; i++) { I a = x[i], b = x[i + h]; x[i] = a * c[i] - b * sn[i]; x[i + h] = b * c[i] + a * sn[i]; }
    return s_maal(rond_af(x, 2 * h, s->b.act, q), hoger(r, -14));
}
static void attention(NStand *s, const NLaag *l, int laag, I *x) {
    const NModel *m = s->m;
    const int d = m->d, pos = s->plaats, H = m->koppen, K = m->kvk, qk = m->qk, V = m->v, nq = H * qk, nk = K * qk, nv = K * V;
    const size_t bl = (size_t)laag * m->ctx;
    I *hq = s->hq + bl * nq, *hk = s->hk + bl * nk, *hv = s->hv + bl * nv, *p = s->p, *o = s->o;
    Schaal t = norm(x, &l->n_in, X1, s->b.werk, p);
    t = s_maal(t, rond_af(p, d, s->b.act, s->q8));
    draai_plat(s->q8, d, s->pl);
    struct { const CMat *w; I *h; int n; } d3[3] = {{&l->q, hq, nq}, {&l->k, hk, nk}, {&l->v, hv, nv}};
    for (int a = 0; a < 3; a++) { I *y = d3[a].h + (size_t)pos * d3[a].n; maal(d3[a].w, s->pl, y); Schaal g = s_maal(t, d3[a].w->g); for (int i = 0; i < d3[a].n; i++) y[i] = s_pas(y[i], g, FX); }
    maal(&l->poort, s->pl, s->y);
    Schaal gp = s_maal(t, l->poort.g);

    int16_t *kc = s->k + bl * nk, *vc = s->v + bl * nv; Schaal *ks = s->ks + bl * K, *vs = s->vs + bl * K;
    taps(hk, nk, pos, &l->kt, p); for (int h = 0; h < K; h++) ks[pos * K + h] = kop(s, p + h * qk, &l->kn, hoger(l->kt.s, -FX), pos, kc + (size_t)pos * nk + h * qk);
    taps(hv, nv, pos, &l->vt, p); for (int h = 0; h < K; h++) vs[pos * K + h] = s_maal(rond_af(p + h * V, V, s->b.act, vc + (size_t)pos * nv + h * V), hoger(l->vt.s, -FX));
    taps(hq, nq, pos, &l->qt, p);
    Schaal wd = s_maal(s_1wortel(s_van((uint64_t)qk, 0)), LOG2E);
    int van = l->globaal || pos < m->venster ? 0 : pos - m->venster + 1;
    for (int h = 0; h < H; h++) {
        int g = h / (H / K), ve = -(1 << 20); I hoog = INT64_MIN, som = 0;
        Schaal qs = s_maal(kop(s, p + h * qk, &l->qn, hoger(l->qt.s, -FX), pos, s->q8), wd);
        for (int i = van; i <= pos; i++) {
            const int16_t *ki = kc + (size_t)i * nk + g * qk; int32_t z = 0;
            for (int j = 0; j < qk; j++) z += (int32_t)s->q8[j] * ki[j];
            I a = s_pas(z, s_maal(qs, ks[i * K + g]), 10);
            s->sc[i] = (int32_t)a; if (a > hoog) hoog = a;
            if (vs[i * K + g].m && vs[i * K + g].e > ve) ve = vs[i * K + g].e;
        }
        for (int j = 0; j < V; j++) o[h * V + j] = 0;
        for (int i = van; i <= pos; i++) {
            I e = exp2n(m, hoog - s->sc[i]); Schaal u = vs[i * K + g]; int n = 24 + ve - u.e; som += e;
            I w = !u.m || n > 62 ? 0 : schuif(e * u.m, n);
            const int16_t *vi = vc + (size_t)i * nv + g * V;
            if (w) for (int j = 0; j < V; j++) o[h * V + j] += w * vi[j];
        }
        Schaal hs = s_deel(s_van(1, 24 + ve), s_van((uint64_t)som, 0));
        for (int j = 0; j < V; j++) o[h * V + j] = s_pas(o[h * V + j], hs, FX + 8) * sigm(m, s_pas(s->y[h * V + j], gp, FS + 4), FS + 4);
    }
    t = s_maal(rond_af(o, H * V, s->b.act, s->q8), (Schaal){1u << 23, -23 - FX - 8 - 16});
    draai_plat(s->q8, H * V, s->pl); maal(&l->uit, s->pl, p);
    t = norm(p, &l->post, s_maal(t, l->uit.g), s->b.werk, p);
    for (int i = 0; i < d; i++) x[i] += s_pas(p[i], t, FX);
}

// ------------------------------------------------------------ de brede laag: drie keer een Kronecker-product van 32 x 32
static int kron(I *x, const Rij *a, const Rij *b, int bw, I *t) {
    enum { N = 32 };
    for (int i = 0; i < N; i++) for (int j = 0; j < N; j++) { I s = 0; for (int k = 0; k < N; k++) s += x[i * N + k] * b->g[k * N + j]; t[i * N + j] = s; }
    int e = krimp(t, N * N, bw);
    memset(x, 0, N * N * sizeof *x);
    for (int k = 0; k < N; k++) for (int i = 0; i < N; i++) { I w = a->g[k * N + i]; for (int j = 0; j < N; j++) x[i * N + j] += t[k * N + j] * w; }
    return e + krimp(x, N * N, bw);
}
static Schaal kr(const NStand *s, I *x, const NLaag *l, int w, Schaal t) { return s_maal(s_maal(t, s_maal(l->w[w].s, l->w[w + 1].s)), hoger(EEN, kron(x, &l->w[w], &l->w[w + 1], s->b.werk, s->t))); }
static void breed(NStand *s, const NLaag *l, I *x) {
    const NModel *m = s->m;
    const int d = m->d, n = m->hada, bw = s->b.werk;
    I *z = s->z, *y = s->p, *q = s->o, c[8], hoog = INT64_MIN, som = 0;
    Schaal tz = norm(x, &l->pre, X1, bw, z), t;
    for (int j = 0; j < 8; j++) { I a = 0; for (int i = 0; i < d; i++) a += z[i] * l->cv.g[i * 8 + j]; c[j] = s_pas(a, s_maal(s_maal(tz, l->cv.s), LOG2E), 10); if (c[j] > hoog) hoog = c[j]; }
    for (int j = 0; j < 8; j++) som += c[j] = exp2n(m, hoog - c[j]);
    for (int j = 0; j < 8; j++) c[j] = (c[j] << 15) / som;
    for (int i = 0; i < n; i++) y[i] = i < d ? z[i] * l->d1.g[i] : 0;
    t = s_maal(s_maal(tz, l->d1.s), hoger(EEN, krimp(y, n, bw)));
    t = kr(s, y, l, 0, t);
    Schaal cs = hoger(l->cu.s, -15);
    for (int i = 0; i < n; i++) {
        I k = 0; for (int j = 0; j < 8; j++) k += c[j] * l->cu.g[j * n + i];
        k = (1 << 14) + s_pas(k, cs, 14);                               // 1 + de voorwaarde
        I a = s_pas(y[m->p1[i]] * l->d2.g[i], s_maal(t, l->d2.s), FS + 4);   // eerst d2, dan maal k
        a = schuif(a * k, 14) + l->b2[i];
        q[i] = a * sigm(m, a, FS + 4);                                  // silu, .FS+4+16
    }
    t = (Schaal){1u << 23, -23 - FS - 4 - 16}; t.e += krimp(q, n, bw);
    t = kr(s, q, l, 2, t);
    for (int i = 0; i < n; i++) y[i] = q[m->p2[i]] * l->d3.g[i];
    t = s_maal(s_maal(t, l->d3.s), hoger(EEN, krimp(y, n, bw)));
    t = s_maal(kr(s, y, l, 4, t), l->d4.s);
    for (int i = 0; i < d; i++) x[i] += s_pas(y[i] * l->d4.g[i], t, FX);
}

// ------------------------------------------------------------ een laag: vier banen mengen, het blok, terugschrijven
static void laag(NStand *s, int i) {
    const NModel *m = s->m; const NLaag *l = m->l + i;
    const int d = m->d, n = m->banen;
    I *x = s->x, *u = s->u, *v = s->nx, g[24], K[4][4];
    memcpy(v, x, (size_t)n * d * sizeof *v);
    int k = krimp(v, n * d, 16);
    Schaal sv = hoger(X1, k);
    uint64_t som = 0; for (int j = 0; j < n * d; j++) som += (uint64_t)(v[j] * v[j]);
    som += (uint64_t)s_pas(n * d, s_deel(EPS, s_maal(sv, sv)), 0);
    Schaal t = s_maal(rond_af(v, n * d, s->b.act, s->q8), s_1wortel(s_deel(s_van(som, 0), s_van((uint64_t)(n * d), 0))));
    draai_plat(s->q8, n * d, s->pl);
    maal(&l->phi, s->pl, g);
    for (int j = 0; j < 24; j++) g[j] = s_pas(g[j], s_maal(s_maal(t, l->phi.g), l->a[j < 4 ? 0 : j < 8 ? 1 : 2]), FS + 6) + l->b[j];
    memset(u, 0, d * sizeof *u);
    for (int b = 0; b < n; b++) { I h = sigm(m, g[b], FS + 6); for (int j = 0; j < d; j++) u[j] += h * x[b * d + j]; }
    for (int j = 0; j < d; j++) u[j] = schuif(u[j], 16);
    I *y = s->uit; memcpy(y, u, d * sizeof *y);
    if (l->plek >= 0) gram(s, m->e + l->plek, l->plek, y);
    attention(s, l, i, y); breed(s, l, y);
    Schaal M[4][4]; I hoog = INT64_MIN;                                 // mengen: herhaald rijen en kolommen op 1 brengen
    for (int j = 8; j < 24; j++) { g[j] = s_pas(g[j], LOG2E, -6); if (g[j] > hoog) hoog = g[j]; }
    for (int a = 0; a < 16; a++) { I e = hoog - g[8 + a]; M[a / 4][a % 4] = s_van((uint64_t)m->exp2[e & 1023], -16 - (int)(e >> 10)); }   // van 2^-35 tot 1, dus elk een eigen exponent
    for (int r = 0; r < s->b.sink * 2; r++)
        for (int a = 0; a < n; a++) {
            Schaal q = {0, 0};
            for (int b = 0; b < n; b++) q = plus(q, r & 1 ? M[b][a] : M[a][b]);
            for (int b = 0; b < n; b++) { Schaal *w = r & 1 ? &M[b][a] : &M[a][b]; *w = s_deel(*w, q); }
        }
    for (int a = 0; a < n; a++) for (int b = 0; b < n; b++) K[a][b] = s_pas(1, M[a][b], 24);
    I na[4]; for (int b = 0; b < n; b++) na[b] = 2 * sigm(m, g[4 + b], FS + 6);
    for (int j = 0; j < d; j++) {
        I r[4], dy = y[j] - u[j];
        for (int a = 0; a < n; a++) { r[a] = 0; for (int b = 0; b < n; b++) r[a] += schuif(K[a][b], 6) * x[b * d + j]; r[a] = schuif(r[a], 18) + schuif(na[a] * dy, 16); }
        for (int a = 0; a < n; a++) { x[a * d + j] = r[a]; meet(N_STROOM, r[a]); }
    }
}

int n_stap(NStand *s, int token) {
    const NModel *m = s->m; const int d = m->d;
    if (s->plaats >= m->ctx || token < 0 || token >= m->vocab) return 0;
    s->ids[s->plaats] = token;
    for (int g = 0; g < d; g += GROEP) {                                // regel van de embedding terugdraaien
        I *t = s->t, nm = m->emb.n[(size_t)token * (d / GROEP) + g / GROEP];
        for (int j = 0; j < GROEP; j++) t[j] = m->emb.c[(size_t)token * d + g + j];
        for (int h = 1; h < GROEP; h *= 2) for (int i = 0; i < GROEP; i += 2 * h) for (int j = i; j < i + h; j++) { I a = t[j], b = t[j + h]; t[j] = a + b; t[j + h] = a - b; }
        for (int j = 0; j < GROEP; j++) { s->x[g + j] = s_pas(t[j] * nm, m->emb_s, FX); }
    }
    for (int b = 1; b < m->banen; b++) memcpy(s->x + b * d, s->x, d * sizeof *s->x);
    for (int i = 0; i < m->lagen; i++) laag(s, i);
    for (int j = 0; j < d; j++) { I a = 0; for (int b = 0; b < m->banen; b++) a += s->x[b * d + j]; s->uit[j] = schuif(a, 2); }
    s->plaats++;
    return 1;
}
Schaal n_uit(NStand *s, const int *welke, int n, int64_t *logit) {
    const NModel *m = s->m;
    Schaal t = norm(s->uit, &m->eind, X1, s->b.werk, s->p);
    t = s_maal(t, rond_af(s->p, m->d, s->b.act, s->q8));
    draai_plat(s->q8, m->d, s->pl);
    for (int i = 0; i < n; i++) { logit[i] = regel(&m->emb, welke ? welke[i] : i, s->pl); meet(N_LOGIT, logit[i]); }
    return s_maal(t, m->emb.g);
}
