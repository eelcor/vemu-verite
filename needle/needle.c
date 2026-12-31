// needle.c - leest een .cact-bestand (Needle 3), zet de getallen om voor kern.c en rekent opdrachten uit van de standaardinvoer. Zie needle/README.md.
#include "kern.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef struct { uint8_t soort, nd; uint32_t vorm[4]; const uint8_t *p; uint64_t n; uint32_t groep, bits; } Tensor;
static uint32_t hdr[49]; static float cb[28]; static Tensor *T; static int nt, tk;
static void stop(const char *w) { fprintf(stderr, "needle: %s\n", w); exit(2); }
static double half(const uint8_t *p) { unsigned h = p[0] | p[1] << 8, e = h >> 10 & 31, m = h & 1023; double v = e == 31 ? 0 : e ? ldexp(1024 + m, (int)e - 25) : ldexp(m, -24); if (e == 31) stop("oneindig getal in het model"); return h >> 15 ? -v : v; }
static Schaal schaal(double x) { int e; double f = frexp(x, &e); return x > 0 ? s_van((uint64_t)llround(ldexp(f, 40)), e - 40) : (Schaal){0, 0}; }
static const Tensor *volgende(int soort) { if (tk >= nt || T[tk].soort != soort) stop("andere volgorde dan verwacht"); return T + tk++; }

static Rij rij_van(const double *v, int n) {                            // 16 bits met een gezamenlijke schaal
    Rij r = {n, malloc(n * 2 + 2), {0, 0}}; double m = 1e-30;
    for (int i = 0; i < n; i++) if (fabs(v[i]) > m) m = fabs(v[i]);
    for (int i = 0; i < n; i++) r.g[i] = (int16_t)lround(v[i] / m * 32767);
    r.s = schaal(m / 32767); return r;
}
static double *getallen(int n) {
    const Tensor *t = volgende(1); double *v = malloc(n * sizeof *v + 8);
    if (t->n != 2ull * n) stop("andere maat dan verwacht");
    for (int i = 0; i < n; i++) v[i] = half(t->p + 2 * i);
    return v;
}
static Rij lees(int n, double plus, double maal) { double *v = getallen(n); for (int i = 0; i < n; i++) v[i] = (v[i] + plus) * maal; Rij r = rij_van(v, n); free(v); return r; }
// van/tot: alleen deze rijen. plat: de invoer wordt gedraaid zonder te delen door wortel(128), dus dat komt in de schaal.
static CMat matrix(const Tensor *t, int van, int tot, int plat) {
    int kol = (int)t->vorm[1], ng = kol / GROEP, b = (int)t->bits, n = tot - van;
    const float *c = b == 2 ? cb : cb + 12;
    if (t->soort != 3 || t->groep != GROEP || kol % GROEP || (b != 2 && b != 4) || t->n != (uint64_t)t->vorm[0] * (kol * b / 8 + ng * 2)) stop("onbekende gewichten");
    CMat w = {n, kol, malloc((size_t)n * kol * 2), malloc((size_t)n * ng * 2), {0, 0}};
    int16_t code[16]; double top = c[(1 << b) - 1], een = b == 2 ? top / 10 : top / 1023, m = 0;
    for (int i = 0; i < 1 << b; i++) code[i] = (int16_t)lround(c[i] / een);
    const uint8_t *nm = t->p + (size_t)t->vorm[0] * (kol * b / 8);
    for (int i = 0; i < n * ng; i++) { double v = half(nm + 2 * ((size_t)van * ng + i)); if (v > m) m = v; }
    for (int i = 0; i < n * ng; i++) w.n[i] = (int16_t)lround(half(nm + 2 * ((size_t)van * ng + i)) / m * 32767);
    for (size_t i = 0; i < (size_t)n * kol; i++) { size_t k = (size_t)van * kol + i; w.c[i] = code[b == 2 ? t->p[k / 4] >> (k % 4 * 2) & 3 : t->p[k / 2] >> (k % 2 * 4) & 15]; }
    w.g = schaal(een * m / 32767 / (plat ? sqrt(GROEP) : 1));
    return w;
}
static CMat heel(int plat) { const Tensor *t = volgende(3); return matrix(t, 0, (int)t->vorm[0], plat); }
static CMat onder(CMat a, CMat b, CMat c) {                             // drie matrices onder elkaar, met een gezamenlijke schaal
    CMat *d[3] = {&a, &b, &c}, r = {a.rij + b.rij + c.rij, a.kol, 0, 0, a.g}; int ng = a.kol / GROEP;
    r.c = malloc((size_t)r.rij * r.kol * 2); r.n = malloc((size_t)r.rij * ng * 2);
    for (int i = 1; i < 3; i++) if (d[i]->g.e > r.g.e || (d[i]->g.e == r.g.e && d[i]->g.m > r.g.m)) r.g = d[i]->g;
    for (int i = 0, o = 0; i < 3; o += d[i++]->rij) { memcpy(r.c + (size_t)o * r.kol, d[i]->c, (size_t)d[i]->rij * r.kol * 2); for (int j = 0; j < d[i]->rij * ng; j++) r.n[o * ng + j] = (int16_t)s_pas(d[i]->n[j], s_deel(d[i]->g, r.g), 0); }
    return r;
}

