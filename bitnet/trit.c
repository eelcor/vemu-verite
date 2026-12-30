// trit.c - leest een .trit-bestand, zet de schalen om naar gehele getallen en laat het model schrijven. Eigen werk; het formaat komt van github.com/AutumnTrace/trit (docs/format.md).
// Kommagetallen staan alleen hier, bij het omzetten voor de start en in de vergelijking. Het schrijven zelf gebruikt kern.c en is helemaal geheel.
#include "kern.h"
#include "ref.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void fout(const char *s) { fprintf(stderr, "trit: %s\n", s); exit(1); }
static void *nieuw(size_t n, size_t b) { void *p = calloc(n ? n : 1, b); if (!p) fout("geen geheugen"); return p; }

// ------------------------------------------------------------ bestand
static uint8_t *B; static size_t BN;
static const uint8_t *deel(uint64_t p, uint64_t n) { if (p > BN || n > BN - p) fout("bestand is te kort of beschadigd"); return B + p; }
static uint32_t u32(uint64_t p) { const uint8_t *b = deel(p, 4); return b[0] | b[1] << 8 | b[2] << 16 | (uint32_t)b[3] << 24; }
static uint32_t u16(uint64_t p) { const uint8_t *b = deel(p, 2); return b[0] | b[1] << 8; }
static uint64_t u64(uint64_t p) { return u32(p) | (uint64_t)u32(p + 4) << 32; }
static float f32(uint64_t p) { uint32_t u = u32(p); float f; memcpy(&f, &u, 4); return f; }

typedef struct { const uint8_t *t; int n; } Stuk;
static Stuk *woord;
static struct { int a, b, c; } *samen;
static int samen_n, eos, alleen[256];
static uint64_t tabel; static int tabel_n;
static Model M; static RModel R;

typedef struct { int soort, rij, kol; float s; uint64_t p, n; } Tensor;
static Tensor zoek(const char *naam, int soort, int rij, int kol) {     // rij of kol -1: alles mag; kol 0: een rij getallen
    uint64_t p = tabel;
    for (int i = 0; i < tabel_n; i++) {
        int n = *deel(p, 1), hier = n == (int)strlen(naam) && !memcmp(deel(p + 1, n), naam, n), dim;
        Tensor t = {0, 0, 0, 0, 0, 0};
        p += 1 + n; t.soort = *deel(p, 1); dim = *deel(p + 1, 1); p += 2;
        if (dim < 1 || dim > 2) fout("tensor met een vreemde vorm");
        t.rij = (int)u32(p); if (dim == 2) t.kol = (int)u32(p + 4);
        p += 4 * dim; t.s = f32(p); t.p = u64(p + 4); t.n = u64(p + 12); p += 20;
        if (!hier) continue;
        if (t.soort != soort || t.rij < 1 || t.rij > 65536 || t.kol < 0 || t.kol > 65536 || (rij >= 0 && t.rij != rij) || (kol >= 0 && t.kol != kol)) fout("tensor past niet bij de kop");
        uint64_t nodig = soort == 0 ? 4ull * t.rij : (uint64_t)t.rij * (soort == 1 ? t.kol : (t.kol + 4) / 5);
        if (t.n != nodig) fout("tensor heeft een andere lengte dan verwacht");
        deel(t.p, t.n);
        return t;
    }
    fprintf(stderr, "trit: tensor %s ontbreekt\n", naam); exit(1);
}

