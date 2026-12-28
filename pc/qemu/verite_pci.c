/* verite_pci.c - vemu als PCI-kaart in QEMU 11, om DOS-programma's voor de Vérité op te proberen (niet cyclusgetrouw).
 *
 * Bouwen: pc/qemu/bouw.sh. Vensters als in pc/vrt_host.sv: BAR0 16 MB geheugen, BAR1 256 I/O-poorten, BAR2 256 KB registers.
 * De chip loopt alleen als de pc iets schrijft of leest, en dan tot hij stilstaat of tot STUK instructies.
 * De beeldregisters zitten in vemu; hier komen de beeldstraal en de beeldwissel erbij, altijd op 60 Hz [A]. Er is geen DMA.
 * SPDX-License-Identifier: GPL-2.0-or-later
 */
#include "qemu/osdep.h"
#include "qemu/units.h"
#include "qemu/timer.h"
#include "hw/pci/pci_device.h"
#include "hw/core/qdev-properties.h"
#include "ui/console.h"
#include "ui/surface.h"
#include "qom/object.h"
#include "verite.h"

#define GEHEUGEN (16 * MiB)
#define STUK 200000
#define TYPE_VERITE "verite"
OBJECT_DECLARE_SIMPLE_TYPE(VeriteState, VERITE)

struct VeriteState {
    PCIDevice pdev;
    MemoryRegion geh, io, reg;
    QemuConsole *con;
    vrt_t *v;
    uint32_t r[64];                     /* registers die vemu niet kent: 0x70-0x7C, 0xA0-0xAC en 0xC0-0xFC */
    char *logboek, *opdrachten;
    FILE *log, *fifo;
    uint32_t vorig, regels, rommel; uint64_t zelfde;
};

/* Plaats van de beeldstraal bij 60 beelden per seconde: CRTCStatus [S] tabel 5.14b, en het begin en einde van de onderdrukking aan vemu melden. */
static void straal(VeriteState *s)
{
    uint32_t v = s->v->crtc[3], h = s->v->crtc[2];
    unsigned a = (v & 0x7FF) + 1, bp = (v >> 11 & 63) + 1, sy = (v >> 17 & 7) + 1, fp = (v >> 20 & 63) + 1, st;
    uint64_t t = qemu_clock_get_ns(QEMU_CLOCK_VIRTUAL) % 16666667 * (a + bp + sy + fp);
    unsigned l = t / 16666667, k = t % 16666667 * ((h & 255) + 20) / 16666667;
    if (l < a) { st = 0; l = a - 1 - l; } else if ((l -= a) < fp) { st = 1; l = fp - 1 - l; }
    else if ((l -= fp) < sy) { st = 3; l = sy - 1 - l; } else { st = 2; l = bp - 1 - (l - sy); }
    s->v->crtc[7] = st << 22 | l << 11 | (k <= (h & 255) ? (h & 255) - k : 3u << 9);
    if (!!st != s->v->vblank) { vrt_vsync(s->v, !!st); }
}

static void loop(VeriteState *s)
{
    straal(s);
    if (!s->v->held && !s->v->halted) {
        int e = vrt_run(s->v, STUK);
        if (e == VRT_TRAP && s->log) {
            fprintf(s->log, "TRAP opcode %08x op %08x\n", s->v->trap_op, s->v->trap_pc);
        }
    }
}

static int bytes_pp(uint32_t ctl) { unsigned f = ctl & 15; return 1 << ((f >> 2) - (f >> 3)); }   /* ScrnFmt 1, 2, 4, 5, 6 en 12 */

/* De regelafstand uit CRTCOffset: de formule van [S] tabel 5.14b andersom */
static int stap(VeriteState *s, int *breed, int *hoog)
{
    uint32_t *c = s->v->crtc, ctl = c[1];
    int fs = ctl & 0x800000 ? 256 : ctl & 16 ? 128 : 64, w = ((c[2] & 255) + 1) * 8, wb = w * bytes_pp(ctl), rest = wb % fs;
    *breed = w; *hoog = (c[3] & 0x7FF) + 1;
    return (int)(c[6] & 0xFFFF) + wb - rest - ((c[5] & 7) || rest ? 0 : fs);
}

