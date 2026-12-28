// test_kabel.c - toetst fpga1768/host/linux/kabel.h tegen een nagemaakte FT232H met een Arria 10 en de JTAG-brug. Zonder kaart en zonder kabel.
#include "../fpga1768/host/linux/kabel.h"
#include <assert.h>
enum { TLR, RTI, SDR, CDR, SHD, E1D, PDR, E2D, UDR, SIR, CIR, SHI, E1I, PIR, E2I, UIR };
static const int volg[16][2] = {{RTI,TLR},{RTI,SDR},{CDR,SIR},{SHD,E1D},{SHD,E1D},{PDR,UDR},{PDR,E2D},{SHD,UDR},{RTI,SDR},{CIR,TLR},{SHI,E1I},{SHI,E1I},{PIR,UIR},{PIR,E2I},{SHI,UIR},{RTI,SDR}};
static int tap = TLR, tms_pen = 1; static unsigned irr = 6, irs; static uint64_t sr, keus, naam = 0x5652543131373638ull, bits; static uint32_t idc = 0x02E060DD;
static uint8_t mem[1 << 20], fifo[4096], cfg[400000], ant[1 << 17]; static size_t fifo_n, ant_n, ant_p, cfg_n; static uint32_t la, sa; static int naar_fifo, geladen, stappen, rustig[4];

static uint32_t e_bron, e_doel, toets; static int e_n, vraag, z_n, z_begin = -1; static size_t e_lengte;
static uint64_t s11, s15; static int vga, s11_n, bnr, adres3;                      // status 11 en de encoder zoals bij de DOS-pc
static int invoer(void) { return ++vraag % 12 == 0; }    // pas bij elke twaalfde vraag een regel
static int klok(int tms, int tdi) {
    int uit = tap == SHI ? irs & 1 : tap == SHD ? (irr == 0x00C ? mem[(la + bits / 8) % sizeof mem] >> bits % 8 & 1 : (int)(sr & 1)) : 1;
    if (tap == CIR) irs = 0x155;
    if (tap == SHI) irs = irs >> 1 | tdi << 9;
    if (tap == UIR) { irr = irs; if (irr == 2) { stappen = 1; cfg_n = 0; } else if (irr == 4 && stappen == 1) stappen = 2; else if (irr == 3 && stappen == 2) stappen = 3; }
    if (tap == RTI && stappen) rustig[stappen]++;
    if (tap == CDR) { bits = 0; sr = irr == 0x00E ? (keus == 4 ? (uint64_t)e_lengte << 32 | (vga ? 320 << 13 | 200 << 2 : 0) | (++e_n % 5 != 0) : keus == 11 ? (vga == 3 ? (uint64_t)(++s11_n / 2 & 255) << 40 | 1ull << 48 | 320 << 16 | 200 : vga == 2 ? (uint64_t)(++s11_n / 3 & 255) << 40 | 320 << 16 | 200 : s11) : keus == 15 ? s15 : keus == 8 ? 0x0050000000001234ull : keus == 6 && vga == 3 ? (uint64_t)adres3 << 32 : keus == 6 ? (uint64_t)(1 + z_n++ / 7) << 32 : keus ? keus * 0x0101010101010101ull : naam) : idc | 0xFFFFFFFF00000000ull; }
    if (tap == SHD) {
        if (irr == 0x00C) { uint8_t *p = naar_fifo ? &fifo[(fifo_n + bits / 8) % sizeof fifo] : &mem[(sa + bits / 8) % sizeof mem];
            if (sa != 0xFFFFFFFF) *p = (*p & ~(1 << bits % 8)) | tdi << bits % 8; }
        else if (irr == 2) { size_t k = bits / 8; assert(k < sizeof cfg); cfg[k] = (cfg[k] & ~(1 << bits % 8)) | tdi << bits % 8; cfg_n = bits + 1; }
        else sr = sr >> 1 | (uint64_t)tdi << 63;
        bits++;
    }
    if (tap == UDR) {
        if (irr == 0x00E) { assert(bits == 64); uint32_t arg = sr; int op = sr >> 32 & 255; sa = 0xFFFFFFFF;
            if (op == 1) la = arg;
            if (op == 2) { sa = arg; naar_fifo = 0; }
            if (op == 4) { sa = 0; naar_fifo = 1; }
            if (op == 8) e_bron = arg;
            if (op == 9) e_doel = arg;
            if (op == 10 && vga >= 2) { bnr++; e_lengte = 20001 + 8 * bnr; memset(mem + e_doel % sizeof mem, bnr, e_lengte); }
            else if (op == 10 && vga) { assert(arg == 0); e_lengte = 1001; memset(mem + e_doel, 0x77, e_lengte); }
            else if (op == 10) { static int nr; assert(nr < 2 || z_n / 7 != z_begin); z_begin = z_n / 7; assert(        /* elk beeld na het eerste is een nieuw beeld van de pc */
                arg == 0x2800f14 && e_bron == 0xFFFFFFF8 + 7); e_lengte = 900 + 37 * nr; memset(mem + e_doel, 0x40 + nr, e_lengte); nr++; }
            if (op == 12) toets = toets << 8 | arg;
            if (op == 6) keus = arg; }
        if (irr == 0x00C) { assert(bits % 64 == 0); if (naar_fifo && sa != 0xFFFFFFFF) fifo_n += bits / 8; }
    }
    tap = volg[tap][tms]; if (tap == TLR) irr = 6;
    return uit;
}
static uint8_t w[1 << 18]; static size_t wn;
void usb_uit(const uint8_t *d, size_t n) {                  // opdrachten mogen over de aanroepen heen lopen, zoals op de echte kabel
    assert(wn + n <= sizeof w); memcpy(w + wn, d, n); wn += n; size_t i = 0;
    for (;;) {
        size_t over = wn - i, k; if (!over) break;
        uint8_t o = w[i];
        if (o == 0x19 || o == 0x39) {
            if (over < 3 || over < 3 + (k = (w[i + 1] | w[i + 2] << 8) + 1)) break;
            assert(!tms_pen);
            for (size_t j = 0; j < k; j++) { int v = 0; for (int b = 0; b < 8; b++) v |= klok(0, w[i + 3 + j] >> b & 1) << b; if (o == 0x39) ant[ant_n++] = v; }
            i += 3 + k;
        } else if (o == 0x28) {                             // alleen lezen; TDI blijft staan
            if (over < 3) break;
            assert(!tms_pen); k = (w[i + 1] | w[i + 2] << 8) + 1;
            for (size_t j = 0; j < k; j++) { int v = 0; for (int b = 0; b < 8; b++) v |= klok(0, 0) << b; assert(ant_n < sizeof ant); ant[ant_n++] = v; }
            i += 3;
        } else if (o == 0x4B || o == 0x6B) {
            if (over < 3) break;
            assert(w[i + 1] == 0); int v = klok(tms_pen = w[i + 2] & 1, w[i + 2] >> 7); if (o == 0x6B) ant[ant_n++] = v << 7; i += 3;
        } else if (o == 0x86 || o == 0x80) { if (over < 3) break; if (o == 0x80) assert(w[i + 1] == 8 && w[i + 2] == 0x0B); i += 3; }
        else if (o == 0xAA) { ant[ant_n++] = 0xFA; ant[ant_n++] = 0xAA; i++; }
        else { assert(o == 0x87 || o == 0x8A || o == 0x97 || o == 0x8D || o == 0x85); i++; }
        
    }
    memmove(w, w + i, wn -= i);
}
void usb_in(uint8_t *d, size_t n) { assert(ant_n - ant_p >= n); memcpy(d, ant + ant_p, n); ant_p += n; if (ant_p == ant_n) ant_p = ant_n = 0; }
void usb_dicht(void) {}
static void niets(int ms) { assert(ms == 100); geladen++; }

