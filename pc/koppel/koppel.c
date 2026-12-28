/* koppel.c - KOP.EXE: de Vérité rekent en de Voodoo tekent, onder DOS (DJGPP).      KOP stand beelden [begin] [opties]
 *   stand 0  de processor doet het rekenwerk zelf (reken.c)
 *   stand 1  de Vérité rekent (microcode/koppel.s), de processor brengt de uitkomst over de PCI-bus naar de Voodoo. Alleen wat een pc met beide kaarten in 1997 ook had:
 *            de busmaster van de Vérité kan alleen lezen naar zijn invoer-FIFO, en de Voodoo is geen busmaster (specificatie, hoofdstuk 6)
 *   stand 2  de Vérité schrijft zelf in de wachtrij van de Voodoo; dat kan alleen met de RTL van dit project (pc/voodoo_host.sv)
 *   stand 3  als 1, maar wat voor de Voodoo is telt alleen mee in een controlesom: om te proberen zonder Voodoo
 *   stand 4  als 1, maar de Vérité geeft alleen omgerekende hoekpunten terug (vlag KORT) en de processor rekent de hellingen uit (kort() in reken.c): veel minder woorden terug over de bus
 *   stand 5  als 4, met een controlesom van de woorden in plaats van een Voodoo
 *   stand 6  als 4, maar de vormen staan in het geheugen van de Vérité: per beeld gaan er alleen matrices, licht en textuurkeuze heen
 *   stand 7  als 6, met een controlesom
 * Met 0 beelden gaat hij door tot een toets. Opties: v = wissel op de beeldstraal, k = de Voodoo knipt alles weg op een regel na, maar hij loopt de driehoeken dan nog wel af;
 * n = de Voodoo krijgt alle registers maar tekent en wist niets, zodat alleen het rekenen en de bus tellen.
 * p = bij stand 4 ook tonen waar de tijd blijft.
 * Met -DKAAL (en STAND en BEELDEN) draait het zonder DOS vanuit een ROM (kaal.asm): voor het meten in de simulatie, waar opstarten van DOS uren duurt.
 * De invoer-FIFO van de echte kaart is 32 woorden lang en de uitvoer-FIFO 8: het programma leest en schrijft daarom om en om, anders wachten beide kanten op elkaar. */