static Schaal schaal(double v) { int e; if (!(v > 0) || isinf(v)) return s_van(0, 0); v = frexp(v, &e); return s_van((uint64_t)llround(ldexp(v, 40)), e - 40); }
static float *lees_f(const char *naam, int n) { Tensor t = zoek(naam, 0, n, 0); float *f = nieuw(n, 4); for (int i = 0; i < n; i++) { f[i] = f32(t.p + 4 * i); if (!isfinite(f[i])) fout("getal is niet eindig"); } return f; }
static int16_t *rond16(const float *f, int n, Schaal *s) {               // gezamenlijke schaal, 16 bits met teken
    double m = 0;
    int16_t *g = nieuw(n, 2);
    for (int i = 0; i < n; i++) if (fabs(f[i]) > m) m = fabs(f[i]);
    if (m == 0) { *s = s_van(0, 0); return g; }
    for (int i = 0; i < n; i++) g[i] = (int16_t)lround(f[i] / m * 32767);
    *s = schaal(m / 32767);
    return g;
}
static Norm lees_norm(const char *naam, int n, const float **ref) { Norm g; *ref = lees_f(naam, n); g.n = n; g.g = rond16(*ref, n, &g.s); return g; }
static Matrix lees_mat(const char *naam, int rij, int kol, RMatrix *ref) {
    Tensor t = zoek(naam, 2, rij, kol);
    Matrix w = {t.rij, t.kol, nieuw((size_t)t.rij * t.kol, 1), schaal(t.s)};
    const uint8_t *b = deel(t.p, t.n);
    for (int i = 0; i < t.rij; i++, b += (t.kol + 4) / 5)
        for (int j = 0; j < t.kol; j++) { static const int m[5] = {1, 3, 9, 27, 81}; if (b[j / 5] > 242) fout("byte buiten 0-242"); w.w[(size_t)i * t.kol + j] = (int8_t)(b[j / 5] / m[j % 5] % 3 - 1); }
    ref->rij = w.rij; ref->kol = w.kol; ref->w = w.w; ref->g = t.s;
    return w;
}
static void laad(const char *naam) {
    FILE *f = fopen(naam, "rb");
    long n;
    char s[64];
    if (!f) fout("kan het model niet openen");
    fseek(f, 0, SEEK_END); n = ftell(f); rewind(f);
    if (n < 64 || n > 1l << 30) fout("vreemde bestandsgrootte");
    B = nieuw(n, 1); BN = n; if (fread(B, 1, n, f) != BN) fout("lezen mislukt"); fclose(f);
    if (memcmp(B, "TRIT", 4) || u32(4) < 1 || u32(4) > 2) fout("geen .trit-bestand van versie 1 of 2");
    uint32_t v = u32(8), d = u32(12), l = u32(16), k = u32(20), h = u32(24), c = u32(28);
    if (v < 2 || v > 65536 || d < 2 || d > 4096 || l < 1 || l > 64 || k < 1 || k > 64 || d % k || d / k % 2 || h < 1 || h > 65536 || c < 1 || c > 4096) fout("maten in de kop kloppen niet");
    double theta = f32(40), eps = f32(44);
    eos = (int)u32(48); samen_n = (int)u32(52); tabel_n = (int)u32(56);
    if (eos < 0 || eos >= (int)v || samen_n < 0 || samen_n > 65536 || tabel_n < 0 || tabel_n > 4096 || !(theta > 0) || !(eps >= 0)) fout("waarden in de kop kloppen niet");
    uint64_t p = 64;
    woord = nieuw(v, sizeof *woord); samen = nieuw(samen_n, sizeof *samen);
    for (int i = 0; i < 256; i++) alleen[i] = -1;
    for (uint32_t i = 0; i < v; i++) { woord[i].n = *deel(p, 1); woord[i].t = deel(p + 1, woord[i].n); p += 1 + woord[i].n; if (woord[i].n == 1 && (int)i != eos) alleen[woord[i].t[0]] = (int)i; }
    for (int i = 0; i < samen_n; i++, p += 6) { samen[i].a = u16(p); samen[i].b = u16(p + 2); samen[i].c = u16(p + 4); if (samen[i].c >= (int)v) fout("samenvoeging buiten de woordenlijst"); }
    tabel = p;
    M.d = R.d = d; M.lagen = R.lagen = l; M.koppen = R.koppen = k; M.hd = d / k; M.ffn = R.ffn = h; M.vocab = R.vocab = v; M.ctx = R.ctx = c; R.theta = theta; R.eps = eps; M.eps = schaal(eps);
    Tensor e = zoek("embed.weight", 1, v, d);
    M.emb = (int8_t *)deel(e.p, e.n); R.emb = (const signed char *)M.emb;
    R.emb_s = lees_f("embed.scale", v); for (uint32_t i = 0; i < v; i++) if (R.emb_s[i] < 0) fout("negatieve schaal"); M.emb_s = rond16(R.emb_s, v, &M.emb_u);
    M.l = nieuw(l, sizeof *M.l); R.l = nieuw(l, sizeof *R.l);
    for (uint32_t i = 0; i < l; i++) {
        Laag *a = M.l + i; RLaag *r = R.l + i;
#define N(x) (snprintf(s, sizeof s, "layers.%u." x, i), s)
        a->q = lees_mat(N("wq"), d, d, &r->q); a->k = lees_mat(N("wk"), d, d, &r->k); a->v = lees_mat(N("wv"), d, d, &r->v); a->o = lees_mat(N("wo"), d, d, &r->o);
        a->op = lees_mat(N("w_up"), -1, d, &r->op); if (a->op.rij > (int)h) fout("FFN breder dan de kop zegt");
        a->neer = lees_mat(N("w_down"), d, a->op.rij, &r->neer);
        a->an = lees_norm(N("attn_norm"), d, &r->an); a->as = lees_norm(N("attn_sub_norm"), d, &r->as); a->fn = lees_norm(N("ffn_norm"), d, &r->fn); a->fs = lees_norm(N("ffn_sub_norm"), a->op.rij, &r->fs);
    }
    M.eind = lees_norm("norm", d, &R.eind);
    int h2 = M.hd / 2;
    M.cs = nieuw((size_t)c * h2, 2); M.sn = nieuw((size_t)c * h2, 2);
    for (uint32_t t = 0; t < c; t++) for (int i = 0; i < h2; i++) { double w = t * pow(theta, -2.0 * i / M.hd); M.cs[t * h2 + i] = (int16_t)lround(cos(w) * 16384); M.sn[t * h2 + i] = (int16_t)lround(sin(w) * 16384); }
    for (int i = 0; i < 1024; i++) M.exp2[i] = (int32_t)lround(65536 * exp2(-i / 1024.0));
}

