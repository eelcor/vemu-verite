/* vrt_dos.c - de Vérité vanuit een DOS-programma (DJGPP), of vanuit een kale RISC-V op de 1768 (riscv/bord_1768.c): kaart zoeken op de PCI-bus, vensters openen, microcode laden, beeldstand zetten en de FIFO vullen.
 * De volgorde is die van pc/demo.asm. De microcode (V2000GL.UC, uit je eigen driver) staat naast het programma en gaat niet mee in dit project. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#ifdef __riscv
#include "bord_1768.h"
#define outportl bord_uit32
#define inportl bord_in32
#else
#include <pc.h>
#include <dpmi.h>
#include <go32.h>
#include <sys/nearptr.h>
#endif
#include "gl_verite.h"
#include "vrt_dos.h"
uint32_t gv_buffer[GV_VOL + 8192]; vrt_wacht_t vrt_wacht; static uint32_t bar0, bar2, io; static volatile uint8_t *ven, *reg; static int bezig, open_n, vrij_n;
#define R8(p)  (*(volatile uint8_t *)(reg + 0x20000 + (p)))
#define R32(p) (*(volatile uint32_t *)(reg + 0x20000 + (p)))
static void fout(const char *s) { vrt_dicht(); printf("Verite: %s\n", s); exit(1); }
static uint32_t cfg(int app, int r) { outportl(0xCF8, 0x80000000u | app << 11 | r); return inportl(0xCFC); }
#ifndef __riscv
static volatile uint8_t *venster(uint32_t a, uint32_t n) {
    __dpmi_meminfo m; m.address = a; m.size = n; if (__dpmi_physical_address_mapping(&m)) fout("geheugenvenster niet te openen"); return (volatile uint8_t *)(m.address + __djgpp_conventional_base);
}
#endif
/* de vastgehouden kern een instructie laten uitvoeren */
static void voer(uint32_t w) { long n = 1000000; R32(0x60) = 128; R32(0x64) = w; R8(0x48) = 2 + 4; while (R8(0x48) & 4) if (!--n) fout("de kern stapt niet"); }
static uint32_t be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3]; }
static uint32_t laad(const char *naam) {                                 /* ELF, 32 bits, big-endian */
    static uint8_t b[131072]; FILE *f = fopen(naam, "rb"); int n, i; uint32_t ph; if (!f) return 0;
    n = fread(b, 1, sizeof b, f); fclose(f); if (n < 52 || memcmp(b, "\177ELF\1\2", 6)) fout("V2000GL.UC is geen microcode van de V2000");
    ph = be32(b + 28);
    for (i = 0; i < (b[44] << 8 | b[45]); i++) {
        const uint8_t *p = b + ph + 32 * i; uint32_t off = be32(p + 4), a = be32(p + 8), fs = be32(p + 16), ms = be32(p + 20), k;
        if (be32(p) != 1) continue;
        if (off + fs > (uint32_t)n || a + ms > 0x100000) fout("vreemd segment in V2000GL.UC");
        for (k = 0; k < ms; k += 4) *(volatile uint32_t *)(ven + a + k) = k + 4 <= fs ? *(uint32_t *)(b + off + k) : 0;
        for (k = 0; k < fs; k += 1021 * 4) if (*(volatile uint32_t *)(ven + a + k) != *(uint32_t *)(b + off + k)) fout("het geheugen van de kaart geeft iets anders terug");
    }
    return be32(b + 24);
}
/* Hoeveel MB kan de chip zelf bereiken? Vlak onder 16, 8 en 4 MB een eigen getal zetten en teruglezen: ontbreekt het geheugen, dan komt er iets anders terug,
 * en keert het adres terug naar het begin, dan heeft de kleinere maat het overschreven. */
