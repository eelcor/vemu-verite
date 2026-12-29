/* v2_dos.c - de Voodoo 2 vanuit een DOS-programma (DJGPP), of vanuit de kale RISC-V op de 1768 (riscv/bord_1768.c), openen, en desgewenst de Vérité ernaast met microcode/muur.s. Eigen code; er is geen driver nodig.
 * De processor brengt de uitkomst van de Vérité zelf over: dat kon in 1997 in elke pc met beide kaarten. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef __riscv
#include "bord_1768.h"
#define outportl bord_uit32
#define inportl bord_in32
#else
#include <signal.h>
#include <pc.h>
#include <dpmi.h>
#include <sys/nearptr.h>
#endif
#include "gl_voodoo2.h"
#include "v2_dos.h"
#include "muur_uc.h"
static volatile uint8_t *ven, *reg; static int bezig;
#define R8(p)  (*(volatile uint8_t *)(reg + 0x20000 + (p)))
#define R32(p) (*(volatile uint32_t *)(reg + 0x20000 + (p)))
static void fout(const char *s) { v2_dicht(); printf("GL2: %s\n", s); exit(1); }
static uint32_t lees(int app, int r) { outportl(0xCF8, 0x80000000u | app << 11 | r); return inportl(0xCFC); }
static void zet(int app, int r, uint32_t w) { outportl(0xCF8, 0x80000000u | app << 11 | r); outportl(0xCFC, w); }
#ifdef __riscv
static volatile uint8_t *venster(uint32_t a, uint32_t n) { return (volatile uint8_t *)a; }      /* ligt buiten de cache, zie pc/rv_brug.sv */
#else
static volatile uint8_t *venster(uint32_t a, uint32_t n) {
    __dpmi_meminfo m; m.address = a; m.size = n; if (__dpmi_physical_address_mapping(&m)) fout("geheugenvenster niet te openen"); return (volatile uint8_t *)(m.address + __djgpp_conventional_base);
}
#endif
static void voer(uint32_t w) { long n = 1000000; R32(0x60) = 128; R32(0x64) = w; R8(0x48) = 2 + 4; while (R8(0x48) & 4) if (!--n) fout("de kern van de Verite stapt niet"); }      /* de vastgehouden kern een instructie laten uitvoeren */
/* hoeveel MB kan de chip zelf bereiken? zoals in vrt_dos.c, maar met woorden zonder omdraaien */
static int geheugen(void) {
    int mb; for (mb = 16; mb >= 4; mb /= 2) { voer(0x77F00000 | (mb * 16 - 1)); voer(0x76F10000 | mb); voer(0x7A00F1F0); }
    for (mb = 16; mb > 4; mb /= 2) { voer(0x77F00000 | (mb * 16 - 1)); voer(0x72F200F0); voer(0); voer(0); voer(0x76F10400); voer(0x7A00F2F1); voer(0); voer(0); if (*(volatile uint32_t *)(ven + 0x400) == (uint32_t)mb) break; }
    return mb;
}
static void verite(int hoogstens) {
    unsigned i, n = sizeof MUUR_UC / 4; int app, mb; volatile uint32_t *m;
    for (app = 0; app < 32 && (lees(app, 0) & 0xFFFF) != 0x1163; app++);
    if (app == 32) fout("geen Verite gevonden");
#ifdef __riscv                                                            /* geen ROM: zelf de adressen kiezen */
    zet(app, 0x10, 0x12000000); zet(app, 0x14, 0xE000); zet(app, 0x18, 0x13000000);
#endif
    if (!(lees(app, 0x10) & ~15u) || !(lees(app, 0x18) & ~15u)) fout("de Verite heeft geen adressen");
    zet(app, 4, (lees(app, 4) & 0xFFFF) | 3); ven = venster(lees(app, 0x10) & ~15u, 0x100000); reg = venster(lees(app, 0x18) & ~15u, 0x40000);
    R8(0x48) = 3; for (i = 0; i < 1000; i++) (void)R8(0x48);             /* SoftReset en HoldRISC */
    R8(0x48) = 2; R8(0x43) = 0; mb = geheugen();                      /* woorden zonder omdraaien */
    m = (volatile uint32_t *)(ven + 0x100); for (i = 0; i < n; i++) m[i] = MUUR_UC[i];
    for (i = 0; i < n; i++) if (m[i] != MUUR_UC[i]) fout("het geheugen van de Verite klopt niet");
    /* pas na het laden de instructiecache leegmaken (ICacheOff omzetten): tijdens het stappen hierboven haalt de kern al vooruit op, bij ons bord vanaf 0x100, en dan staat er nog wat er voor het laden stond [M] */
    voer(0x02252508); voer(0); voer(0); voer(0);
    voer(0x6C000000 | 0x100 >> 2); voer(0); R8(0x48) = 0; vrt_fifo = (volatile uint32_t *)reg; vrt_stand = reg + 0x20040; vrt_mb = mb < hoogstens ? mb : hoogstens;
}
#ifndef __riscv
/* bij een crash eerst het gewone scherm terug, anders staat de melding achter het laatste beeld */
static void crash(int s) { signal(s, SIG_DFL); v2_dicht(); __djgpp_traceback_exit(s); }
#endif
void v2_open(int b, int h, int mb) {
    int app; for (app = 0; app < 32 && lees(app, 0) != 0x0002121A; app++);
    if (app == 32) fout("geen Voodoo 2 gevonden");
#ifdef __riscv
    zet(app, 0x10, 0x14000000);
#endif
    if (!(lees(app, 0x10) & ~15u)) fout("de Voodoo 2 heeft geen adres");
#ifndef __riscv
    if (!__djgpp_nearptr_enable()) fout("geen toegang tot het geheugen buiten het programma");
#endif
    if (mb) verite(mb);
    zet(app, 4, 2); zet(app, 0x40, 1); v2_kaart = (volatile uint32_t *)venster(lees(app, 0x10) & ~15u, 0x1000000); bezig = 1;
#ifndef __riscv
    signal(SIGSEGV, crash); signal(SIGILL, crash);
#endif
    v2_begin(b, h);
}
#ifdef __riscv
void v2_dicht(void) { if (reg) R8(0x48) = 2; reg = 0; if (!bezig) return; bezig = 0; v2_eind(); }
#else
void v2_dicht(void) { __dpmi_regs r; if (reg) R8(0x48) = 2; reg = 0; if (!bezig) return; bezig = 0; v2_eind(); memset(&r, 0, sizeof r); r.x.ax = 3; __dpmi_int(0x10, &r); }
#endif
