// pak.c - zet een .trit-bestand klaar voor trit_kern.sv: de inhoud van alle geheugens en het programma. Kan ook de verwachte uitkomsten geven, uitgerekend met kern.c zelf.
//   pak MODEL P BYTES maten                          de maten als opties voor de simulator: KOPPEN LAGEN VOCAB FFN CTX WDIEP GDIEP
//   pak MODEL P BYTES hex CTX > laad.hex             per regel vak (2), rij (4), deel (2), 40 bits (10 cijfers)
//   pak MODEL P BYTES uit CTX TOKENS WIL             per token (een lijst met komma's) wat eruit moet komen; WIL is een lijst van 0 en 1
//   pak MODEL P BYTES schrijf CTX N BEGIN            schrijf N tokens zonder toeval na BEGIN; geeft de tokens
//   pak MODEL P BYTES tokens CTX BEGIN               het eindtoken en de tokens van BEGIN
//   pak MODEL P BYTES woorden                        per token een regel met de tekens, in hex
#define main trit_main
#include "../trit.c"
#undef main
#include "../kern.c"

static int P, BY, HD2, CT;
static unsigned __int128 vol; static int vol_n;
static void regel(int vak, int rij, int deel, uint64_t d) { printf("%02x%04x%02x%010llx\n", vak, rij, deel, (unsigned long long)(d & 0xffffffffffull)); }
static int S_vak, S_rij, S_deel;                                        // een breed woord, in delen van 40 bits
static void begin(int vak, int rij) { S_vak = vak; S_rij = rij; S_deel = 0; vol = 0; vol_n = 0; }
static void bij_w(uint64_t v, int n) { vol |= (unsigned __int128)(n < 64 ? v & ((1ull << n) - 1) : v) << vol_n; vol_n += n; while (vol_n >= 40) { regel(S_vak, S_rij, S_deel++, (uint64_t)vol); vol >>= 40; vol_n -= 40; } }
static void eind(void) { if (vol_n) regel(S_vak, S_rij, S_deel, (uint64_t)vol); vol = 0; vol_n = 0; }

// ------------------------------------------------------------ programma
enum { MAAL, DEEL, WORTEL, VANMX, SOM, KSOM, KVE, WOORD, HOOGST, SCHUIF, OMKEER, NAARK, NAARV };
enum { NORM, ROND, PAS, KWAD, ROPE };
enum { VEC, X, EMB }; enum { DVEC, DX, DRIJ, DQ, DK, DV };
enum { WV = 1, WM = 2, WA = 4, WS = 8 };                                // wacht op
enum { A = 0, C = 64, E = 128, PR = 192 };                              // plaatsen in het vectorgeheugen, in woorden van P
enum { Z = 128, X1, LOG2E, EEN, TOP8, TOP16, ND, NFFN, EPS, EMBU, WHD, EIND, LG = 144 };
enum { G_Q, G_K, G_V, G_O, G_OP, G_NEER, G_AN, G_AS, G_FN, G_FS };
static unsigned __int128 pr[4096]; static int pn, tijd;                 // tijd: volgende tussenwaarde
static void op(int o, int w) { pr[pn] = o | w << 4; }
static void v(int plek, int n, long x) { if (x < 0 || x >> n) { fprintf(stderr, "pak: waarde %ld past niet in %d bits\n", x, n); exit(1); } pr[pn] |= (unsigned __int128)x << plek; }
static void klaar(void) { if (++pn >= 4096) fout("programma te lang"); }
static int nieuw_t(void) { int t = tijd; tijd = (tijd + 1) % 120; return t; }           // 127 is de schaal van de uitkomst
static int sop(int w, int fn, int d, int a, int b, int vak, int n, int bi, int plek) { op(1, w); v(8, 5, fn); v(13, 9, d); v(22, 9, a); v(31, 9, b); v(40, 5, vak); v(45, 12, n); v(57, 4, bi); v(61, 16, plek); klaar(); return d; }
static int s2(int fn, int a, int b) { return sop(0, fn, nieuw_t(), a, b, 0, 0, 0, 0); }
static void vop(int w, int fn, int bron, int bw, int n, int doel, int dw, int vl, int vs, int kop, int plus, int sr, int g, int bi, int kv, int br) {
    op(2, w); v(8, 3, fn); v(11, 2, bron); v(13, 8, bw); v(21, 6, n - 1); v(27, 3, doel); v(30, 8, dw); v(38, 5, vl); v(43, 5, vs); v(48, 1, kop & 1); v(94, 1, kop >> 1); v(49, 1, plus); v(50, 9, sr); v(59, 10, g); v(69, 4, bi % 16); v(73, 16, kv); v(89, 5, br); klaar();
}
static void mop(int w, int wb, int rij, int kg, int dw, int vak, int kop) { op(3, w); v(8, 13, wb); v(21, 11, rij); v(32, 4, kg); v(36, 8, dw); v(44, 5, vak); v(49, 1, kop); klaar(); }