#ifdef KAAL
void begin_kaal(void) __asm__("begin_kaal"); int main(int, char **);
void begin_kaal(void) { main(0, 0); }                                    /* staat vooraan: kaal.asm springt naar het eerste byte */
#include <stdint.h>
#include <stdarg.h>
#else
#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include <string.h>
#include <time.h>
#include <conio.h>
#include <pc.h>
#include <dpmi.h>
#include <sys/nearptr.h>
#endif
#include "koppel.h"
#include "tabel.h"
volatile uint8_t *voodoo; static volatile uint8_t *ven, *reg; static int vv, vd = -1; static int droog; static uint32_t som3 = 2166136261u;
static unsigned leeg, vol, keren;                                        /* gekeken en niets te doen; invoer vol; hoe vaak gekeken */
#define R8(p)  (*(volatile uint8_t *)(reg + 0x20000 + (p)))
#define R32(p) (*(volatile uint32_t *)(reg + 0x20000 + (p)))
#ifdef KAAL
static void outportl(uint16_t p, uint32_t w) { __asm__ volatile("outl %0, %1" : : "a"(w), "Nd"(p)); }
static uint32_t inportl(uint16_t p) { uint32_t w; __asm__ volatile("inl %1, %0" : "=a"(w) : "Nd"(p)); return w; }
static void letter(char c) { __asm__ volatile("outb %0, %1" : : "a"(c), "Nd"((uint16_t)0x402)); }
static void zeg(const char *f, ...) {                                    /* kent %s en getallen */
    va_list a; va_start(a, f);
    for (; *f; f++) if (*f != '%') letter(*f); else { char b[12]; int k = 0; unsigned w; while (*++f == 'l' || *f == '0' || *f == '8'); if (*f == 's') { const char *s = va_arg(a, const char *); while (*s) letter(*s++); continue; }
        w = va_arg(a, unsigned); do b[k++] = "0123456789abcdef"[w % (*f == 'x' ? 16 : 10)]; while (w /= *f == 'x' ? 16 : 10); while (k) letter(b[--k]); }
    va_end(a);
}
static void exit(int k) { for (;;) __asm__ volatile("hlt"); }
#else
/* ook naar poort 402, als daar iemand meeleest (QEMU en onze testbank antwoorden E9) */
static void zeg(const char *f, ...) {
    char s[200], *c; va_list a; va_start(a, f); vsnprintf(s, sizeof s, f, a); va_end(a); fputs(s, stdout);
    if (inportb(0x402) == 0xE9) for (c = s; *c; c++) outportb(0x402, *c);
}
#endif
static void fout(const char *s) { zeg("KOP: %s\nKLAAR", s); exit(1); }
static uint32_t lees(int app, int r) { outportl(0xCF8, 0x80000000u | app << 11 | r); return inportl(0xCFC); }
static void zet(int app, int r, uint32_t w) { outportl(0xCF8, 0x80000000u | app << 11 | r); outportl(0xCFC, w); }
static int zoek(uint32_t id, uint32_t masker) { int i; for (i = 0; i < 32; i++) if ((lees(i, 0) & masker) == id) return i; return -1; }
#ifdef KAAL
static volatile uint8_t *venster(uint32_t a, uint32_t n) { return (volatile uint8_t *)a; }
#else
static volatile uint8_t *venster(uint32_t a, uint32_t n) { __dpmi_meminfo m; m.address = a; m.size = n; if (__dpmi_physical_address_mapping(&m)) fout("venster niet te openen"); return (volatile uint8_t *)(m.address + __djgpp_conventional_base); }
#endif
static uint64_t klok(void) { uint32_t l, h; __asm__ volatile("rdtsc" : "=a"(l), "=d"(h)); return (uint64_t)h << 32 | l; }
static void voer(uint32_t w) { long n = 1000000; R32(0x60) = 128; R32(0x64) = w; R8(0x48) = 2 + 4; while (R8(0x48) & 4) if (!--n) fout("de kern van de Verite stapt niet"); }

static void verite(void) {
    unsigned i; if ((vv = zoek(0x1163, 0xFFFF)) < 0) fout("geen Verite gevonden");
#ifdef KAAL
    zet(vv, 0x10, 0xE0000000); zet(vv, 0x14, 0x6000); zet(vv, 0x18, 0xE1000000);       /* anders doet onze ROM dat */
#endif
    if (!(lees(vv, 0x10) & ~15u) || !(lees(vv, 0x18) & ~15u)) fout("de Verite heeft geen adressen");
    zet(vv, 4, lees(vv, 4) & 0xFFFF | 3); ven = venster(lees(vv, 0x10) & ~15u, 0x100000); reg = venster(lees(vv, 0x18) & ~15u, 0x40000);
    R8(0x48) = 3; for (i = 0; i < 1000; i++) (void)R8(0x48);             /* SoftReset en HoldRISC */
    R8(0x48) = 2; R8(0x43) = 0;                                          /* woorden, dus zonder omdraaien */
    for (i = 0; i < sizeof KOPPEL_UC / 4; i++) ((volatile uint32_t *)(ven + 0x100))[i] = KOPPEL_UC[i];
    for (i = 0; i < sizeof KOPPEL_UC / 4; i += 7) if (((volatile uint32_t *)(ven + 0x100))[i] != KOPPEL_UC[i]) fout("het geheugen van de Verite klopt niet");
    voer(0x02252508); voer(0); voer(0); voer(0);                         /* instructiecache leeg en uit; koppel.s zet hem aan */
    voer(0x6C000000 | 0x100 >> 2); voer(0); R8(0x48) = 0;
}
static void rust(void) { long n = 100000000; int k = 0; while (k < 3) { k = *(volatile uint32_t *)voodoo >> 7 & 7 ? 0 : k + 1; if (!--n) fout("de Voodoo blijft bezig"); } }
static void begin(void) {                                                /* de beeldstand. Een echte Voodoo wil ook zijn klok en DAC ingesteld hebben, zoals Glide doet */
    unsigned i, k, s, t; if ((vd = zoek(0x0001121A, ~0u)) < 0 && (vd = zoek(0x0002121A, ~0u)) < 0) fout("geen Voodoo gevonden");
#ifdef KAAL
    zet(vd, 0x10, 0xE2000000);
#endif
    if (!(lees(vd, 0x10) & ~15u)) fout("de Voodoo heeft geen adres");
    zet(vd, 4, 2); zet(vd, 0x40, 1); voodoo = venster(lees(vd, 0x10) & ~15u, 0x1000000);
    for (i = 0; i < sizeof BEGIN / 8; i++) ZET(BEGIN[i][0], BEGIN[i][1]);
#ifndef GEENTEX                                                          /* de simulatie vult dat geheugen zelf (+dmemin), dat scheelt veel tijd */
    for (k = 0; k < 3; k++) {
        static uint16_t p[65536]; unsigned m = 256, l; ZET(0x30C, k * TEXSTAP); for (t = 0; t < 256; t++) for (s = 0; s < 256; s++) p[t << 8 | s] = scene_textuur(k, s, t);
        for (l = 0; l < 9; l++, m >>= 1) {                               /* elk niveau half zo groot: het gemiddelde van vier punten */
            for (t = 0; t < m; t++) for (s = 0; s < m; s += 2) ZET(0x800000 | l << 17 | t << 9 | s << 1, (uint32_t)p[t * m + (m > 1 ? s + 1 : 0)] << 16 | p[t * m + s]);
            for (t = 0; t < m / 2; t++) for (s = 0; s < m / 2; s++) { uint32_t r = 0, g = 0, b = 0; for (i = 0; i < 4; i++) { uint16_t c = p[(2 * t + (i >> 1)) * m + 2 * s + (i & 1)]; r += c >> 11; g += c >> 5 & 63; b += c & 31; }
                p[t * (m / 2) + s] = r >> 2 << 11 | g >> 2 << 5 | b >> 2; }
        }
    }
#endif
    rust();
}

