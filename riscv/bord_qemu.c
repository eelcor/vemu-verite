#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "bord.h"
int semihost(int, const void *);
void bord_tekst(const char *s) { semihost(4, s); }
void exit(int c) { uint32_t b[2] = { 0x20026, c }; for (;;) semihost(0x20, b); }
void rv_fout(uint32_t oorzaak, uint32_t pc, uint32_t waarde, uint32_t ra) { printf("FOUT: mcause %x, pc %x, mtval %x, ra %x\n", oorzaak, pc, waarde, ra); exit(1); }
int bord_bestand(const char *naam, const void **p) {
    const uint32_t *k = (const uint32_t *)PAK; const char *s = strstr(naam, "id1/pak0.pak");
    if (!s || k[0] != 0x4b434150) return -1;                      /* "PACK", dan plaats en lengte van de lijst, die achteraan staat */
    *p = k; return k[1] + k[2];
}
/* rdinstreth van QEMU 11.2 geeft de onderste helft terug, dus het overlopen wordt hier bijgehouden: vaker vragen dan eens per 4 miljard instructies */
uint64_t bord_tel(void) { static uint32_t hoog, vorig; uint32_t l; __asm__ volatile("rdinstret %0" : "=r"(l)); if (l < vorig) hoog++; vorig = l; return (uint64_t)hoog << 32 | l; }
uint64_t bord_klok(void) { return bord_tel(); }
void bord_bewaar(const char *naam, const void *d, int n) {
    uint32_t o[3] = { (uint32_t)naam, 5, strlen(naam) }; int f = semihost(1, o); if (f < 0) return;
    uint32_t w[3] = { f, (uint32_t)d, n }; semihost(5, w); uint32_t c[1] = { f }; semihost(2, c);
}
const char *bord_opdracht(void) { static char t[512]; uint32_t b[2] = { (uint32_t)t, sizeof t }; return semihost(0x15, b) ? "" : t; }