// norm() uit kern.c: twee keer door de vector, de schalen ernaast. Het eind van de schalen (n_wortel, n_deel, n_eind) staat los, zodat de rekenrij intussen kan beginnen.
typedef struct { int y, r, gs; } Rest;                                  // y: waarde van een stap; r: onderweg naar 1 / wortel(gemiddeld kwadraat)
static Rest p_norm(int vak, int bron, int bw, int n, int sx, int g, int gs, int nm, int bi, int doel) {
    int a = sop(WV, SCHUIF, nieuw_t(), sx, Z, vak, 0, 0, 0), ex; Rest r;
    vop(0, NORM, bron, bw, n, DVEC, PR, vak, 1, 0, 0, Z, g, 0, 0, 0);
    ex = s2(DEEL, EPS, s2(MAAL, a, a));
    sop(WV, OMKEER, 0, Z, Z, 1, 0, bi - 1, 0);
    r.y = s2(DEEL, sop(0, VANMX, nieuw_t(), Z, Z, 1, 0, 0, 0), bi == 8 ? TOP8 : TOP16); r.gs = gs;
    r.r = s2(DEEL, sop(0, SOM, nieuw_t(), ex, Z, 0, nm == NFFN ? M.ffn : M.d, 0, 0), nm);
    vop(0, ROND, VEC, PR, n, doel, 0, 1, 31, 0, 0, Z, 0, bi - 1, 0, 0);
    return r;
}
static void n_wortel(Rest *r) { r->r = s2(WORTEL, r->r, Z); }
static void n_deel(Rest *r) { r->r = s2(DEEL, EEN, r->r); r->y = s2(MAAL, r->y, r->gs); }
static int n_eind(Rest *r) { return s2(MAAL, r->y, r->r); }
static int woorden(int n) { return (n + P - 1) / P; }
static int groepen(int n) { return (n + 4 * P - 1) / (4 * P); }
static int mat_w(const Matrix *w) { return woorden(w->rij) * groepen(w->kol); }