int main(int n, char **a) {
    static uint8_t d[300001], in[90000], uit[90000];
    if (n > 1) { if (*a[1] == 'i') idc = 0x02E660DD; else naam = 1; kabel_begin(10); brug_begin(); return 0; }     // moet stoppen met een fout
    ant[ant_n++] = 0xFF; ant[ant_n++] = 0xFA;              // oude bytes van een vorig programma
    srand(1); for (size_t i = 0; i < sizeof d; i++) d[i] = rand() >> 7;
    kabel_begin(10); laad(d, sizeof d, niets);
    assert(geladen == 1 && stappen == 3 && cfg_n == 8 * sizeof d && !memcmp(cfg, d, sizeof d) && irr == 0x3FF && rustig[1] >= 25000 && rustig[2] >= 128 && rustig[3] >= 100512);
    puts("laden: 300001 bytes gelijk en volgorde goed");
    brug_begin(); FILE *f = tmpfile(), *g = tmpfile();
    fprintf(f, "w 1238 70000\n"); fwrite(d, 1, 70000, f); fprintf(f, "f 24\n"); fwrite(d + 100, 1, 24, f); fprintf(f, "st 5\ns\nr 1238 70000\nop 1 40\nst 0\n"); rewind(f);
    mem[0x1237] = 0xA5; mem[0x1238 + 70000] = 0x5A; bedien(f, g); rewind(g); size_t k = fread(uit, 1, sizeof uit, g); (void)in;
    assert(k == 8 + 1 + 70000 + 8); for (int i = 0; i < 8; i++) assert(uit[i] == 5);
    assert(uit[8] == 1 && !memcmp(uit + 9, d, 70000) && !memcmp(uit + 70009, "VRT11768", 8));
    assert(!memcmp(mem + 0x1238, d, 70000) && mem[0x1237] == 0xA5 && mem[0x1238 + 70000] == 0x5A && fifo_n == 24 && !memcmp(fifo, d + 100, 24));
    f = tmpfile(); g = tmpfile(); er_is_invoer = invoer; fprintf(f, "b ffffffff 20000 2800f14\nop 12 e0\nop 12 4d\nstop\nst 5\n"); rewind(f); bedien(f, g); rewind(g);
    int beeld = 0; uint32_t l;
    for (;; beeld++) {
        l = 0; for (int i = 0; i < 4; i++) l = l << 8 | getc(g);
        if (l == 0xFFFFFFFF) break;
        assert(l == 900u + 37 * beeld && fread(uit, 1, l, g) == l); for (size_t i = 0; i < l; i++) assert(uit[i] == 0x40 + beeld);
    }
    assert(beeld >= 3 && toets == 0xE04D && fread(uit, 1, 9, g) == 8 && uit[0] == 5); puts("beeldstroom: beelden in volgorde en heel, toetsen ertussen, netjes gestopt");
    // de DOS-pc: tekst, niets nieuws, een VGA-beeld, en nog eens hetzelfde met `altijd`
    vga = 1; f = tmpfile(); g = tmpfile(); s11 = 5ull << 40 | 1ull << 32; memset(mem + (0x800B80A0u % sizeof mem), 0x31, 4000); fprintf(f, "v 30000 0\nv 30000 0\n"); rewind(f); bedien(f, g);
    s11 = 6ull << 40 | 320 << 16 | 200; f = tmpfile(); fprintf(f, "v 30000 0\nv 30000 1\n"); rewind(f); bedien(f, g); rewind(g); k = fread(uit, 1, sizeof uit, g);
    static const uint8_t k1[16] = {0, 0, 0x0F, 0xB0, 0, 0, 0, 0, 9, 9, 9, 9, 9, 9, 9, 9}, k2[8] = {0, 0, 0, 8}, k3[8] = {0, 0, 0x03, 0xF1, 1, 64, 0, 200};
    assert(k == 4024 + 16 + 2 * 1017 && !memcmp(uit, k1, 16) && uit[17] == 0x50 && uit[24] == 0x31 && uit[4023] == 0x31 && !memcmp(uit + 4024, k2, 8));
    for (int i = 0; i < 2; i++) { uint8_t *p = uit + 4040 + 1017 * i; assert(!memcmp(p, k3, 8) && p[8] == 9 && p[16] == 0x77 && p[1016] == 0x77); }
    // steeds nieuwe beelden: het volgende wordt ingepakt terwijl het vorige verstuurd wordt, en mag het niet overschrijven
    vga = 2; f = tmpfile(); g = tmpfile(); for (int i = 0; i < 9; i++) fprintf(f, "v 30000 0\n"); rewind(f); bedien(f, g); rewind(g);
    for (int i = 1; i <= 9; i++) {
        l = 20001 + 8 * i; assert(fread(uit, 1, 16 + l, g) == 16 + l && (uint32_t)(uit[1] << 16 | uit[2] << 8 | uit[3]) == l + 8); for (size_t j = 0; j < l; j++) assert(uit[16 + j] == i);
    }
    assert(fgetc(g) == EOF && bnr >= 9);
    // de Vérité: het nummer loopt door, maar zonder ander beeldadres komt er hoogstens eens per 12 beeldtijden een beeld
    vga = 3; bnr = 0; s11_n = 0; f = tmpfile(); g = tmpfile(); for (int i = 0; i < 40; i++) fprintf(f, "v 30000 0\n"); rewind(f); bedien(f, g);
    assert(bnr >= 2 && bnr <= s11_n / 24 + 2); int stil3 = bnr;
    for (int i = 0; i < 5; i++) { adres3 += 4096; f = tmpfile(); fprintf(f, "v 30000 0\n"); rewind(f); bedien(f, g); }
    assert(bnr >= stil3 + 5);
    // geluid erachter: eerst alleen de stand, dan nieuwe regels over de rand van de ring, dan stilte, dan te laat, dan een pc die opnieuw begint
    vga = 1; s11 = sch.gezien * (1ull << 40) | 1ull << 32; uint8_t *ring = mem + 0x8FF00000u % sizeof mem; for (int i = 0; i < 4096; i++) memset(ring + 64 * i, i % 251, 64);
    static const uint32_t gt[][4] = {{4090, 4090, 0, 4090}, {4100, 4098, 8, 4090}, {4200, 4098, 0, 4098}, {4210, 4210, 10, 4200}, {9000, 9000, 256, 8744}, {12, 12, 0, 12}, {14, 14, 2, 12}};
    for (int i = 0; i < 7; i++) {
        s15 = (uint64_t)gt[i][0] << 32 | gt[i][1]; f = tmpfile(); g = tmpfile(); fprintf(f, "v 30000 2\n"); rewind(f); bedien(f, g); rewind(g); k = fread(uit, 1, sizeof uit, g);
        assert(k == 16 + 8 + 64 * gt[i][2] && uit[3] == 8 && (uint32_t)(uit[18] << 8 | uit[19]) == gt[i][2] && (uint32_t)(uit[22] << 8 | uit[23]) == gt[i][3]);
        for (uint32_t j = 0; j < 64 * gt[i][2]; j++) assert(uit[24 + j] == (gt[i][3] + j / 64) % 4096 % 251);
    }
    puts("geluid: regels in volgorde over de rand van de ring, stilte niet, en na een gat of een nieuw begin weer verder"); puts("DOS-pc: tekst en beelden met hun kop, en niets als er niets veranderd is"); puts("brug: schrijven, lezen, opdrachtrij en status goed"); return 0;
}
