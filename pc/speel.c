/* speel.c - speelt de busopdrachten van de pc (tb_pc +bus=) na op vemu: elke schrijfactie op een poort, register of het geheugenvenster.
 * Zo krijgt de emulator precies wat de RTL kreeg, ook het laden, de bytevolgorde en het starten via StateData en StepRISC.
 * Gebruik: speel bus.txt uit.bin adres lengte     schrijft dat stuk van het kaartgeheugen */
#include "verite.h"
#include <stdio.h>
#include <stdlib.h>
static uint32_t swab(uint32_t x, int s) {
    if (s & 1) x = s == 1 ? __builtin_bswap32(x) : (x >> 16 | x << 16);
    return s == 2 ? (x >> 8 & 0x00FF00FF) | (x << 8 & 0xFF00FF00) : x;
}
int main(int argc, char **argv) {
    if (argc < 5) return 2;
    vrt_t *v = vrt_new(4 << 20); FILE *f = fopen(argv[1], "r"); char soort; unsigned a, be, d, cf8 = 0, ven = 0, reg = 0, io = 0; long n = 0, fifo = 0, regs = 0;
    if (!f) return 2;
    while (fscanf(f, " %c %x %x %x", &soort, &a, &be, &d) == 4) {
        unsigned off;
        n++;
        if (soort == 'I') {
            if (a == 0xCF8) { cf8 = d; continue; }
            if (a == 0xCFC) { if ((cf8 & 0xFC) == 0x10) ven = d; if ((cf8 & 0xFC) == 0x14) io = d & ~1u; if ((cf8 & 0xFC) == 0x18) reg = d; continue; }
            if (!io || (a & ~0xFFu) != io) { printf("onbekende poort %x\n", a); return 1; }
            off = a & 0xFF;
        } else if (reg && a - reg < 0x40000) {
            off = a - reg; off = off < 0x20000 ? off >> 15 << 2 : off & 0xFF;
        } else if (ven && a - ven < 0x1000000) {            /* geheugenvenster; MemEndian [S] 5.4 */
            int s = v->memendian & 3; uint32_t w = swab(d, s), m = swab((be & 1 ? 0xFF : 0) | (be & 2 ? 0xFF00 : 0) | (be & 4 ? 0xFF0000 : 0) | (be & 8 ? 0xFF000000u : 0), s);
            vrt_mem_w(v, a - ven, (vrt_mem_r(v, a - ven, 4) & ~m) | (w & m), 4); continue;
        } else { printf("onbekend adres %x\n", a); return 1; }
        if (off < 0x10) {
            if (VRT_FIFO_IN == v->fin_cnt) vrt_run(v, 100000000);
            vrt_io_write(v, off, d, 4); fifo++;
        } else {
            regs++;
            if (off >= 0x90 && off < 0x98) continue;        /* FrameBase: geen beelduitvoer in vemu */
            if (be == 15) vrt_io_write(v, off, d, 4);
            else for (int k = 0; k < 4; k++) if (be >> k & 1) vrt_io_write(v, off + k, d >> 8 * k & 255, 1);
        }
        if (!v->held && off >= 0x10) vrt_run(v, 100000000);
    }
    vrt_run(v, 100000000);
    if (v->intr & 0x10) { printf("schrijven in een volle FIFO\n"); return 1; }
    f = fopen(argv[2], "wb"); unsigned van = strtoul(argv[3], 0, 0), len = strtoul(argv[4], 0, 0);
    for (unsigned k = 0; k < len; k++) fputc(vrt_mem_r(v, van + k, 1), f);
    fclose(f); printf("%ld opdrachten nagespeeld: %ld FIFO-woorden, %ld registers\n", n, fifo, regs);
    return 0;
}