static NModel *open_model(const char *pad, int diepte, int ctx) {
    FILE *f = fopen(pad, "rb"); if (!f) stop("bestand niet gevonden");
    fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
    uint8_t *raw = malloc(n); if (fread(raw, 1, n, f) != (size_t)n || n < 400) stop("lezen mislukt");
    fclose(f); memcpy(hdr, raw, 196); memcpy(cb, raw + 196, 112);
    if (hdr[0] != 0x05E12A84 || hdr[2] != 28) stop("geen Needle 3-bestand");
    nt = (int)hdr[1]; T = calloc(nt, sizeof *T);
    for (int i = 0; i < nt; i++) {
        const uint8_t *r = raw + 308 + 44 * i; uint64_t o; Tensor *t = T + i;
        t->soort = r[0]; t->nd = r[1]; memcpy(t->vorm, r + 4, 16); memcpy(&o, r + 20, 8); memcpy(&t->n, r + 28, 8); memcpy(&t->groep, r + 36, 4); memcpy(&t->bits, r + 40, 4);
        if (o > (uint64_t)n || t->n > (uint64_t)n - o) stop("bestand is afgekapt");
        t->p = raw + o;
    }
    NModel *m = calloc(1, sizeof *m); int L = (int)hdr[10], NL = L; float th; memcpy(&th, hdr + 48, 4);
    m->vocab = hdr[5]; m->d = hdr[7]; m->koppen = hdr[8]; m->kvk = hdr[9]; m->qk = hdr[11]; m->v = hdr[12]; m->hada = hdr[14]; m->banen = hdr[15]; m->venster = hdr[16];
    m->vakken = hdr[20]; m->tabellen = hdr[22]; m->plekken = hdr[31]; m->ctx = ctx;
    if (m->hada != 1024 || m->banen != 4 || hdr[19] != 3 || hdr[23] != 4 || hdr[24] != 3 || hdr[25] || hdr[26] != 2 || hdr[27] != 2 || hdr[28] != 3 || hdr[21] != GROEP || m->koppen * m->v != m->d || m->d % GROEP) stop("deze maten zijn niet gebouwd");
    int keus[64] = {0, L - 1}, k = 2, d = m->d, h = m->hada; if (!diepte) diepte = L; if (diepte < 2 || diepte > L) stop("diepte klopt niet");
    while (k < diepte) { int b = 0; for (int i = 0; i < k - 1; i++) if (keus[i + 1] - keus[i] > keus[b + 1] - keus[b]) b = i; int nw = (keus[b] + keus[b + 1]) / 2; memmove(keus + b + 2, keus + b + 1, (k - b - 1) * sizeof *keus); keus[b + 1] = nw; k++; }
    { const Tensor *t = volgende(3); m->emb = matrix(t, 0, m->vocab, 1); m->emb_s = s_maal(m->emb.g, schaal(sqrt(d))); }
    NLaag *l = calloc(L, sizeof *l);
    for (int i = 0; i < L; i++) {
        NLaag *a = l + i;
        a->n_in = lees(d, 1, 1); a->q = heel(1); a->k = heel(1); a->v = heel(1);
        a->qt = lees(3 * m->koppen * m->qk, 0, 1); a->kt = lees(3 * m->kvk * m->qk, 0, 1); a->vt = lees(3 * m->kvk * m->v, 0, 1);
        a->qn = lees(m->qk, 1, 1); a->kn = lees(m->qk, 1, 1); a->poort = heel(1); a->uit = heel(1);
        double *p = getallen(d), *g = getallen(1); for (int j = 0; j < d; j++) p[j] = (p[j] + 1) / (1 + exp(-g[0])); a->post = rij_van(p, d); free(p); free(g);
        a->pre = lees(d, 1, 1); a->d1 = lees(h, 0, 1); a->d2 = lees(h, 0, 1);
        p = getallen(h); a->b2 = malloc(h * 4); for (int j = 0; j < h; j++) a->b2[j] = (int32_t)lround(p[j] * (1 << (FS + 4))); free(p);
        a->d3 = lees(h, 0, 1); a->d4 = lees(h, 0, 1);
        for (int j = 0; j < 6; j++) a->w[j] = lees(h, 0, 1);
        a->cv = lees(d * 8, 0, 1); a->cu = lees(8 * h, 0, 1); a->globaal = hdr[17 + i / 32] >> (i % 32) & 1; a->plek = -1;
    }
    double *a[3], *b[3]; const Tensor *phi[3]; int br[3] = {4, 4, 16};
    for (int j = 0; j < 3; j++) a[j] = getallen(L);
    for (int j = 0; j < 3; j++) b[j] = getallen(L * br[j]);
    for (int j = 0; j < 3; j++) phi[j] = volgende(3);
    for (int s = 0; s < 2; s++) { const Tensor *t = volgende(2); if (t->n != 4u * h) stop("andere maat dan verwacht"); for (int j = 0; j < h; j++) { float v; memcpy(&v, t->p + 4 * j, 4); (s ? m->p2 : m->p1)[j] = (int16_t)v; } }
    m->e = calloc(m->plekken, sizeof *m->e);
    for (int s = 0; s < m->plekken; s++) { m->e[s].tab = heel(0); m->e[s].k = heel(0); m->e[s].v = heel(0); m->e[s].taps = lees(4 * d, 0, 1); l[hdr[32 + s]].plek = s; }
    m->eind = lees(d, 1, 1);
    m->l = calloc(L, sizeof *l); m->lagen = diepte; (void)NL;
    for (int p = 0; p < diepte; p++) {
        int i = keus[p]; NLaag *w = m->l + p; *w = l[i];
        w->phi = onder(matrix(phi[0], i * 4, i * 4 + 4, 1), matrix(phi[1], i * 4, i * 4 + 4, 1), matrix(phi[2], i * 16, i * 16 + 16, 1));
        for (int j = 0; j < 3; j++) { if (a[j][i] <= 0) stop("factor van de banen is niet positief"); w->a[j] = schaal(a[j][i]); }
        for (int j = 0; j < 24; j++) { double v = j < 4 ? b[0][i * 4 + j] + (j == p % 4 ? 4 : -4) : j < 8 ? b[1][i * 4 + j - 4] - (j - 4 == p % 4 ? 0 : 4) : b[2][i * 16 + j - 8]; w->b[j] = (int32_t)lround(v * (1 << (FS + 6))); }
    }
    free(l);
    int h2 = m->qk / 2; m->cs = malloc((size_t)ctx * h2 * 2); m->sn = malloc((size_t)ctx * h2 * 2);
    for (int p = 0; p < ctx; p++) for (int i = 0; i < h2; i++) { double x = p / pow(th, 2.0 * i / m->qk); m->cs[p * h2 + i] = (int16_t)lround(cos(x) * 16384); m->sn[p * h2 + i] = (int16_t)lround(sin(x) * 16384); }
    for (int i = 0; i < 1024; i++) m->exp2[i] = (int32_t)lround(65536 * pow(2, -i / 1024.0));
    for (int i = 0; i < 16 << FS; i++) m->sig[i] = (int32_t)lround(65536 / (1 + exp(-i / (double)(1 << FS))));
    return m;
}

