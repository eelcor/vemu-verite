// ref_maal.c - rekent matrices uit met maal() zelf uit kern.c. Invoer: int32 rij, int32 kol, gewichten (int8, rij voor rij), x (int8); uitvoer: int32 per rij.
#include "../kern.c"
#include <stdio.h>
#include <stdlib.h>
int main(void) {
    int32_t n[2];
    while (fread(n, 4, 2, stdin) == 2) {
        size_t t = (size_t)n[0] * n[1], k = n[1];
        Matrix w = {n[0], n[1], malloc(t), {0, 0}};
        int8_t *x8 = malloc(k); int16_t *x = malloc(2 * k); int64_t *y = malloc(8 * (size_t)n[0]);
        if (fread(w.w, 1, t, stdin) != t || fread(x8, 1, k, stdin) != k) return 1;
        for (size_t j = 0; j < k; j++) x[j] = x8[j];
        maal(&w, x, y, M_MAT);
        for (int i = 0; i < n[0]; i++) { int32_t s = (int32_t)y[i]; if (s != y[i]) return 2; fwrite(&s, 4, 1, stdout); }
        free(w.w); free(x8); free(x); free(y);
    }
    return 0;
}