static void programma(void) {
    int K = M.koppen, dw = woorden(M.d), wb = 0, g = 0, h, l;
    int es = s2(MAAL, sop(0, WOORD, nieuw_t(), Z, Z, 0, 0, 0, 0), EMBU);
    vop(0, PAS, EMB, 0, dw, DX, 0, 0, 0, 0, 0, es, 0, 0, 0, FX);
    for (l = 0; l < M.lagen; l++) {
        const Laag *a = M.l + l; Rest n; int c = LG + 10 * l, kv = l * CT * K, t, tq, tk, tv, y[3][16], hs[16], top, r0, fw = woorden(a->op.rij);
        n = p_norm(0, X, 0, dw, X1, g, c + G_AN, ND, 8, DRIJ); g += dw; n_wortel(&n);
        mop(WV, wb, M.d, groepen(M.d), A, 8, 1); wb += mat_w(&a->q); n_deel(&n);
        mop(0, wb, M.d, groepen(M.d), C, 16, 1); wb += mat_w(&a->k);
        mop(0, wb, M.d, groepen(M.d), E, 24, 1); wb += mat_w(&a->v); t = n_eind(&n);
        tq = s2(MAAL, s2(MAAL, t, c + G_Q), WHD); tk = s2(MAAL, t, c + G_K); tv = s2(MAAL, t, c + G_V);
        vop(WM, ROPE, VEC, A, dw, DVEC, A, 0, 8, 1, 0, Z, 0, 0, 0, 0);
        vop(0, ROPE, VEC, C, dw, DVEC, C, 0, 16, 1, 0, Z, 0, 0, 0, 0);
        for (int i = 0; i < 3; i++) for (h = 0; h < K; h++) sop(i || h ? 0 : WV, OMKEER, 0, Z, Z, 8 + 8 * i + h, 0, 7, 0);
        for (int i = 0; i < 3; i++) for (h = 0; h < K; h++) y[i][h] = sop(0, VANMX, nieuw_t(), Z, Z, 8 + 8 * i + h, 0, 0, 0);
        for (int i = 0; i < 3; i++) for (h = 0; h < K; h++) y[i][h] = s2(DEEL, y[i][h], TOP8);
        vop(0, ROND, VEC, A, dw, DQ, 0, 8, 31, 1, 0, Z, 0, 7, 0, 0);
        vop(0, ROND, VEC, C, dw, DK, 0, 16, 31, 1, 0, Z, 0, 7, kv, 0);
        vop(0, ROND, VEC, E, dw, DV, 0, 24, 31, 1, 0, Z, 0, 7, kv, 0);
        for (h = 0; h < K; h++) y[0][h] = s2(MAAL, y[0][h], tq);
        for (h = 0; h < K; h++) y[1][h] = s2(MAAL, y[1][h], tk);
        for (h = 0; h < K; h++) y[2][h] = s2(MAAL, y[2][h], tv);
        r0 = tijd > 100 ? (tijd = 0) : tijd;                            // een rij naast elkaar, per kop
        for (h = 0; h < K; h++) s2(MAAL, y[0][h], LOG2E);
        for (h = 0; h < K; h++) sop(0, NAARK, 0, y[1][h], Z, 0, 0, 0, kv + h);
        for (h = 0; h < K; h++) sop(0, NAARV, 0, y[2][h], Z, 0, 0, 0, kv + h);
        op(4, WS); v(13, 9, r0); v(22, 8, A); v(30, 16, kv); klaar();
        for (h = 0; h < K; h++) hs[h] = sop(h ? 0 : WA, KVE, nieuw_t(), Z, Z, 0, h, 0, 0);
        for (h = 0; h < K; h++) y[0][h] = sop(0, KSOM, nieuw_t(), Z, Z, 0, h, 0, 0);
        for (h = 0; h < K; h++) hs[h] = s2(DEEL, hs[h], y[0][h]);
        for (top = hs[0], h = 1; h < K; h++) top = s2(HOOGST, hs[h], top);
        r0 = tijd > 100 ? (tijd = 0) : tijd;
        for (h = 0; h < K; h++) s2(DEEL, hs[h], top);
        vop(WS, PAS, VEC, A, dw, DVEC, A, 0, 4, 3, 0, r0, 0, 0, 0, 0);     // schaal per kop, maar een vak voor de grootste van alles
        n = p_norm(4, VEC, A, dw, top, g, c + G_AS, ND, 8, DRIJ); g += dw; n_wortel(&n);
        mop(WV, wb, M.d, groepen(M.d), C, 31, 0); wb += mat_w(&a->o); n_deel(&n); t = n_eind(&n);
        vop(WM, PAS, VEC, C, dw, DX, 0, 0, 0, 0, 1, s2(MAAL, t, c + G_O), 0, 0, 0, FX);
        n = p_norm(0, X, 0, dw, X1, g, c + G_FN, ND, 8, DRIJ); g += dw; n_wortel(&n);
        mop(WV, wb, a->op.rij, groepen(M.d), A, 31, 0); wb += mat_w(&a->op); n_deel(&n); t = n_eind(&n);
        t = s2(MAAL, t, c + G_OP); t = s2(MAAL, t, t);
        vop(WM, KWAD, VEC, A, fw, DVEC, A, 0, 5, 0, 0, Z, 0, 0, 0, 0);
        n = p_norm(5, VEC, A, fw, t, g, c + G_FS, NFFN, 8, DRIJ); g += fw; n_wortel(&n);
        mop(WV, wb, M.d, groepen(a->op.rij), C, 31, 0); wb += mat_w(&a->neer); n_deel(&n); t = n_eind(&n);
        vop(WM, PAS, VEC, C, dw, DX, 0, 0, 0, 0, 1, s2(MAAL, t, c + G_NEER), 0, 0, 0, FX);
    }
    Rest n = p_norm(0, X, 0, dw, X1, g, EIND, ND, 16, DQ);
    op(5, 0); klaar();
    op(4, WV); v(8, 1, 1); klaar();
    n_wortel(&n); n_deel(&n); sop(0, MAAL, 127, n_eind(&n), EMBU, 0, 0, 0, 0);
    op(0, 0); klaar();
}