/* Alles wat de tekening bepaalt, om los na te spelen: IN poort woord, UIT 0 woord, MEM adres waarde bytes (chipvolgorde), hooguit `regels` regels */
static void noteer(VeriteState *s, const char *soort, uint32_t a, uint32_t x, unsigned n)
{
    if (!s->fifo || !s->regels) { return; }
    if (n) { fprintf(s->fifo, "MEM%u%u %x %x\n", n, vrt_io_read(s->v, 0x43, 1) & 3, a, x); } else { fprintf(s->fifo, "%s %x %08x\n", soort, a, x); }
    if (!--s->regels) { fclose(s->fifo); s->fifo = NULL; }
}

static uint32_t reg_r(VeriteState *s, uint32_t p, int n)
{
    uint32_t x = 0;
    if (p < 0x10) {
        loop(s);
        x = vrt_io_read(s->v, p & 0xC, 4);
        noteer(s, "UIT", 0, x, 0);
        return x;
    }
    if ((p >= 0x80 && p < 0xA0) || (p >= 0xB0 && p < 0xC0)) { loop(s); return vrt_io_read(s->v, p, n); }
    if (p < 0x70) {
        if (p >= 0x40 && p < 0x4C) { loop(s); }
        if (p >= 0x60) { return vrt_io_read(s->v, p & ~3u, 4); }
        for (int k = 0; k < n; k++) {
            uint32_t q = p + k;
            uint32_t y = q == 0x45 || q == 0x47 ? vrt_io_read(s->v, q - 1, 2) >> 8 : vrt_io_read(s->v, q, 1);
            x |= (y & 255) << 8 * k;
        }
        return x;
    }
    return s->r[p / 4] >> 8 * (p & 3);
}

static void reg_w(VeriteState *s, uint32_t p, uint32_t x, int n)
{
    if (p < 0x10) {
        noteer(s, "IN", p >> 2, x, 0);
        vrt_io_write(s->v, p & 0xC, x, 4);
        loop(s);
        return;
    }
    if (p == 0x44 || p == 0x46) {
        vrt_io_write(s->v, p, x & 0xFFFF, 2);
        if (n == 4) { vrt_io_write(s->v, 0x46, x >> 16, 2); }
    } else if (p == 0x60 || p == 0x64) {
        vrt_io_write(s->v, p, x, 4);
    } else if ((p >= 0x80 && p < 0xA0) || (p >= 0xB0 && p < 0xC0)) {
        straal(s); vrt_io_write(s->v, p, x, n);
    } else if (p < 0x70) {
        for (int k = 0; k < n; k++) { vrt_io_write(s->v, p + k, x >> 8 * k & 255, 1); }
    } else {
        uint32_t m = (n == 4 ? ~0u : (1u << 8 * n) - 1) << 8 * (p & 3);
        s->r[p / 4] = (s->r[p / 4] & ~m) | (x << 8 * (p & 3) & m);
        if (p <= 0x72 && p + n > 0x72) { vrt_io_write(s->v, 0x72, s->r[0x70 / 4] >> 16 & 255, 1); }
    }
}

static void schrijf(VeriteState *s, const char *soort, uint32_t p, uint32_t x, int n)
{
    uint32_t sleutel;
    if (!s->log || p < 0x10) { return; }
    sleutel = p | x << 8 ^ (uint32_t)soort[0] << 24;
    if (sleutel == s->vorig) { s->zelfde++; return; }
    if (s->zelfde) { fprintf(s->log, "   nog %" PRIu64 " keer\n", s->zelfde); }
    s->vorig = sleutel; s->zelfde = 0;
    fprintf(s->log, "%s %02x %0*x\n", soort, p, 2 * n, x);
    fflush(s->log);
}

