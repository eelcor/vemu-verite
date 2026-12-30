// ref.h - hetzelfde model met kommagetallen (double), alleen om de gehele versie mee te vergelijken. Volgt de beschrijving van trit: activaties op int8, de rest met komma.
#ifndef REF_H
#define REF_H
typedef struct { int rij, kol; const signed char *w; double g; } RMatrix;
typedef struct { const float *an, *as, *fn, *fs; RMatrix q, k, v, o, op, neer; } RLaag;
typedef struct { int d, lagen, koppen, ffn, vocab, ctx; double theta, eps; RLaag *l; const float *eind, *emb_s; const signed char *emb; } RModel;
typedef struct Ref Ref;
Ref *ref_nieuw(const RModel *m);
void ref_weg(Ref *r);
const double *ref_stap(Ref *r, int token);
#endif