// ------------------------------------------------------------ geheugens
static int rij_w, rij_g;
static void uit_mat(const Matrix *w, int schrijf) {
    for (int r = 0; r < w->rij; r += P) for (int k = 0; k < w->kol; k += 4 * P, rij_w++) {
        if (!schrijf) continue;
        begin(0, rij_w);
        for (int i = 0; i < P; i++) for (int b = 0; b < BY; b++) {
            int s = 0, m = 1;
            for (int j = 0; j < 5; j++, m *= 3) { int c = 5 * b + j; s += m * (1 + (c < 4 * P && k + c < w->kol && r + i < w->rij ? w->w[(size_t)(r + i) * w->kol + k + c] : 0)); }
            bij_w(s, 8);
        }
        eind();
    }
}
static void uit_norm(const Norm *n, int schrijf) { for (int i = 0; i < n->n; i += P, rij_g++) if (schrijf) { begin(3, rij_g); for (int j = 0; j < P; j++) bij_w(i + j < n->n ? (uint16_t)n->g[i + j] : 0, 16); eind(); } }
static void schaal_uit(int a, Schaal s) { regel(4, a, 0, (uint64_t)(s.e & 0xfff) << 24 | s.m); }
static void lagen(int schrijf) {
    for (int l = 0; l < M.lagen; l++) {
        const Laag *a = M.l + l; const Matrix *w[6] = {&a->q, &a->k, &a->v, &a->o, &a->op, &a->neer}; const Norm *n[4] = {&a->an, &a->as, &a->fn, &a->fs};
        for (int i = 0; i < 6; i++) { uit_mat(w[i], schrijf); if (schrijf) schaal_uit(LG + 10 * l + i, w[i]->g); }
        for (int i = 0; i < 4; i++) { uit_norm(n[i], schrijf); if (schrijf) schaal_uit(LG + 10 * l + G_AN + i, n[i]->s); }
    }
    uit_norm(&M.eind, schrijf);
}
static void hex(void) {
    lagen(1);
    for (int t = 0; t < M.vocab; t++) {
        for (int h = 0; h < M.koppen; h++) { begin(1, t * M.koppen + h); for (int j = 0; j < HD2; j++) bij_w((uint8_t)M.emb[(size_t)t * M.d + h * HD2 + j], 8); eind(); }
        regel(2, t, 0, (uint16_t)M.emb_s[t]);
    }
    for (int t = 0; t < CT; t++) { begin(6, t); for (int i = 0; i < P; i++) { bij_w((uint16_t)M.cs[t * P + i], 16); bij_w((uint16_t)M.sn[t * P + i], 16); } eind(); }
    for (int i = 0; i < 1024; i++) regel(7, i, 0, M.exp2[i]);
    Schaal een = {1u << 23, -23}, x1 = {1u << 23, -23 - FX}, l2 = {12102203, -23};
    schaal_uit(Z, s_van(0, 0)); schaal_uit(X1, x1); schaal_uit(LOG2E, l2); schaal_uit(EEN, een); schaal_uit(TOP8, s_van(127, 0)); schaal_uit(TOP16, s_van(32767, 0)); schaal_uit(ND, s_van(M.d, 0));
    schaal_uit(NFFN, s_van(M.ffn, 0)); schaal_uit(EPS, M.eps); schaal_uit(EMBU, M.emb_u); schaal_uit(WHD, s_1wortel(s_van(M.hd, 0))); schaal_uit(EIND, M.eind.s);
    programma();
    for (int i = 0; i < pn; i++) for (int j = 0; j < 3; j++) regel(5, i, j, (uint64_t)(pr[i] >> 40 * j));
}