static uint64_t io_r(void *o, hwaddr a, unsigned n)
{
    uint32_t x = reg_r(o, a, n);
    if (n < 4) { x &= (1u << 8 * n) - 1; }
    schrijf(o, "R", a, x, n);
    return x;
}
static void io_w(void *o, hwaddr a, uint64_t x, unsigned n) { schrijf(o, "W", a, x, n); reg_w(o, a, x, n); }

/* 0x00000-0x1FFFF: de FIFO, met de bytevolgorde in adresbits 16:15. 0x20000: de registers */
static uint64_t mm_r(void *o, hwaddr a, unsigned n) { return a < 0x20000 ? reg_r(o, (a >> 15 & 3) << 2, 4) : io_r(o, a & 255, n); }
static void mm_w(void *o, hwaddr a, uint64_t x, unsigned n)
{
    if (a < 0x20000) { reg_w(o, (a >> 15 & 3) << 2, x, 4); } else { io_w(o, a & 255, x, n); }
}

static uint32_t plek(VeriteState *s, uint32_t a)
{
    static const uint8_t om[4] = { 3, 0, 2, 1 };       /* MemEndian: welke byte van het chipwoord de host op a ziet */
    return (a ^ om[vrt_io_read(s->v, 0x43, 1) & 3]) & (GEHEUGEN - 1);
}
static uint64_t geh_r(void *o, hwaddr a, unsigned n)
{
    VeriteState *s = o; uint32_t x = 0;
    for (unsigned k = 0; k < n; k++) { x |= (uint32_t)s->v->mem[plek(s, a + k)] << 8 * k; }
    return x;
}
static void geh_w(void *o, hwaddr a, uint64_t x, unsigned n)
{
    VeriteState *s = o;
    noteer(s, "MEM", a, x, n);
    for (unsigned k = 0; k < n; k++) { s->v->mem[plek(s, a + k)] = x >> 8 * k; }
}

#define OPS(naam, l, w, onder) static const MemoryRegionOps naam = { .read = l, .write = w, .endianness = DEVICE_LITTLE_ENDIAN, \
    .valid = { .min_access_size = 1, .max_access_size = 4, .unaligned = true }, \
    .impl = { .min_access_size = onder, .max_access_size = 4, .unaligned = true } }
OPS(io_ops, io_r, io_w, 1);
OPS(mm_ops, mm_r, mm_w, 1);
OPS(geh_ops, geh_r, geh_w, 1);

static void beeld(void *o)
{
    VeriteState *s = o; int w, h, st = stap(s, &w, &h), bpp = bytes_pp(s->v->crtc[1]), fmt = s->v->crtc[1] & 15;
    uint32_t b = s->v->crtc[5];
    DisplaySurface *d = qemu_console_surface(s->con);
    if (!s->v->crtc[2] || h < 16) { return; }         /* nog geen beeldstand */
    if (surface_width(d) != w || surface_height(d) != h) {
        qemu_console_resize(s->con, w, h); d = qemu_console_surface(s->con);
    }
    for (int y = 0; y < h; y++) {
        uint32_t *u = (uint32_t *)((uint8_t *)surface_data(d) + y * surface_stride(d));
        for (int x = 0; x < w; x++) {
            const uint8_t *m = s->v->mem; uint32_t a = b + y * st + x * bpp, p, k = GEHEUGEN - 1;
            if (bpp == 2) {
                p = m[a & k] << 8 | m[(a + 1) & k];
                u[x] = fmt == 6 ? (p >> 10 & 31) << 19 | (p >> 5 & 31) << 11 | (p & 31) << 3 : (p >> 11) << 19 | (p >> 5 & 63) << 10 | (p & 31) << 3;
            } else if (bpp == 4) {
                u[x] = m[(a + 1) & k] << 16 | m[(a + 2) & k] << 8 | m[(a + 3) & k];
            } else {
                u[x] = m[a & k] * 0x010101u;
            }
        }
    }
    dpy_gfx_update_full(s->con);
}
static const GraphicHwOps beeld_ops = { .gfx_update = beeld };