// ------------------------------------------------------------ woorden. Buiten ASCII telt alles als letter [A]; het origineel kijkt naar de Unicode-soort.
static int soort(uint8_t c) { return c == ' ' || (c >= 9 && c <= 13) ? 0 : (c | 32) >= 'a' && (c | 32) <= 'z' ? 1 : c >= 128 ? 1 : c >= '0' && c <= '9' ? 2 : 3; }
static int brok(const uint8_t *t, int n) {                              // lengte van het volgende brok
    static const char *const af[] = {"'s", "'t", "'re", "'ve", "'m", "'ll", "'d"};
    for (int i = 0; i < 7; i++) { int k = (int)strlen(af[i]); if (k <= n && !memcmp(t, af[i], k)) return k; }
    int i = t[0] == ' ' && n > 1 && soort(t[1]) ? 1 : 0, s = soort(t[i]);
    while (i < n && soort(t[i]) == s) i++;
    return i;
}
static int in_tokens(const char *tekst, int *uit) {
    const uint8_t *t = (const uint8_t *)tekst;
    int n = (int)strlen(tekst), m = 0;
    while (n) {
        int k = brok(t, n), a = m;
        for (int i = 0; i < k; i++) { if (alleen[t[i]] < 0) fout("teken zit niet in de woordenlijst"); uit[m++] = alleen[t[i]]; }
        for (;;) {
            int best = samen_n;
            for (int i = a; i + 1 < m; i++) for (int r = 0; r < best; r++) if (samen[r].a == uit[i] && samen[r].b == uit[i + 1]) best = r;
            if (best == samen_n) break;
            int j = a;
            for (int i = a; i < m; j++) if (i + 1 < m && uit[i] == samen[best].a && uit[i + 1] == samen[best].b) { uit[j] = samen[best].c; i += 2; } else uit[j] = uit[i++];
            m = j;
        }
        t += k; n -= k;
    }
    return m;
}