static int geheugen(void) {
    int mb; for (mb = 16; mb >= 4; mb /= 2) { voer(0x77F00000 | (mb * 16 - 1)); voer(0x76F10000 | mb); voer(0x7A00F1F0); }
    for (mb = 16; mb > 4; mb /= 2) {
        uint32_t w; voer(0x77F00000 | (mb * 16 - 1)); voer(0x72F200F0); voer(0); voer(0); voer(0x76F10400); voer(0x7A00F2F1); voer(0); voer(0);
        w = *(volatile uint32_t *)(ven + 0x400); if (be32((uint8_t *)&w) == (uint32_t)mb) break;
    }
    return mb;
}
void vrt_open(int breed, int hoog) {
    static const short S[][3] = { { 0x10E, 320, 200 }, { 0x130, 320, 240 }, { 0x131, 400, 300 }, { 0x132, 512, 384 }, { 0x133, 640, 400 }, { 0x111, 640, 480 }, { 0x114, 800, 600 } };
    int i, app, stand = 0; uint32_t start;
#ifndef __riscv
    __dpmi_regs r;
#endif
    for (i = 0; i < 7; i++) if (S[i][1] == breed && S[i][2] == hoog) stand = S[i][0];
    if (!stand) fout("deze beeldmaat is er niet: kies 320x200, 320x240, 400x300, 512x384, 640x400, 640x480 of 800x600");
    for (app = 0; app < 32; app++) if ((cfg(app, 0) & 0xFFFF) == 0x1163) break;
    if (app == 32) fout("geen kaart gevonden");
#ifdef __riscv                                                            /* geen ROM: zelf de adressen kiezen, buiten de cache om */
    outportl(0xCF8, 0x80000000u | app << 11 | 0x10); outportl(0xCFC, 0x12000000); outportl(0xCF8, 0x80000000u | app << 11 | 0x14); outportl(0xCFC, 0xE000);
    outportl(0xCF8, 0x80000000u | app << 11 | 0x18); outportl(0xCFC, 0x13000000); outportl(0xCF8, 0x80000000u | app << 11 | 4); outportl(0xCFC, 3);
#endif
    bar0 = cfg(app, 0x10) & ~15u; io = cfg(app, 0x14) & ~3u; bar2 = cfg(app, 0x18) & ~15u;
    if (!bar0 || !bar2) fout("de kaart heeft geen adressen (staat de ROM erin?)");
#ifdef __riscv
    ven = (volatile uint8_t *)bar0; reg = (volatile uint8_t *)bar2;
#else
    if (!__djgpp_nearptr_enable()) fout("geen toegang tot het geheugen buiten het programma");
    ven = venster(bar0, 0x100000); reg = venster(bar2, 0x40000);
#endif
    R8(0x48) = 3; for (i = 0; i < 1000; i++) (void)R8(0x48);             /* SoftReset en HoldRISC */
    R8(0x48) = 2; R8(0x43) = 1;                                          /* MemEndian: bytes laten zoals ze staan */
    if (!(start = laad("V2000GL.UC"))) fout("V2000GL.UC niet gevonden");
#ifdef __riscv
    { int b = 2 * breed, k; for (k = 0; k < b / 4 * hoog; k++) ((volatile uint32_t *)(ven + 0x100000))[k] = 0;                          /* zoals pc/vrtbios.asm */
      R32(0x88) = (breed / 8 - 1) | 0x00230400; R32(0x8C) = (hoog - 1) | 0x00810000; R32(0x94) = 0x100000; R32(0x98) = b & 63 ? b & 63 : 64; R32(0x84) = 0x704; R8(0x72) = 1; bezig = 1; }
#else
    memset(&r, 0, sizeof r); r.x.ax = 0x4F02; r.x.bx = stand; __dpmi_int(0x10, &r); if (r.x.ax != 0x4F) fout("de ROM kent deze beeldstand niet"); bezig = 1;
#endif
    voer(0x02252508); voer(0); voer(0); voer(0);                         /* ICacheOff uit [M] */
    gv_mb = geheugen();
    voer(0x76800000); voer(0x76810000);                                  /* %128 en %129 op 0: anders haalt de microcode een bewaarde toestand op die er niet is [M], en na de ROM staat er van alles in */
    voer(0x6C000000 | start >> 2); voer(0); R8(0x48) = 0;                /* sprong naar het begin, en loslaten */
}
/* De 40 registers van de Pixel Engine teruglezen [S] tabel 10: de vastgehouden kern haalt ze van 0xFFE00800 en zet ze op 0x400. Alleen vlak voor het stoppen. */
void vrt_toestand(uint32_t *u) {
    int n; R8(0x48) = 2; voer(0x76F00800); voer(0x77F1FFE0); voer(0x15F0F0F1); voer(0x76F10400);
    for (n = 0; n < 40; n++) { voer(0x72F200F0u | (2 * n) << 8); voer(0); voer(0); voer(0x7A00F2F1u | n << 16); }
    voer(0); for (n = 0; n < 40; n++) { uint32_t w = *(volatile uint32_t *)(ven + 0x400 + 4 * n); u[n] = be32((uint8_t *)&w); }
}
void vrt_dicht(void) {
#ifdef __riscv
    if (!bezig) return; bezig = 0; R8(0x48) = 2; R8(0x72) = 2;
#else
    __dpmi_regs r; if (!bezig) return; bezig = 0; R8(0x48) = 2; memset(&r, 0, sizeof r); r.x.ax = 3; __dpmi_int(0x10, &r);
#endif
}
/* FIFOInFree is hoogstens 32; op ons bord zit er een lange rij achter en blijft hij dan 31 */
void gv_spoel(const uint32_t *w, int n) {
    vrt_wacht.woorden += n;
    while (n) {
        int k; long t = 20000000;
        if (!vrij_n) { while (!(vrij_n = R8(0x40) & 63)) { vrt_wacht.vol++; if (!--t) { static char s[90]; sprintf(s, "de FIFO blijft vol, nog %d woorden, kern op %08x", n, (unsigned)(R32(0x60) = 129, R32(0x64))); fout(s); } } vrt_wacht.gelezen++; }
        k = n < vrij_n ? n : vrij_n; n -= k; vrij_n -= k;
#ifdef __riscv
        { volatile uint32_t *d = (volatile uint32_t *)reg; while (k--) *d = *w++; }
#else
        { void *d = (void *)reg; __asm__ volatile("cld; rep; movsl" : "+c"(k), "+S"(w), "+D"(d) : : "memory", "cc"); }
#endif
    }
    vrij_n = 0;
}
/* Na elke wissel meldt de chip zich in de uitvoer-FIFO. Hoogstens een heel beeld vooruit lopen. */
void vrt_beeld(int hoogstens) {
    long t = 20000000; open_n++;
    for (;;) { while (R8(0x41) & 15) { (void)*(volatile uint32_t *)reg; open_n--; } if (open_n <= hoogstens) return; vrt_wacht.beeld++; if (!--t) fout("de chip meldt geen beeld meer"); }
}
