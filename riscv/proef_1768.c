/* Proef van de RISC-V op de 1768, of van het hele bordontwerp in simulatie: rekenen, geheugen, bestanden, toetsen, geluid en de Vérité. Zonder driverbestanden: op de
 * plaats van V2000GL.UC staat riscv/tel.s. Zie tools/rv1768.py toets en tests/rv_test.py. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include "bord.h"
#include "bord_1768.h"
#include "gl_verite.h"
#include "vrt_dos.h"
int gv_mb; static int slecht; static uint32_t blok[1 << 16];                    /* 256 KB: 16 keer de cache */
void bord_stil(void) {}                                                          /* het beeld blijft staan voor de host */
static void meld(int goed, const char *s) { printf("%s%s\n", goed ? "OK    " : "FOUT  ", s); slecht += !goed; }
static uint32_t dobbel(uint32_t x) { x ^= x << 13; x ^= x >> 17; return x ^ x << 5; }
int main(void) {
    char r[90]; const void *p; const uint8_t *b; int i, n, f; uint32_t s, x, k0, w; uint64_t u, k;
    printf("RISC-V op de 1768: %s\n", bord_opdracht());
    u = bord_us(); k = bord_klok(); while (bord_us() - u < 200) ; k = bord_klok() - k; u = bord_us() - u; sprintf(r, "klok: %.1f MHz, stand %d", (double)k / u, bord_stand()); meld(k / u >= 20 && k / u < 400, r);
    { volatile double d = 2; float g = 0; for (i = 1; i <= 200; i++) g += 1.f / i; meld(fabs(sqrt(d) * sqrt(d) - 2) < 1e-15 && fabs(g - 5.878031) < 1e-5 && fabs(sin(1.0) - .8414709848) < 1e-9, "rekenen met kommagetallen"); }
    n = bord_bestand("proef.bin", &p); b = p; for (s = i = 0; i < n; i++) s = s * 31 + b[i]; sprintf(r, "bestand van de host: %d bytes, som %08x", n, (unsigned)s); meld(n == 5000 && s == *(const uint32_t *)(bord_opdracht() + 508), r);
    n = 1 << 16; u = bord_us(); for (x = 1, i = 0; i < n; i++) blok[i] = x = dobbel(x); for (f = 0, x = 1, i = 0; i < n; i++) f += blok[i] != (x = dobbel(x)); u = bord_us() - u;
    for (i = 0; i < 8000; i++) { x = dobbel(x); w = x % n; ((uint8_t *)blok)[4 * w + (x >> 30)] ^= x >> 8; } x = 1; for (i = 0; i < n; i++) x = dobbel(x);
    for (i = 0; i < 8000; i++) { x = dobbel(x); w = x % n; ((uint8_t *)blok)[4 * w + (x >> 30)] ^= x >> 8; } for (x = 1, i = 0; i < n; i++) f += blok[i] != (x = dobbel(x));
    sprintf(r, "geheugen: %d fouten in 256 KB, %u us heen en weer", f, (unsigned)u); meld(!f, r);
    { static volatile uint32_t *m = (volatile uint32_t *)0x11210000; for (f = 0, i = 0; i < 64; i++) m[i] = i * 0x01010101; ((volatile uint8_t *)m)[5] = 0xAB; for (i = 0; i < 64; i++) f += m[i] != (i == 1 ? 0x0101AB01u : i * 0x01010101); meld(!f, "geheugen buiten de cache om, ook per byte"); }
    printf("wacht op een toets\n"); u = bord_us(); do w = bord_toets(); while (!(w >> 31) && bord_us() - u < 3000000); sprintf(r, "toets %02x", (unsigned)w & 255); meld(w == 0x8000001E, r);
    for (i = 0; i < 100 * 16; i++) RING[i] = i * 0x00010001; (void)RING[0]; REG[5] = 100; REG[4] = 100;
    vrt_open(320, 200); sprintf(r, "Verite gevonden, %d MB", gv_mb); meld(gv_mb >= 4, r);
    { volatile uint8_t *v = (volatile uint8_t *)0x12100000; for (i = 0; i < 320 * 200; i++) { unsigned d = i % 320 + 2 * (i / 320), kl = 0; static const uint8_t bits[] = { 5, 6, 5 }; for (n = 0; n < 3; n++) { unsigned c = (d + 85 * n) & 255; c = (c < 128 ? c : 255 - c) >> 1; kl = kl << bits[n] | c >> (6 - bits[n]); } if (i & 1) *(volatile uint32_t *)(v + 2 * i - 2) = w | (kl >> 8 | (kl & 255) << 8) << 16; else w = kl >> 8 | (kl & 255) << 8; }
      for (f = 0, i = 0; i < 64; i++) ((volatile uint32_t *)0x12200000)[i] = i * 0x9E3779B9u; for (i = 0; i < 64; i++) f += ((volatile uint32_t *)0x12200000)[i] != i * 0x9E3779B9u; meld(!f, "het geheugen van de kaart"); }
    static uint32_t q[4096]; for (s = 0, i = 0; i < 4096; i++) s += q[i] = i == 4095 ? 6 : i == 4094 ? 8 : 0x1000 + dobbel(i + 1); u = bord_us(); k0 = bord_klok(); gv_spoel(q, 4096); k0 = (uint32_t)bord_klok() - k0; u = bord_us() - u;
    for (n = 0; !(*(volatile uint8_t *)(0x13020041) & 15) && n < 1000000; n++) ; w = *(volatile uint32_t *)0x13000000;
    sprintf(r, "4096 woorden door de FIFO in %u us, %.1f klokslagen per woord, som %08x", (unsigned)u, k0 / 4096., (unsigned)w); meld(w == s, r);
    printf("%s, %d fouten\nKLAAR\n", slecht ? "NIET GOED" : "ALLES GOED", slecht); return slecht;
}
