/* Host-interface: reset, HoldRISC, StepRISC, Status, StateIndex/StateData, FIFO-poorten met byteswap. */
#include "verite.h"
#include <string.h>
static int ok = 0, n = 0;
/* Zoals een echte driver: instructies in het decodeerregister zetten en stap voor stap uitvoeren (tabel 10). */
static void force(vrt_t *v, uint32_t insn) { vrt_io_write(v, 0x60, 128, 1); vrt_io_write(v, 0x64, insn, 4); vrt_io_write(v, 0x48, 0x02 | 0x04, 1); }
static uint32_t state(vrt_t *v, uint32_t idx) { vrt_io_write(v, 0x60, idx, 1); return vrt_io_read(v, 0x64, 4); }
static uint32_t read_reg(vrt_t *v, unsigned r) {
    uint32_t ir = state(v, 128), x;
    vrt_io_write(v, 0x64, 0x10000000u | r, 4); x = state(v, 130);   /* add zero, zero, %r: S1 aflezen */
    vrt_io_write(v, 0x64, ir, 4); return x;                          /* oude instructie terugzetten */
}
#define CHECK(c, m) do { n++; if (c) { ok++; printf("OK    %s\n", m); } else printf("FOUT  %s\n", m); } while (0)
int main(int argc, char **argv) {
    vrt_t *v = vrt_new(1 << 20);
    FILE *f = fopen(argc > 1 ? argv[1] : "tests/fib.ram.bin", "rb"); int c, a = 0;
    while ((c = fgetc(f)) != EOF) vrt_mem_w(v, a++, (uint32_t)c, 1);
    CHECK((vrt_io_read(v, 0x4A, 1) & 0x82) == 0x82, "na reset: Status meldt RISCHeld en Idle");
    CHECK(state(v, 129) == 0xFFFFFFF0u, "pc na reset = 0xFFFFFFF0 (StateIndex 129)");
    force(v, 0x76960100); force(v, 0x6F000096); force(v, 0);    /* li %150, #0x100; jmprl zero, (%150); nop */
    CHECK(state(v, 129) == 0x100, "pc zetten met jmprl via StateData en StepRISC");
    for (int k = 0; k < 3; k++) vrt_io_write(v, 0x48, 0x02 | 0x04, 1);   /* HoldRISC + StepRISC */
    CHECK(state(v, 129) == 0x10C, "drie StepRISC-schrijfacties: pc = 0x10C");
    CHECK((vrt_io_read(v, 0x48, 1) & 0x04) == 0, "StepRISC wordt na de stap gewist");
    CHECK(read_reg(v, 130) == 20, "register %130 lezen via de S1-operand = 20");
    CHECK(state(v, 7) == 0xFFFFFFFFu && state(v, 24) == 41, "Pixel Engine-registers lezen via StateIndex");
    vrt_io_write(v, 0x48, 0x00, 1);                             /* loslaten */
    int s = vrt_run(v, 100000);
    CHECK(s == VRT_HALTED && (vrt_io_read(v, 0x4A, 1) & 1), "na loslaten: RISC loopt tot halt, Status bit RISCHalted");
    CHECK(vrt_io_read(v, 0x44, 2) & (1 << 3), "Intr: HaltIntr gezet");
    vrt_io_write(v, 0x44, 1 << 3, 2);
    CHECK(!(vrt_io_read(v, 0x44, 2) & (1 << 3)), "Intr: schrijf-1-om-te-wissen");
    vrt_io_write(v, 0x04, 0x11223344, 4);                       /* poort 0x04: B3<->B0, B2<->B1 */
    CHECK(v->fin[v->fin_head] == 0x44332211u, "FIFO-poort 0x04 draait de bytes om");
    CHECK(vrt_io_read(v, 0x40, 1) == 31, "FIFOInFree = 31 na één woord");
    /* Flag, Comm en Status met een klein programma: or flag, flag, #0x51; add %130, fifo, zero (2x) */
    vrt_reset(v, 1);
    vrt_mem_w(v, 0x100, 0x05252551, 4); vrt_mem_w(v, 0x104, 0x10822100, 4); vrt_mem_w(v, 0x108, 0x10822100, 4);
    vrt_set_pc(v, 0x100); vrt_io_write(v, 0x42, 0x09, 1); vrt_io_write(v, 0x00, 7, 4); vrt_io_write(v, 0x48, 0, 1);
    s = vrt_run(v, 100);
    CHECK(s == VRT_STALL_FIFO_IN && vrt_io_read(v, 0x4A, 1) == (0x80 | 0x10 | 0x0C), "Status: InputFIFOStall, PixelIdle, FillIdle en Idle");
    CHECK(vrt_io_read(v, 0x42, 1) == 0x59, "Comm: RISCStatus uit Flag, SysStatus van de host");
    CHECK((vrt_io_read(v, 0x44, 2) & 0x404) == 0x404, "Intr: RISCIntr door SignalSys en IdleIntr bij stilstand");
    vrt_io_write(v, 0x44, 4, 2);
    CHECK(!(v->flag & 1), "RISCIntr wissen zet SignalSys terug");
    vrt_io_read(v, 0x00, 4);
    CHECK(vrt_io_read(v, 0x44, 2) & 0x10, "FIFOErrorIntr bij lezen uit een lege uitvoer-FIFO");
    v->spr[3] = 0x55; v->seg = 0x123; vrt_io_write(v, 0x46, 0x10, 2); v->gpr[5] = 77;
    vrt_reset(v, 0);
    CHECK(v->spr[3] == 0 && v->seg == 0 && v->flag == 8 && v->pc == 0xFFFFFFF0u && (vrt_io_read(v, 0x46, 2) & 0x10),
          "SoftReset: interne toestand terug, IntrEn (PCI-kant) blijft staan");
    /* De startreeks van Speedy3D: ICacheOff aan, met sprongen door de cache lopen, ICacheOff uit, naar het begin springen, loslaten */
    vrt_reset(v, 1); vrt_io_write(v, 0x72, 1, 1);
    vrt_mem_w(v, 0x2000, 0x10822100, 4); vrt_mem_w(v, 0x2004, 0x11218200, 4);   /* add %130, fifo, zero; sub fifo, %130, zero */
    vrt_mem_w(v, 0x2008, 0x6D000000, 4);                                       /* halt */
    force(v, 0x05252508); for (int k = 0; k < 3; k++) force(v, 0);
    CHECK(v->flag & 8, "startreeks: 0x05252508 zet ICacheOff");
    for (uint32_t w = 0; w < 0x800; w += 0x20) { force(v, 0x6C000000u | w >> 2); force(v, 0); }
    force(v, 0x02252508); for (int k = 0; k < 3; k++) force(v, 0);
    CHECK(!(v->flag & 8), "startreeks: 0x02252508 wist ICacheOff");
    force(v, 0x6C000000u | 0x2000 >> 2); force(v, 0);
    CHECK(state(v, 129) == 0x2000, "startreeks: de kern staat op het begin van de microcode");
    vrt_io_write(v, 0x48, vrt_io_read(v, 0x48, 1) & ~2u, 1); vrt_io_write(v, 0x00, 0xCAFEF00D, 4);
    s = vrt_run(v, 100);
    CHECK(s == VRT_HALTED && vrt_io_read(v, 0x00, 4) == 0xCAFEF00Du, "startreeks: de microcode loopt en antwoordt via de FIFO");
    /* Beeldregisters [S] 5.14: schaduwwaarden, beeldwissel, en dezelfde registers vanuit de RISC op 0xFFE00400 en verder */
    vrt_reset(v, 1);
    vrt_io_write(v, 0x88, 0x230427, 4); uint32_t eerst = vrt_io_read(v, 0x88, 4); vrt_io_write(v, 0x8C, 0x8100C7, 4);
    CHECK(eerst != 0x230427 && vrt_io_read(v, 0x88, 4) == 0x230427, "CRTCHorz gaat pas in als CRTCVert wordt geschreven");
    vrt_vsync(v, 1); vrt_vsync(v, 0);
    CHECK((vrt_io_read(v, 0x84, 4) & 0x44000) == 0x44000, "beeldwissel: FrameSwitched en FrameDisplayed gezet");
    vrt_mem_w(v, 0x100, 0x76820100, 4); vrt_mem_w(v, 0x104, 0x77A1FFE0, 4); vrt_mem_w(v, 0x108, 0x76A204A0, 4);   /* li %130, 0x100; lui %161, 0xffe0; li %162, 0x4a0 */
    vrt_mem_w(v, 0x10C, 0x15A1A1A2, 4); vrt_mem_w(v, 0x110, 0x7A0082A1, 4); vrt_mem_w(v, 0x114, 0x6D000000, 4);   /* or %161, %161, %162; sw 0(%161), %130; halt */
    vrt_set_pc(v, 0x100); vrt_io_write(v, 0x48, 0, 1); s = vrt_run(v, 100);
    CHECK(s == VRT_HALTED && vrt_io_read(v, 0x94, 4) == 0x100 && !(vrt_io_read(v, 0x84, 4) & 0x44000), "RISC schrijft FrameBaseA: beide bits gewist");
    vrt_vsync(v, 1);
    CHECK((vrt_io_read(v, 0x84, 4) & 0x44000) == 0x40000 && (vrt_mem_r(v, 0xFFE00420u, 4) & 0x44000) == 0x40000, "begin van de onderdrukking: alleen FrameSwitched");
    vrt_io_write(v, 0x94, 0x200, 4);
    CHECK((vrt_io_read(v, 0x84, 4) & 0x44000) == 0x40000, "FrameBaseA tijdens de onderdrukking: FrameSwitched blijft staan");
    vrt_io_write(v, 0x84, 0x44704, 4);
    CHECK((vrt_io_read(v, 0x84, 4) & 0x44000) == 0x40000, "FrameSwitched en FrameDisplayed zijn alleen te lezen");
    /* Kleurentabel [S] 7: de host schrijft kleur 255 en dan vanzelf kleur 0; terug te lezen vanuit de RISC */
    vrt_io_write(v, 0xB0, 255, 1); for (int k = 1; k <= 6; k++) vrt_io_write(v, 0xB1, (uint32_t)k, 1);
    vrt_mem_w(v, 0xFFE00598u, 0, 4);
    CHECK(vrt_mem_r(v, 0xFFE00588u, 4) == 4 && vrt_mem_r(v, 0xFFE00588u, 4) == 5 && v->palet[767] == 3, "kleurentabel: schrijven via 0xB1, lezen via 0xFFE00588");
    printf("%d/%d geslaagd\n", ok, n);
    return ok == n ? 0 : 1;
}
