// ref_schaal.c - willekeurige opgaven met de uitkomst van kern.c, voor tb_schaal.sv. Per regel: soort a b grootste som n bits uitkomst (hex; a, b en uitkomst als {e, m}).
#include "../kern.c"
#include <stdio.h>
static uint64_t z = 88172645463325252ull;
static uint64_t t(void) { z ^= z << 13; z ^= z >> 7; z ^= z << 17; return z; }
static unsigned long long pak(Schaal s) { return (unsigned long long)(s.e & 0xfff) << 24 | s.m; }
static Schaal wil(void) {                                               // vaak een randgeval: 0, een macht van twee, net eronder
    Schaal s = {(uint32_t)(t() & 0x7fffff) | 0x800000, (int)(t() % 120) - 80};
    switch (t() % 8) { case 0: s.m = 0x800000; break; case 1: s.m = 0xffffff; break; case 2: if (t() % 3 == 0) { s.m = 0; s.e = 0; } break; }
    return s;
}
int main(void) {
    static const int soort[] = {0, 1, 2, 3, 4, 8, 9, 10};
    for (int i = 0; i < 64 * 60; i++) {
        int f = soort[t() % 8], n = 1 + (int)(t() % 4095), bi = t() % 2 ? 7 : 15;
        Schaal a = wil(), b = t() % 6 ? wil() : a, r = {0, 0};
        uint64_t m = t() >> (28 + t() % 36), som = t() >> (8 + t() % 56), q = 0;
        if (t() % 6 == 0) m = 1ull << t() % 36;                          // deling die precies uitkomt
        if (f == 0) r = s_maal(a, b);
        if (f == 1) r = s_deel(a, b);
        if (f == 2) { r = a; if (a.m) { int k = 38 - (a.e & 1); r = s_van(wortel((uint64_t)a.m << k), (a.e - k) / 2); } }
        if (f == 3) r = s_van(m, 0);
        if (f == 4) { int64_t x = s_pas(n, a, 0); r = s_van(som + (uint64_t)(x > 1ll << 60 ? 1ll << 60 : x), 0); }
        if (f == 8) r = a.e > b.e || (a.e == b.e && a.m > b.m) || !b.m ? a : b;
        if (f == 9) { r = a; r.e += bits(m) - 15; if (!r.m) r.e = 0; }
        if (f == 10) { if (!m) m = 1; int k = bits(m) - 30; q = (uint64_t)((((int64_t)1 << bi) - 1) << 40) / (uint64_t)schuif((int64_t)m, k); q |= (uint64_t)(k & 127) << 27; }
        printf("%x %09llx %09llx %09llx %014llx %03x %x %09llx\n", f, pak(a), pak(b), (unsigned long long)m, (unsigned long long)som, n, bi, f == 10 ? (unsigned long long)q : pak(r));
    }
    return 0;
}
