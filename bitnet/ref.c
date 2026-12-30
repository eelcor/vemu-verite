// ref.c - zie ref.h
#include "ref.h"
#include <math.h>
#include <stdlib.h>
struct Ref { const RModel *m; int plaats; double *k, *v, *x, *a, *b, *c, *h, *logit; };
Ref *ref_nieuw(const RModel *m) {
    Ref *r = calloc(1, sizeof *r);
    size_t n = (size_t)m->lagen * m->ctx * m->d, br = m->ffn > m->d ? m->ffn : m->d;
    r->m = m; r->k = calloc(n, 8); r->v = calloc(n, 8); r->x = calloc(m->d, 8); r->a = calloc(br, 8); r->b = calloc(br, 8); r->c = calloc(br, 8); r->h = calloc(br, 8); r->logit = calloc(m->vocab, 8);
    return r;
}
void ref_weg(Ref *r) { free(r->k); free(r->v); free(r->x); free(r->a); free(r->b); free(r->c); free(r->h); free(r->logit); free(r); }
static void norm(const RModel *m, const double *x, const float *g, int n, int nm, double *y) {
    double s = 0;
    for (int i = 0; i < n; i++) s += x[i] * x[i];
    s = 1 / sqrt(s / nm + m->eps);
    for (int i = 0; i < n; i++) y[i] = x[i] * s * g[i];
}
static void maal(const RMatrix *w, const double *x, double *y) {
    double m = 1e-5, s;
    signed char q[65536];
    for (int j = 0; j < w->kol; j++) if (fabs(x[j]) > m) m = fabs(x[j]);
    s = 127 / m;
    for (int j = 0; j < w->kol; j++) q[j] = (signed char)nearbyint(x[j] * s);
    for (int i = 0; i < w->rij; i++) {
        const signed char *t = w->w + (size_t)i * w->kol;
        int z = 0;
        for (int j = 0; j < w->kol; j++) z += t[j] * q[j];
        y[i] = z * (w->g / s);
    }
}
static void draai(const RModel *m, int pos, double *x) {
    int hd = m->d / m->koppen, h2 = hd / 2;
    for (int h = 0; h < m->koppen; h++, x += hd) for (int i = 0; i < h2; i++) {
        double w = pos * pow(m->theta, -2.0 * i / hd), a = x[i], b = x[i + h2];
        x[i] = a * cos(w) - b * sin(w); x[i + h2] = a * sin(w) + b * cos(w);
    }
}
const double *ref_stap(Ref *r, int token) {
    const RModel *m = r->m;
    const int d = m->d, hd = d / m->koppen, pos = r->plaats;
    double z[65536];
    if (pos >= m->ctx || token < 0 || token >= m->vocab) return 0;
    for (int j = 0; j < d; j++) r->x[j] = m->emb[(size_t)token * d + j] * (double)m->emb_s[token];
    for (int i = 0; i < m->lagen; i++) {
        const RLaag *l = m->l + i;
        double *k = r->k + (size_t)i * m->ctx * d, *v = r->v + (size_t)i * m->ctx * d;
        norm(m, r->x, l->an, d, d, r->h);
        maal(&l->q, r->h, r->a); maal(&l->k, r->h, k + (size_t)pos * d); maal(&l->v, r->h, v + (size_t)pos * d);
        draai(m, pos, r->a); draai(m, pos, k + (size_t)pos * d);
        for (int h = 0; h < m->koppen; h++) {
            double top = -1e300, som = 0;
            for (int t = 0; t <= pos; t++) {
                z[t] = 0;
                for (int j = h * hd; j < (h + 1) * hd; j++) z[t] += r->a[j] * k[(size_t)t * d + j];
                z[t] /= sqrt(hd); if (z[t] > top) top = z[t];
            }
            for (int t = 0; t <= pos; t++) som += z[t] = exp(z[t] - top);
            for (int j = h * hd; j < (h + 1) * hd; j++) { r->b[j] = 0; for (int t = 0; t <= pos; t++) r->b[j] += z[t] / som * v[(size_t)t * d + j]; }
        }
        norm(m, r->b, l->as, d, d, r->h); maal(&l->o, r->h, r->c);
        for (int j = 0; j < d; j++) r->x[j] += r->c[j];
        norm(m, r->x, l->fn, d, d, r->h); maal(&l->op, r->h, r->a);
        for (int j = 0; j < l->op.rij; j++) r->a[j] = r->a[j] > 0 ? r->a[j] * r->a[j] : 0;
        norm(m, r->a, l->fs, l->op.rij, m->ffn, r->h); maal(&l->neer, r->h, r->c);
        for (int j = 0; j < d; j++) r->x[j] += r->c[j];
    }
    norm(m, r->x, m->eind, d, d, r->h);
    for (int t = 0; t < m->vocab; t++) {
        double s = 0;
        for (int j = 0; j < d; j++) s += r->h[j] * m->emb[(size_t)t * d + j];
        r->logit[t] = s * m->emb_s[t];
    }
    r->plaats++;
    return r->logit;
}