static void verite_realize(PCIDevice *p, Error **errp)
{
    VeriteState *s = VERITE(p);
    s->v = vrt_new(GEHEUGEN);
    vrt_reset(s->v, 1);
    if (s->rommel) {                                    /* zoals een echte kaart na het aanzetten: willekeurig geheugen en willekeurige registers */
        uint32_t x = s->rommel;
        for (uint32_t i = 0; i < GEHEUGEN; i++) { x ^= x << 13; x ^= x >> 17; x ^= x << 5; s->v->mem[i] = x >> 11; }
        for (int i = 0; i < 128; i++) { x ^= x << 13; x ^= x >> 17; x ^= x << 5; s->v->gpr[i] = x; }
    }
    s->r[0x70 / 4] = 2u << 16;                          /* Mode: VGA */
    if (s->logboek) { s->log = fopen(s->logboek, "w"); }
    if (s->opdrachten) { s->fifo = fopen(s->opdrachten, "w"); }
    p->config[PCI_INTERRUPT_PIN] = 1;
    memory_region_init_io(&s->geh, OBJECT(s), &geh_ops, s, "verite-geheugen", 16 * MiB);
    memory_region_init_io(&s->io, OBJECT(s), &io_ops, s, "verite-io", 256);
    memory_region_init_io(&s->reg, OBJECT(s), &mm_ops, s, "verite-registers", 256 * KiB);
    pci_register_bar(p, 0, PCI_BASE_ADDRESS_SPACE_MEMORY, &s->geh);
    pci_register_bar(p, 1, PCI_BASE_ADDRESS_SPACE_IO, &s->io);
    pci_register_bar(p, 2, PCI_BASE_ADDRESS_SPACE_MEMORY, &s->reg);
    s->con = graphic_console_init(DEVICE(p), 0, &beeld_ops, s);
}
static void verite_exit(PCIDevice *p)
{
    VeriteState *s = VERITE(p);
    if (s->log) { fclose(s->log); }
    if (s->fifo) { fclose(s->fifo); }
    vrt_free(s->v);
}
static const Property verite_props[] = {
    DEFINE_PROP_STRING("logboek", VeriteState, logboek),        /* alle registertoegangen */
    DEFINE_PROP_STRING("fifo", VeriteState, opdrachten),        /* FIFO en geheugenvenster, zie noteer() */
    DEFINE_PROP_UINT32("rommel", VeriteState, rommel, 1),       /* beginwaarde voor willekeurige inhoud; 0 = alles nul */
    DEFINE_PROP_UINT32("regels", VeriteState, regels, 4000000),
};
static void verite_class_init(ObjectClass *c, const void *data)
{
    DeviceClass *dc = DEVICE_CLASS(c);
    PCIDeviceClass *k = PCI_DEVICE_CLASS(c);
    k->realize = verite_realize;
    k->exit = verite_exit;
    k->vendor_id = 0x1163;
    k->device_id = 0x2000;
    k->class_id = PCI_CLASS_DISPLAY_OTHER;              /* de VGA van QEMU blijft de gewone beeldkaart */
    device_class_set_props(dc, verite_props);
    set_bit(DEVICE_CATEGORY_DISPLAY, dc->categories);
}
static const TypeInfo verite_types[] = { {
    .name = TYPE_VERITE, .parent = TYPE_PCI_DEVICE, .instance_size = sizeof(VeriteState), .class_init = verite_class_init,
    .interfaces = (const InterfaceInfo[]) { { INTERFACE_CONVENTIONAL_PCI_DEVICE }, { } },
} };
DEFINE_TYPES(verite_types)
