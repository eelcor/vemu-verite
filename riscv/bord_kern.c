/* Het bord voor een echte RISC-V-kern in simulatie (sim_kern.cpp): letters en het einde via vaste adressen, tellers uit de kern zelf. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "bord.h"
#define UIT ((volatile uint32_t *)0x10000000)          /* 0: letter, 1: einde met uitgangscode */
void bord_tekst(const char *s) { while (*s) UIT[0] = (unsigned char)*s++; }
void exit(int c) { UIT[1] = c; for (;;) ; }
void rv_fout(uint32_t oorzaak, uint32_t pc, uint32_t waarde, uint32_t ra) { printf("FOUT: mcause %x, pc %x, mtval %x, ra %x\n", oorzaak, pc, waarde, ra); exit(1); }
int bord_bestand(const char *naam, const void **p) {
    const uint32_t *k = (const uint32_t *)PAK; if (!strstr(naam, "id1/pak0.pak") || k[0] != 0x4b434150) return -1;
    *p = k; return k[1] + k[2];
}
#define LEES64(n) ({ uint32_t h, l, g; do { __asm__ volatile("csrr %0, " n "h\ncsrr %1, " n "\ncsrr %2, " n "h" : "=r"(h), "=r"(l), "=r"(g)); } while (h != g); (uint64_t)h << 32 | l; })
uint64_t bord_tel(void) { return LEES64("minstret"); }
uint64_t bord_klok(void) { return LEES64("mcycle"); }
void bord_bewaar(const char *naam, const void *d, int n) {}
const char *bord_opdracht(void) { return (const char *)PAK - 512; }         /* door de testbank neergezet */
