/* Het bord met een echte RISC-V op de 1768 (pc/pc_rv.sv en pc/rv_brug.sv): tekstscherm, logboek, bestanden, klok, toetsen en de PCI-bus. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "bord.h"
#include "bord_1768.h"
static int plek; static uint32_t log_n;
static void letter(int c) {
    static uint16_t kopie[2000]; int i;                      /* het scherm zelf is traag om te lezen */
    ((volatile uint8_t *)LOGBOEK)[4 + log_n % LOGMAAT] = c; log_n++;
    if (c == '\n') plek += 80 - plek % 80; else if (c == '\r') plek -= plek % 80; else { kopie[plek] = 0x0700 | (c & 255); SCHERM[plek] = kopie[plek]; plek++; }
    if (plek >= 2000) { memmove(kopie, kopie + 80, 3840); for (i = 1920; i < 2000; i++) kopie[i] = 0x0720; for (i = 0; i < 1000; i++) ((volatile uint32_t *)SCHERM)[i] = ((uint32_t *)kopie)[i]; plek -= 80; }
}
void bord_tekst(const char *s) { while (*s) letter((unsigned char)*s++); *(volatile uint32_t *)LOGBOEK = log_n; REG[7] = plek; }
void bord_stil(void) __attribute__((weak)); void bord_stil(void) {}      /* wat er voor het einde uit moet: de Vérité */
void exit(int c) { bord_stil(); (void)*(volatile uint32_t *)LOGBOEK; REG[3] = c; for (;;) ; }
void rv_fout(uint32_t oorzaak, uint32_t pc, uint32_t waarde, uint32_t ra) { bord_stil(); printf("FOUT: mcause %x, pc %x, mtval %x, ra %x\n", (unsigned)oorzaak, (unsigned)pc, (unsigned)waarde, (unsigned)ra); exit(1); }
uint32_t bord_toets(void) { return REG[2]; }
uint64_t bord_us(void) { uint32_t l = REG[0]; return (uint64_t)REG[1] << 32 | l; }                     /* laag lezen houdt hoog vast */
int bord_stand(void) { return REG[6]; }
int bord_bestand(const char *naam, const void **p) {         /* tabel van de host: aantal, en dan steeds adres, lengte en naam (56 bytes) */
    const uint32_t *t = (const uint32_t *)TABEL; uint32_t i;
    if (t[0] != 0x54564552) return -1;
    while (!strncmp(naam, "./", 2)) naam += 2;
    for (i = 0; i < t[1] && i < 64; i++) if (!strcasecmp(naam, (const char *)(t + 2 + 16 * i + 2))) { *p = (const void *)t[2 + 16 * i]; return t[3 + 16 * i]; }
    return -1;
}
#define LEES64(n) ({ uint32_t h, l, g; do { __asm__ volatile("csrr %0, " n "h\ncsrr %1, " n "\ncsrr %2, " n "h" : "=r"(h), "=r"(l), "=r"(g)); } while (h != g); (uint64_t)h << 32 | l; })
uint64_t bord_tel(void) { return LEES64("minstret"); }
uint64_t bord_klok(void) { return LEES64("mcycle"); }
void bord_bewaar(const char *naam, const void *d, int n) {}
const char *bord_opdracht(void) { return (const char *)PAK - 512; }
void bord_uit32(uint16_t poort, uint32_t v) { *(volatile uint32_t *)(0x10000000 + poort) = v; }
uint32_t bord_in32(uint16_t poort) { return *(volatile uint32_t *)(0x10000000 + poort); }
