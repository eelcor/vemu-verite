// kern.h - Needle 3 rekenen met alleen gehele getallen, zoals het later in de FPGA moet. Eigen werk; zie needle/README.md.
#ifndef NEEDLE_KERN_H
#define NEEDLE_KERN_H
#include <stdint.h>
#include "../bitnet/kern.h"                                              // Schaal (m * 2^e) en het rekenen daarmee

#define FX 16                                                           // vaste komma van de reststroom
#define FS 10                                                           // vaste komma van wat een sigmoide in gaat
#define GROEP 128

// Gewichten van 2 of 4 bits. Per groep van 128 draait een Walsh-Hadamard-matrix de invoer; dat zijn alleen optellingen.
// Waarde van een rij: g * som over de groepen van n[groep] * (c . gedraaide x).  Bij 2 bits is c -10, -3, 3 of 10.
typedef struct { int rij, kol; int16_t *c; int16_t *n; Schaal g; } CMat;
typedef struct { int n; int16_t *g; Schaal s; } Rij;                     // waarde = g * s

typedef struct {
    Rij n_in, qn, kn, post, pre, d1, d2, d3, d4, w[6], cv, cu, qt, kt, vt;   // de normen en post al met +1 erin; post ook maal de sigmoide van de poort
    int32_t *b2;                                                        // .FS+4
    CMat q, k, v, poort, uit, phi;                                      // phi: 4 regels voor, 4 na, 16 voor het mengen van de banen
    Schaal a[3]; int32_t b[24];                                         // .FS+6, met de verschuiving per baan erin
    int globaal, plek;                                                  // plek: nummer van het n-gramgeheugen, of -1
} NLaag;
typedef struct { CMat tab, k, v; Rij taps; } Gram;

typedef struct {
    int d, lagen, koppen, kvk, qk, v, hada, banen, venster, vocab, vakken, tabellen, plekken, ctx;
    NLaag *l; Gram *e; CMat emb; Rij eind; Schaal emb_s;
    int16_t p1[1024], p2[1024], *cs, *sn;
    int32_t exp2[1024];                                                 // 2^-(i/1024), 65536 = 1
    int32_t sig[16 << FS];                                              // sigmoide van 0 tot 16, 65536 = 1
} NModel;

typedef struct { int werk, act, sink; } Maten;                          // bits van tussenwaarden, bits van activaties, ronden voor het mengen
enum { N_STROOM, N_SOM, N_PLAT, N_LOGIT, N_AANTAL };
extern int64_t n_max[N_AANTAL];

typedef struct NStand NStand;
NStand *n_nieuw(const NModel *m, Maten b);
void n_weg(NStand *s);
void n_terug(NStand *s, int plaats);                                    // terug naar een eerdere plaats
int n_plaats(const NStand *s);
int n_stap(NStand *s, int token);                                       // een token erin; 0 = vol
Schaal n_uit(NStand *s, const int *welke, int n, int64_t *logit);       // uitkomst voor deze woorden (welke = 0: de eerste n)
const int64_t *n_vector(const NStand *s);                               // gemiddelde van de banen, .FX
#endif