/* ---- stand 1: om en om schrijven en lezen. Het laatste register van een beeld is de wissel */
static uint32_t adres; static int nog, klaar;
static uint32_t rij[64]; static int rn, ingekort;                        /* stand 4: de woorden van een record dat nog niet af is */
static int meet; static uint64_t duur[3], vorige;                        /* optie p: klokslagen voor schrijven naar de Vérité, lezen en opstellen */
#define TEL(i) if (meet) { uint64_t nu = klok(); duur[i] += nu - vorige; vorige = nu; }
static void haal_kort(void) {
    int k = R8(0x41) & 15, i; keren++; if (!k) { leeg++; TEL(1) return; }
    while (k--) { uint32_t w = *(volatile uint32_t *)reg; rij[rn++] = w; if (droog) som3 = (som3 ^ w) * 16777619u; }
    TEL(1) k = kort(rij, rn); for (i = k; i < rn; i++) rij[i - k] = rij[i];
    rn -= k; klaar = kort_wissels; TEL(2)
}
static inline void haal(void) {
    if (ingekort) { haal_kort(); return; }
  {
    int k = R8(0x41) & 15; keren++; if (!k) leeg++;
    while (k--) { uint32_t w = *(volatile uint32_t *)reg;
        if (!nog) { adres = w & 0xFFFFFF; nog = w >> 24; } else { if (droog) som3 = ((som3 ^ adres) * 16777619u ^ w) * 16777619u; else ZET(doel(adres), w); if (adres == 0x128) klaar++; adres += 4; nog--; } }
  }
}
static void stuur(const uint32_t *w, int n, int terug) {
    long t = 0;
    while (n) {
        int k = R8(0x40) & 63; if (k > n) k = n; if (!k) { vol++; if (++t > 50000000) fout("de Verite neemt niets meer aan"); } else t = 0; n -= k;
        { void *d = (void *)reg; __asm__ volatile("cld; rep; movsl" : "+c"(k), "+S"(w), "+D"(d) : : "memory", "cc"); }
        if (ingekort) TEL(0)
        if (terug) haal();
    }
}