int main(int argc, char **argv) {
    int diepte = 0, ctx = 1024, tot = 0; Maten b = {16, 8, 20};
    if (argc < 2) stop("gebruik: needle model.cact [--diepte n] [--werk bits] [--act bits] [--ronden n] [--ctx n] [--tot laag]");
    for (int i = 2; i + 1 < argc; i += 2) { int v = atoi(argv[i + 1]); if (!strcmp(argv[i], "--diepte")) diepte = v; else if (!strcmp(argv[i], "--werk")) b.werk = v; else if (!strcmp(argv[i], "--act")) b.act = v; else if (!strcmp(argv[i], "--ronden")) b.sink = v; else if (!strcmp(argv[i], "--ctx")) ctx = v; else if (!strcmp(argv[i], "--tot")) tot = v; else stop("onbekende optie"); }
    NModel *m = open_model(argv[1], diepte, ctx); if (tot && tot < m->lagen) m->lagen = tot; NStand *s = n_nieuw(m, b);
    // t ids: verwerken | k ids: uitkomst voor deze woorden | a: alle uitkomsten | g n: zelf verder | b plaats: terug | v: vector | m: grootste waarden | p: tijd
    static char r[1 << 20]; int64_t *z = malloc(m->vocab * 8); double tijd = 0; int stappen = 0;
    while (fgets(r, sizeof r, stdin)) {
        char *p = r + 1, *e; int w[8192], n = 0;
        for (long v = strtol(p, &e, 10); e != p && n < 8192; v = strtol(p, &e, 10)) { w[n++] = (int)v; p = e; }
        clock_t c0 = clock(); int st0 = n_plaats(s);
        if (r[0] == 't') { int i = 0; while (i < n && n_stap(s, w[i])) i++; printf("%d", i); stappen += i; }
        else if (r[0] == 'b' && n) { n_terug(s, w[0]); printf("%d", n_plaats(s)); }
        else if (r[0] == 'k' || r[0] == 'a') { if (r[0] == 'a') n = m->vocab; for (int i = 0; r[0] == 'k' && i < n; i++) if (w[i] < 0 || w[i] >= m->vocab) w[i] = 0; Schaal u = n_uit(s, r[0] == 'k' ? w : 0, n, z); double g = ldexp(u.m, u.e); for (int i = 0; i < n; i++) printf("%.5f ", z[i] * g); }
        else if (r[0] == 'g' && n) for (int i = 0; i < w[0]; i++) { n_uit(s, 0, m->vocab, z); int k = 0; for (int j = 1; j < m->vocab; j++) if (z[j] > z[k]) k = j; printf("%d ", k); if (k == 1 || k == 5 || !n_stap(s, k)) break; stappen++; }
        else if (r[0] == 'v') for (int i = 0; i < m->d; i++) printf("%.5f ", ldexp((double)n_vector(s)[i], -FX));
        else if (r[0] == 'm') printf("stroom %lld (.16)  som van een rij %lld  gedraaide invoer %lld  uitvoer %lld", (long long)n_max[0], (long long)n_max[1], (long long)n_max[2], (long long)n_max[3]);
        else if (r[0] == 'p') printf("%.3f ms per stap, %d stappen", stappen ? tijd / stappen * 1e3 : 0, stappen);
        else printf("?");
        if (n_plaats(s) > st0) tijd += (double)(clock() - c0) / CLOCKS_PER_SEC;
        putchar('\n'); fflush(stdout);
    }
    return 0;
}