int main(int c, char **a) {
    Breedte br = {8, 16};
    if (c < 5) fout("pak MODEL P BYTES maten|hex|uit|schrijf ...");
    laad(a[1]); P = atoi(a[2]); BY = atoi(a[3]); HD2 = 2 * P; CT = c > 5 ? atoi(a[5]) : M.ctx;
    if (M.hd != HD2) fout("een kop moet 2P breed zijn");
    if (M.koppen > 8 || 4 * P > 5 * BY || CT < 1 || CT > M.ctx) fout("maten passen niet bij de kern");
    if (!strcmp(a[4], "maten")) { lagen(0); printf("KOPPEN=%d LAGEN=%d VOCAB=%d FFN=%d CTX=%d WDIEP=%d GDIEP=%d\n", M.koppen, M.lagen, M.vocab, M.ffn, CT, rij_w, rij_g); }
    else if (!strcmp(a[4], "hex")) hex();
    else if (!strcmp(a[4], "uit") && c > 7) {
        Stand *s = stand_nieuw(&M, br); char *t = a[6], *w = a[7];
        for (;;) {
            Schaal u; int tok = (int)strtol(t, &t, 10), wil = (int)strtol(w, &w, 10); const int64_t *l = stap(s, tok, &u);
            if (!l) fout("verkeerd token");
            if (wil) { for (int i = 0; i < M.vocab; i++) printf("%012llx\n", (unsigned long long)l[i] & 0xffffffffffffull); printf("beste %d schaal %03x%06x\n", beste(l), u.e & 0xfff, u.m); } else puts("stil");
            for (int i = 0; i < s->plaats; i++) printf("score %07x\n", (unsigned)s->sc[i] & 0x3ffffff);
            if (*t++ != ',' || *w++ != ',') break;
        }
    } else if (!strcmp(a[4], "schrijf") && c > 7) {
        int *tok = nieuw(strlen(a[7]) + 1, sizeof *tok), m = in_tokens(a[7], tok), t = eos, n = atoi(a[6]); Stand *s = stand_nieuw(&M, br); Schaal u;
        for (int i = 0; i < m + n; i++) { const int64_t *l = stap(s, t, &u); if (!l) break; printf("%s%d", i ? "," : "", t); t = i < m ? tok[i] : beste(l); if (i >= m && t == eos) break; }
        printf(",%d\n", t);
    } else if (!strcmp(a[4], "tokens") && c > 6) {
        int *tok = nieuw(strlen(a[6]) + 1, sizeof *tok), m = in_tokens(a[6], tok);
        printf("%d", eos); for (int i = 0; i < m; i++) printf(",%d", tok[i]); puts("");
    } else if (!strcmp(a[4], "woorden")) for (int i = 0; i < M.vocab; i++) { for (int j = 0; j < woord[i].n; j++) printf("%02x", woord[i].t[j]); puts(""); }
    else fout("onbekende opdracht");
    return 0;
}