static uint32_t kamer[1024], knoop[1024 + NU * (1 + 8 * (2 * NV + 2))], a[64], b[64], c[16];
int main(int n, char **v) {
#ifdef KAAL
    int stand = STAND, beelden = BEELDEN, i, k, nk = scene_kamer(kamer), nn = scene_knoop(knoop), vsync = 0; double p = .1; uint64_t t0, t1, t2, t3, som = 0; int terug;
#else
    int stand = n > 1 ? atoi(v[1]) : 1, beelden = n > 2 ? atoi(v[2]) : 60, i, k, nk = scene_kamer(kamer), nn = scene_knoop(knoop), vsync = n > 4 && strchr(v[4], 'v'); double p = n > 3 ? atof(v[3]) : .1; uint64_t t0, t1, t2, t3, som = 0; int terug;
    setvbuf(stdout, 0, _IONBF, 0); if (!__djgpp_nearptr_enable()) fout("geen toegang tot het geheugen buiten het programma");
#endif
    droog = stand == 3 || stand == 5 || stand == 7; ingekort = stand >= 4; terug = stand && stand != 2; if (ingekort) { scene_kort = KORT; nk = scene_kamer(kamer); nn = scene_knoop(knoop); }
#ifndef KAAL
    if (droog) { static uint32_t niets[0x100000 / 4]; voodoo = (volatile uint8_t *)niets; }      /* kort() schrijft altijd ergens heen: registers en geen texturen */
#endif
    if (stand) verite(); if (stand >= 6) { stuur(knoop, scene_bewaar(knoop), 0); nk = scene_speel_kamer(kamer); nn = scene_speel_knoop(knoop); } if (!droog) begin(); if (stand == 2) zet(vd, 0x44, 1);
#ifdef KLEIN
    ruil[0] = ruil[1] = 0x7C;                                            /* zoals optie n */
#endif
#ifndef KAAL
    clock_t tik; if (n > 4 && strchr(v[4], 'k') && !droog) ZET(0x11C, 1);
    if (n > 4 && strchr(v[4], 'n') && !droog) ruil[0] = ruil[1] = 0x7C;      /* de helling van 1/w: de volgende driehoek schrijft hem toch weer */
    meet = n > 4 && strchr(v[4], 'p');
    tik = clock();
#endif
    t0 = vorige = klok();
    for (i = 0; !beelden || i < beelden; i++) {
#ifndef KAAL
        if (!beelden && kbhit()) { getch(); break; }
#endif
        int na, nb, nc; t2 = klok(); na = scene_begin(p + i * .002, a), nb = scene_midden(p + i * .002, b); nc = scene_eind(vsync, c); const uint32_t *w[5] = { a, kamer, b, knoop, c }; int l[5] = { na, nk, nb, nn, nc };
        if (stand == 2) { c[nc++] = 2 | 2 << 8; c[nc++] = 1u << 24 | 1; c[nc++] = (i + 1) & 0xFFFF; l[4] = nc; }
        for (k = 0; k < 5; k++) if (stand) stuur(w[k], l[k], terug); else reken(w[k], l[k]);
        t3 = klok(); som += t3 - t2;                                     /* zolang had dit beeld de processor nodig */
        if (terug) { while (klaar <= i) haal(); som += klok() - t3; }
    }
    beelden = i; if (!beelden) beelden = 1;
    if (stand == 2) { while (lees(vd, 0x44) >> 16 != ((unsigned)i & 0xFFFF)) leeg++; zet(vd, 0x44, 0); }
    if (!droog) rust();
    t1 = klok();
#ifndef KAAL
    tik = clock() - tik; if (!droog) ZET(0x210, 0);                  /* het scherm weer aan de VGA */
    if (tik > 0) zeg("%.2f beelden per seconde, ", (double)beelden * CLOCKS_PER_SEC / tik);
#endif
    zeg("KOP stand %d: %d beelden, %lu klokslagen per beeld, waarvan %lu bezet\n", stand, beelden, (unsigned long)((t1 - t0) / beelden), (unsigned long)(som / beelden));
    if (stand) zeg("%d keer gekeken, %d keer niets, %d keer vol\n", keren, leeg, vol);
    if (meet) zeg("per beeld: schrijven %lu, kijken en lezen %lu, opstellen %lu klokslagen\n", (unsigned long)(duur[0] / beelden), (unsigned long)(duur[1] / beelden), (unsigned long)(duur[2] / beelden));
    if (droog) zeg("controlesom %08lx\n", (unsigned long)som3);
    zeg("KLAAR\n"); return 0;
}
