// kern.h - een ternair taalmodel rekenen met alleen gehele getallen, zoals het later in de FPGA moet. Eigen werk; zie bitnet/README.md.
#ifndef KERN_H
#define KERN_H
#include <stdint.h>

// Een schaal: m * 2^e, met m in [2^23, 2^24), of m = 0. Er zijn er maar een paar per vector; de vectoren zelf zijn gewone gehele getallen.
typedef struct { uint32_t m; int32_t e; } Schaal;

typedef struct { int rij, kol; int8_t *w; Schaal g; } Matrix;           // w: -1, 0 of +1, rij voor rij
typedef struct { int n; int16_t *g; Schaal s; } Norm;                   // waarde = g * s

typedef struct { Norm an, as, fn, fs; Matrix q, k, v, o, op, neer; } Laag;

typedef struct {
    int d, lagen, koppen, hd, ffn, vocab, ctx;                          // ffn: breedte bij het trainen; een laag kan smaller zijn
    Schaal eps;                                                        // van RMSNorm
    Laag *l;
    Norm eind;
    int8_t *emb; int16_t *emb_s; Schaal emb_u;                          // regel t van de embedding: emb * emb_s[t] * emb_u
    int16_t *cs, *sn;                                                   // draaiing per plaats: [ctx][hd/2], 2.14
    int32_t exp2[1024];                                                 // 2^-(i/1024), 65536 = 1
} Model;

typedef struct { int kv, kop; } Breedte;                                // bits van q, k en v, en van de vector voor de uitvoerlaag

enum { M_REST, M_MAT, M_MAT_FFN, M_ROPE, M_KWAD, M_SOM2, M_PROD, M_DOT, M_SCORE, M_PSOM, M_WEEG, M_ATT, M_BIJ, M_UITV, M_LOGIT, M_N };
extern int64_t meet_max[M_N];                                           // grootste waarde die per stap voorkwam
extern const char *const meet_naam[M_N];

typedef struct Stand Stand;
Stand *stand_nieuw(const Model *m, Breedte b);
void stand_weg(Stand *s);
void stand_leeg(Stand *s);
// Een token erin; geeft de uitkomst per woord. De echte waarde is logit * *u. 0 = de context is vol.
const int64_t *stap(Stand *s, int token, Schaal *u);

Schaal s_van(uint64_t v, int e);
Schaal s_maal(Schaal a, Schaal b);
Schaal s_deel(Schaal a, Schaal b);
Schaal s_1wortel(Schaal a);
int64_t s_pas(int64_t a, Schaal s, int breuk);                          // rond(a * s * 2^breuk)
#ifndef FX
#define FX 16                                                           // de reststroom x heeft 16 bits achter de komma
#endif
#endif
