/* voodoo_pci.c - onze Voodoo 1 of 2 (de RTL zelf, met zSST) als PCI-kaart in QEMU 11: om te zien of Glide hem herkent en kan gebruiken. Heel traag.
 *
 * De chip zit in een losse bibliotheek (lib=, gemaakt met tools/voodoo_qemu.py) en loopt alleen als de pc iets schrijft of leest, plus wat extra bij het lezen van
 * de status en op een klok van 10 ms. BAR0 is 16 MB; de configuratieregisters vanaf 40 komen uit de RTL.
 * SPDX-License-Identifier: GPL-2.0-or-later
 */
#include "qemu/osdep.h"
#include "qemu/units.h"
#include "qemu/timer.h"
#include "qapi/error.h"
#include "hw/pci/pci_device.h"
#include "hw/core/qdev-properties.h"
#include "ui/console.h"
#include "ui/surface.h"
#include "qom/object.h"
#include <dlfcn.h>

#define TYPE_VOODOO "voodoo"
OBJECT_DECLARE_SIMPLE_TYPE(VoodooState, VOODOO)
#define VEN 0xE2000000u
#define CFG (1u << 31 | 10 << 11)

struct VoodooState {
    PCIDevice pdev;
    MemoryRegion geh;
    QemuConsole *con;
    QEMUTimer *klok;
    char *lib, *logboek;
    FILE *log;
    void *m; uint32_t regels, vorig; uint64_t zelfde;
    uint32_t (*bus)(void *, int, int, uint32_t, unsigned, uint32_t);
    void (*loop)(void *, int);
    void (*stand)(void *, int *);
    void (*lijn)(void *, int, uint16_t *);
    uint64_t (*tel)(void *);
};

static void noteer(VoodooState *s, char soort, uint32_t a, uint32_t x)
{
    uint32_t sl = a ^ x << 7 ^ (uint32_t)soort << 24;
    if (!s->log || !s->regels) { return; }
    if (sl == s->vorig) { s->zelfde++; return; }
    if (s->zelfde) { fprintf(s->log, "   nog %" PRIu64 " keer\n", s->zelfde); }
    s->vorig = sl; s->zelfde = 0; s->regels--;
    fprintf(s->log, "%" PRIu64 " %c %06x %08x\n", s->tel(s->m), soort, a, x); fflush(s->log);
}

static uint64_t geh_r(void *o, hwaddr a, unsigned n)
{
    VoodooState *s = o; unsigned k = a & 3;
    uint32_t x = s->bus(s->m, 0, 0, VEN + (a & ~3u), ((1u << n) - 1) << k & 15, 0);
    noteer(s, 'R', a, x);
    if (a < 4 && x & 0x380) { s->loop(s->m, 400); }        /* wie de status leest van een chip die bezig is, wacht daarop */
    return x >> 8 * k & (n == 4 ? ~0u : (1u << 8 * n) - 1);
}
static void geh_w(void *o, hwaddr a, uint64_t x, unsigned n)
{
    VoodooState *s = o; unsigned k = a & 3;
    noteer(s, "?bw?w"[n], a, x);
    s->bus(s->m, 1, 0, VEN + (a & ~3u), ((1u << n) - 1) << k & 15, (uint32_t)x << 8 * k);
}
/* Glide schrijft texturen met 8 bytes tegelijk (fistp); zonder de 8 hier laat QEMU zulke woorden stil vallen */
static const MemoryRegionOps geh_ops = { .read = geh_r, .write = geh_w, .endianness = DEVICE_LITTLE_ENDIAN,
    .valid = { .min_access_size = 1, .max_access_size = 8, .unaligned = true }, .impl = { .min_access_size = 1, .max_access_size = 4 } };

static uint32_t cfg_r(PCIDevice *p, uint32_t a, int n)
{
    VoodooState *s = VOODOO(p); uint32_t x;
    if (a < 0x40) { return pci_default_read_config(p, a, n); }
    s->bus(s->m, 1, 1, 0xCF8, 15, CFG | (a & 0xFC)); x = s->bus(s->m, 0, 1, 0xCFC, 15, 0) >> 8 * (a & 3);
    noteer(s, 'r', a, x);
    return n == 4 ? x : x & ((1u << 8 * n) - 1);
}
static void cfg_w(PCIDevice *p, uint32_t a, uint32_t x, int n)
{
    VoodooState *s = VOODOO(p);
    if (a < 0x40) { pci_default_write_config(p, a, x, n); return; }
    noteer(s, 'c', a, x);
    s->bus(s->m, 1, 1, 0xCF8, 15, CFG | (a & 0xFC)); s->bus(s->m, 1, 1, 0xCFC, ((1u << n) - 1) << (a & 3), x << 8 * (a & 3));
}