// ------------------------------------------------------------ kiezen, ook geheel. temp en top_p in duizendsten.
static uint64_t rng;
static uint64_t toeval(void) { uint64_t z = rng += 0x9E3779B97F4A7C15ull; z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull; z = (z ^ (z >> 27)) * 0x94D049BB133111EBull; return z ^ (z >> 31); }
typedef struct { int64_t p; int i; } Kans;
static int minder(const void *a, const void *b) { const Kans *x = a, *y = b; return x->p != y->p ? (x->p < y->p ? 1 : -1) : x->i - y->i; }
static int beste(const int64_t *l) { int b = 0; for (int i = 1; i < M.vocab; i++) if (l[i] > l[b]) b = i; return b; }
static int kies(const int64_t *l, Schaal u, int temp, int top_p) {
    static Kans *k;
    int b = beste(l), n = 0;
    int64_t som = 0, tot = 0, r;
    if (!temp) return b;
    if (!k) k = nieuw(M.vocab, sizeof *k);
    u = s_maal(s_maal(u, s_van(12102203, -23)), s_deel(s_van(1000, 0), s_van(temp, 0)));
    for (int i = 0; i < M.vocab; i++) { int64_t a = s_pas(l[b] - l[i], u, 10); if (a >> 10 > 16) continue; k[n].p = M.exp2[a & 1023] >> (a >> 10); k[n].i = i; som += k[n++].p; }
    qsort(k, n, sizeof *k, minder);
    int m = 0;
    while (m < n && (tot * 1000 < som * top_p || !m)) tot += k[m++].p;
    r = (int64_t)((toeval() >> 40) * (uint64_t)tot >> 24);
    for (int i = 0; i < m; i++) if ((r -= k[i].p) < 0) return k[i].i;
    return k[m - 1].i;
}

static double verlies(const double *l, int doel) { double m = l[0], s = 0; for (int i = 1; i < M.vocab; i++) if (l[i] > m) m = l[i]; for (int i = 0; i < M.vocab; i++) s += exp(l[i] - m); return m + log(s) - l[doel]; }

// Schrijf `keer` stukken van n tokens met de kommaversie, geef ze ook aan de gehele versie en vergelijk elke uitkomst.
static void vergelijk(int keer, int n, Breedte br, int temp, int top_p) {
    double *z = nieuw(M.vocab, 8), kl = 0, va = 0, vb = 0, ergst = 0, gem = 0;
    int64_t *l = nieuw(M.vocab, 8);
    long tel = 0, gelijk = 0;
    for (int k = 0; k < keer; k++) {
        Stand *s = stand_nieuw(&M, br); Ref *r = ref_nieuw(&R);
        int t = eos;
        for (int i = 0; i < n && i < M.ctx; i++) {
            Schaal u; const int64_t *a = stap(s, t, &u); const double *b = ref_stap(r, t);
            double st = ldexp(u.m, u.e), laag = b[0], hoog = b[0], d = 0, sa = 0, sb = 0, ma, mb; int ba = beste(a), bb = 0;
            for (int j = 0; j < M.vocab; j++) { z[j] = a[j] * st; if (b[j] < laag) laag = b[j]; if (b[j] > hoog) { hoog = b[j]; bb = j; } if (fabs(z[j] - b[j]) > d) d = fabs(z[j] - b[j]); }
            if (hoog > laag) { d /= hoog - laag; gem += d; if (d > ergst) ergst = d; }
            ma = z[ba]; mb = hoog;
            for (int j = 0; j < M.vocab; j++) { sa += exp(z[j] - ma); sb += exp(b[j] - mb); }
            for (int j = 0; j < M.vocab; j++) { double pb = exp(b[j] - mb) / sb; if (pb > 0) kl += pb * ((b[j] - mb - log(sb)) - (z[j] - ma - log(sa))); }
            tel++; gelijk += ba == bb;
            for (int j = 0; j < M.vocab; j++) l[j] = llround((b[j] - hoog) * 1048576);
            int v = kies(l, s_van(1, -20), temp, top_p);
            va += verlies(z, v); vb += verlies(b, v);
            if (v == eos) break;
            t = v;
        }
        stand_weg(s); ref_weg(r);
    }
    printf("tokens %ld  zelfde eerste keus %.3f%%  KL %.6f  verlies geheel %.5f komma %.5f  verschil gem %.5f%% ergst %.5f%% van het bereik\n", tel, 100.0 * gelijk / tel, kl / tel, va / tel, vb / tel, 100 * gem / tel, 100 * ergst);
}

int main(int c, char **v) {
    const char *prompt = "", *lijst = 0;
    int n = 256, temp = 800, top_p = 900, keer = 0, meten = 0, ref = 0, los = 0, i;
    Breedte br = {8, 16};
    rng = 1;
    if (c < 2 || v[1][0] == '-') { puts("trit MODEL [--begin tekst] [--tokens n] [--temp 0.8] [--top-p 0.9] [--seed n] [--kv 8] [--kop 16] [--komma] [--meet] [--vergelijk stukken] [--logits 1,2,3] [--woorden 1]"); return 2; }
    for (i = 2; i < c; i++) {
        const char *a = v[i], *w = i + 1 < c ? v[i + 1] : 0;
        if (!strcmp(a, "--meet")) { meten = 1; continue; }
        if (!strcmp(a, "--komma")) { ref = 1; continue; }
        if (!w) fout("optie zonder waarde");
        i++;
        if (!strcmp(a, "--begin")) prompt = w; else if (!strcmp(a, "--tokens")) n = atoi(w); else if (!strcmp(a, "--temp")) temp = (int)lround(atof(w) * 1000); else if (!strcmp(a, "--top-p")) top_p = (int)lround(atof(w) * 1000);
        else if (!strcmp(a, "--seed")) rng = strtoull(w, 0, 10); else if (!strcmp(a, "--kv")) br.kv = atoi(w); else if (!strcmp(a, "--kop")) br.kop = atoi(w); else if (!strcmp(a, "--vergelijk")) keer = atoi(w); else if (!strcmp(a, "--logits")) lijst = w; else if (!strcmp(a, "--woorden")) los = atoi(w);
        else fout("onbekende optie");
    }
    if (br.kv < 2 || br.kv > 12 || br.kop < 2 || br.kop > 16 || temp < 0 || temp > 100000 || top_p < 1 || top_p > 1000) fout("waarde buiten bereik");
    laad(v[1]);
    if (keer) vergelijk(keer, n, br, temp, top_p);
    else if (lijst) {                                                   // per token een regel met alle uitkomsten
        Stand *s = stand_nieuw(&M, br); Ref *r = ref_nieuw(&R);
        for (char *e; *lijst; lijst = *e ? e + 1 : e) {
            int t = (int)strtol(lijst, &e, 10); Schaal u;
            const int64_t *a = ref ? 0 : stap(s, t, &u); const double *b = ref ? ref_stap(r, t) : 0;
            if (e == lijst || (!a && !b)) fout("verkeerd token of te veel");
            for (int j = 0; j < M.vocab; j++) printf("%.12g%c", a ? ldexp((double)a[j] * u.m, u.e) : b[j], j + 1 < M.vocab ? ' ' : '\n');
        }
    } else {
        int *tok = nieuw(strlen(prompt) + 1, sizeof *tok), m = in_tokens(prompt, tok), t = eos;
        if (los) { for (i = 0; i < m; i++) printf("%d\n", tok[i]); return 0; }
        Stand *s = stand_nieuw(&M, br); Ref *r = ref ? ref_nieuw(&R) : 0;
        int64_t *l = nieuw(M.vocab, 8);
        fputs(prompt, stdout);
        for (i = 0; i < m + n; i++) {
            Schaal u = s_van(1, -20);
            const int64_t *a = l;
            if (ref) { const double *b = ref_stap(r, t); if (!b) break; for (int j = 0; j < M.vocab; j++) l[j] = llround(b[j] * 1048576); } else if (!(a = stap(s, t, &u))) break;
            t = i < m ? tok[i] : kies(a, u, temp, top_p);
            if (i < m) continue;
            if (t == eos) break;
            fwrite(woord[t].t, 1, woord[t].n, stdout); fflush(stdout);
        }
        putchar('\n');
    }
    if (meten) for (i = 0; i < M_N; i++) { int b = 1; while (meet_max[i] >> (b - 1)) b++; fprintf(stderr, "%-28s %20lld  %2d bits met teken\n", meet_naam[i], (long long)meet_max[i], b); }
    return 0;
}