static void beeld(void *o)
{
    VoodooState *s = o; int t[5]; DisplaySurface *d = qemu_console_surface(s->con); static uint16_t r[2048];
    s->stand(s->m, t);
    if (!t[0] || t[1] < 64 || t[2] < 64) { return; }
    if (surface_width(d) != t[1] || surface_height(d) != t[2]) { qemu_console_resize(s->con, t[1], t[2]); d = qemu_console_surface(s->con); }
    for (int y = 0; y < t[2]; y++) {
        uint32_t *u = (uint32_t *)((uint8_t *)surface_data(d) + y * surface_stride(d));
        s->lijn(s->m, y, r);
        for (int x = 0; x < t[1]; x++) { u[x] = (r[x] >> 11) << 19 | (r[x] >> 5 & 63) << 10 | (r[x] & 31) << 3; }
    }
    dpy_gfx_update_full(s->con);
}
static const GraphicHwOps beeld_ops = { .gfx_update = beeld };

static void tik(void *o)
{
    VoodooState *s = o;
    s->loop(s->m, 2000);
    timer_mod(s->klok, qemu_clock_get_ms(QEMU_CLOCK_VIRTUAL) + 10);
}

static void voodoo_realize(PCIDevice *p, Error **errp)
{
    VoodooState *s = VOODOO(p); void *h = s->lib ? dlopen(s->lib, RTLD_NOW) : NULL; void *(*nieuw)(void);
    if (!h) { error_setg(errp, "voodoo: lib= ontbreekt of laadt niet: %s", s->lib ? dlerror() : ""); return; }
    *(void **)&nieuw = dlsym(h, "vdx_nieuw"); *(void **)&s->bus = dlsym(h, "vdx_bus"); *(void **)&s->loop = dlsym(h, "vdx_loop");
    *(void **)&s->stand = dlsym(h, "vdx_stand"); *(void **)&s->lijn = dlsym(h, "vdx_lijn"); *(void **)&s->tel = dlsym(h, "vdx_klok");
    s->m = nieuw();
    s->bus(s->m, 1, 1, 0xCF8, 15, CFG); pci_set_word(p->config + PCI_DEVICE_ID, s->bus(s->m, 0, 1, 0xCFC, 15, 0) >> 16);   /* 1 of 2, zoals de RTL zegt */
    s->bus(s->m, 1, 1, 0xCF8, 15, CFG | 0x10); s->bus(s->m, 1, 1, 0xCFC, 15, VEN);
    s->bus(s->m, 1, 1, 0xCF8, 15, CFG | 4); s->bus(s->m, 1, 1, 0xCFC, 15, 2);
    if (s->logboek) { s->log = fopen(s->logboek, "w"); }
    memory_region_init_io(&s->geh, OBJECT(s), &geh_ops, s, "voodoo", 16 * MiB);
    pci_register_bar(p, 0, PCI_BASE_ADDRESS_MEM_PREFETCH, &s->geh);
    s->con = graphic_console_init(DEVICE(p), 0, &beeld_ops, s);
    s->klok = timer_new_ms(QEMU_CLOCK_VIRTUAL, tik, s); tik(s);
}
static const Property voodoo_props[] = {
    DEFINE_PROP_STRING("lib", VoodooState, lib),
    DEFINE_PROP_STRING("logboek", VoodooState, logboek),        /* klok, soort, adres en woord van elke toegang */
    DEFINE_PROP_UINT32("regels", VoodooState, regels, 3000000),
};
static void voodoo_class_init(ObjectClass *c, const void *data)
{
    DeviceClass *dc = DEVICE_CLASS(c); PCIDeviceClass *k = PCI_DEVICE_CLASS(c);
    k->realize = voodoo_realize; k->config_read = cfg_r; k->config_write = cfg_w;
    k->vendor_id = 0x121A; k->device_id = 2; k->revision = 2; k->class_id = PCI_CLASS_DISPLAY_OTHER;
    device_class_set_props(dc, voodoo_props);
    set_bit(DEVICE_CATEGORY_DISPLAY, dc->categories);
}
static const TypeInfo voodoo_types[] = { {
    .name = TYPE_VOODOO, .parent = TYPE_PCI_DEVICE, .instance_size = sizeof(VoodooState), .class_init = voodoo_class_init,
    .interfaces = (const InterfaceInfo[]) { { INTERFACE_CONVENTIONAL_PCI_DEVICE }, { } },
} };
DEFINE_TYPES(voodoo_types)
