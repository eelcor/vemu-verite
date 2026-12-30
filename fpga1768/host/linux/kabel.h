// kabel.h - JTAG over de FT232H (MPSSE, FTDI AN108), los van het besturingssysteem: usb_uit en usb_in levert de aanroeper (usb_linux.h of tests/test_kabel.c).
// Pennen: ADBUS0 TCK, 1 TDI, 2 TDO, 3 TMS; alle andere pennen blijven ingang. Elke scan begint en eindigt in Run-Test/Idle.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

void usb_uit(const uint8_t *d, size_t n);
void usb_in(uint8_t *d, size_t n);                          // precies n bytes, zonder de statusbytes van FTDI
void usb_dicht(void);

static void stop(const char *t) { fprintf(stderr, "fout: %s\n", t); usb_dicht(); exit(1); }

static uint8_t rij_[1 << 17]; static size_t rij_n;
static void leeg(void) { if (rij_n) usb_uit(rij_, rij_n); rij_n = 0; }
static void zet(uint8_t b) { if (rij_n == sizeof rij_) leeg(); rij_[rij_n++] = b; }

static void tik(int tms, int tdi, int lees) { zet(lees ? 0x6B : 0x4B); zet(0); zet((tms ? 1 : 0) | (tdi ? 0x80 : 0)); }
static void schuif(const uint8_t *d, size_t n, int lees) {  // hele bytes, bit 0 eerst, TMS blijft laag
    while (n) {
        size_t k = n > 65536 ? 65536 : n;
        zet(lees ? 0x39 : 0x19); zet((k - 1) & 255); zet((k - 1) >> 8);
        for (size_t i = 0; i < k; i++) zet(d ? d[i] : 0);
        if (d) d += k;
        n -= k;
    }
}

// Schuift bits (minstens 1) door IR of DR; uit mag NULL zijn. Antwoorden moeten in de 1 KB van de FT232H passen.
static void scan(int ir, const uint8_t *in, size_t bits, uint8_t *uit) {
    size_t heel = (bits - 1) / 8, rest = bits - 8 * heel; uint8_t a[1024];
    if (uit && heel + rest > sizeof a) stop("te veel ineens gelezen");
    tik(1, 0, 0); if (ir) tik(1, 0, 0);
    tik(0, 0, 0); tik(0, 0, 0);
    schuif(in, heel, uit != NULL);
    for (size_t i = 0; i < rest; i++) tik(i == rest - 1, in ? in[heel] >> i & 1 : 0, uit != NULL);
    tik(1, 0, 0); tik(0, 0, 0);
    if (uit) zet(0x87);
    leeg();
    if (!uit) return;
    usb_in(a, heel + rest); memcpy(uit, a, heel); uit[heel] = 0;
    for (size_t i = 0; i < rest; i++) uit[heel] |= (a[heel + i] >> 7) << i;
}
// Leest n bytes (veelvoud van 8) uit DR in één scan. De FT232H krijgt alleen het aantal (0x28: lezen zonder te schrijven; TDI blijft staan) en houdt zelf TCK in
// als zijn buffer vol is. Zo kost een heel beeld één keer heen en weer over USB in plaats van elke 448 bytes.
static void lees_dr(uint8_t *uit, size_t n) {
    uint8_t a[8]; size_t heel = n - 1;
    tik(1, 0, 0); tik(0, 0, 0); tik(0, 0, 0);
    for (size_t i = 0; i < heel;) { size_t k = heel - i > 65536 ? 65536 : heel - i; zet(0x28); zet((k - 1) & 255); zet((k - 1) >> 8); i += k; }
    for (int i = 0; i < 8; i++) tik(i == 7, 0, 1);
    tik(1, 0, 0); tik(0, 0, 0); zet(0x87); leeg();
    usb_in(uit, heel); usb_in(a, 8); uit[heel] = 0;
    for (int i = 0; i < 8; i++) uit[heel] |= (a[i] >> 7) << i;
}
static void rust(size_t n) { schuif(NULL, n / 8, 0); for (n %= 8; n; n--) tik(0, 0, 0); leeg(); }
static void tap_reset(void) { for (int i = 0; i < 5; i++) tik(1, 0, 0); tik(0, 0, 0); leeg(); }

static unsigned ir(unsigned x) { uint8_t in[2] = {x & 255, x >> 8}, uit[2]; scan(1, in, 10, uit); return uit[0] | (uit[1] & 3) << 8; }

// Zet MPSSE klaar en eist dat de Arria 10 van de 1768 het enige apparaat in de keten is.
static void kabel_begin(double mhz) {
    int d = (int)(30 / mhz + 0.999999) - 1; uint8_t a[8], een[8]; if (d < 0) d = 0; if (d > 0xFFFF) d = 0xFFFF;
    zet(0xAA); zet(0x87); leeg(); usb_in(a, 2);             // een onbekende opdracht komt terug als FA: bewijs dat MPSSE draait
    for (int k = 0; a[0] != 0xFA || a[1] != 0xAA; k++) {    // een vorig programma (OpenOCD) kan nog een oud antwoord in de chip hebben achtergelaten
        if (k == 64) stop("de FT232H start zijn MPSSE-modus niet");
        a[0] = a[1]; usb_in(a + 1, 1);
    }
    zet(0x8A); zet(0x97); zet(0x8D); zet(0x85); zet(0x86); zet(d & 255); zet(d >> 8); zet(0x80); zet(0x08); zet(0x0B);
    tap_reset(); memset(een, 255, 8); scan(0, een, 64, a);
    if (memcmp(a, "\xdd\x60\xe0\x02\xff\xff\xff\xff", 8)) {
        fprintf(stderr, "keten: %02x%02x%02x%02x %02x%02x%02x%02x\n", a[3], a[2], a[1], a[0], a[7], a[6], a[5], a[4]);
        stop("verwachtte alleen IDCODE 0x02E060DD in de keten");
    }
    fprintf(stderr, "Arria 10 gevonden, TCK %.1f MHz\n", 30.0 / (d + 1));
}

// Laadt een .rbf in het SRAM van de FPGA; zelfde volgorde en wachttijden als Configurator.swift. Weg zodra de spanning eraf gaat.
static void laad(const uint8_t *d, size_t n, void (*wacht_ms)(int)) {
    unsigned v[5];
    tap_reset(); v[0] = ir(0x002); rust(25000); wacht_ms(100);
    tik(1, 0, 0); tik(0, 0, 0); tik(0, 0, 0);
    for (size_t i = 0, m = n - 1; i < m;) {
        size_t k = m - i > 65536 ? 65536 : m - i; schuif(d + i, k, 0); leeg(); i += k;
        if (i / (m / 10 + 1) != (i - k) / (m / 10 + 1)) fprintf(stderr, "%zu%%\n", i * 100 / m);
    }
    for (int i = 0; i < 8; i++) tik(i == 7, d[n - 1] >> i & 1, 0);
    tik(1, 0, 0); tik(0, 0, 0); leeg();
    v[1] = ir(0x004); rust(128); v[2] = ir(0x003); rust(100000); rust(512); v[3] = ir(0x3FF); rust(25000);
    fprintf(stderr, "geladen: %zu bytes; IR gaf %03x %03x %03x %03x\n", n, v[0], v[1], v[2], v[3]);
}

// ------------------------------------------------------------ de brug in het ontwerp (fpga1768/jtag_brug.sv)
static unsigned ir_nu;
static void brug_ir(unsigned x) { if (ir_nu != x) { ir(x); ir_nu = x; } }
static void brug_op(uint64_t n, uint64_t arg) {
    uint8_t b[8]; uint64_t v = n << 32 | arg;
    for (int i = 0; i < 8; i++) b[i] = v >> 8 * i;
    brug_ir(0x00E); scan(0, b, 64, NULL); rust(8);
}
static uint64_t brug_st(uint64_t n) {
    uint8_t b[8]; uint64_t v = 0; brug_op(6, n); scan(0, NULL, 64, b);
    for (int i = 0; i < 8; i++) v |= (uint64_t)b[i] << 8 * i;
    return v;
}
static void brug_begin(void) { ir_nu = 0; uint64_t naam = brug_st(0);
    if (naam != 0x5652543131373638ull && naam != 0x4444524D4554454Eull && naam != 0x5452495431373638ull) stop("er staat geen ontwerp met onze brug op de kaart (verite_1768, meting_1768 of trit_1768)");
    fprintf(stderr, "brug gevonden\n"); }

static void haal_blok(uint64_t a, uint8_t *b, size_t n) { if (n) { brug_op(1, a); brug_ir(0x00C); lees_dr(b, (n + 7) & ~(size_t)7); } }

static void neem(FILE *f, uint8_t *d, size_t n) { if (fread(d, 1, n, f) != n) stop("invoer te kort"); }
static void brug_stroom(FILE *f, size_t n) {
    static uint8_t b[65536]; brug_ir(0x00C); tik(1, 0, 0); tik(0, 0, 0); tik(0, 0, 0);
    while (n) {
        size_t k = n > sizeof b ? sizeof b : n; neem(f, b, k); n -= k;
        if (n) schuif(b, k, 0); else { schuif(b, k - 1, 0); for (int i = 0; i < 8; i++) tik(i == 7, b[k - 1] >> i & 1, 0); }
        leeg();
    }
    tik(1, 0, 0); tik(0, 0, 0); rust(8);
}

// Beelden achter elkaar, zonder op de host te wachten.
// Per beeld 4 bytes lengte (big-endian) en de gegevens. Tussendoor mogen er regels `op N ARG` komen (toetsen); `stop` of het einde van de invoer
// beëindigt de stroom met lengte FFFFFFFF.
// Met bron FFFFFFFF (het beeld van de pc) wacht hij tot de pc een ander beeld laat zien, hoogstens 100 vragen lang.
static int (*er_is_invoer)(void);
static int tussendoor(FILE *in) {                           // 0 = stoppen
    char r[100]; unsigned long long n, a;
    while (er_is_invoer()) {
        if (!fgets(r, sizeof r, in) || !strcmp(r, "stop\n")) return 0;
        if (sscanf(r, "op %llu %llx", &n, &a) != 2) stop("onbekende opdracht tijdens de stroom");
        brug_op(n, a & 0xFFFFFFFF);
    }
    return 1;
}
static void beelden(FILE *in, FILE *uit, uint64_t bron, uint64_t doel, uint64_t vorm) {
    static uint8_t b[0x40000]; int k = 0, door = 1; uint64_t gezien = 0;
    brug_op(8, bron); brug_op(9, doel); brug_op(10, vorm);
    while (door) {
        uint64_t v; do v = brug_st(4); while (v & 1);
        size_t lengte = v >> 32; uint64_t van = doel + (k & 1) * 0x40000;
        if (v & 2 || lengte > sizeof b - 8) stop("het gecomprimeerde beeld is te groot");
        door = tussendoor(in);
        haal_blok(van, b, lengte);
        for (int i = 24; i >= 0; i -= 8) putc(lengte >> i & 255, uit);
        if (fwrite(b, 1, lengte, uit) != lengte || fflush(uit)) return;       // de host is weg
        for (int i = 0; door && bron == 0xFFFFFFFF && i < 100; i++) {
            v = brug_st(6) >> 32; if (v != gezien) { gezien = v; break; }
            door = tussendoor(in);
        }
        k++; if (door) { brug_op(9, doel + (k & 1) * 0x40000); brug_op(10, vorm); }
    }
    for (int i = 0; i < 4; i++) putc(255, uit);
}

// Eén beeld van de DOS-pc: 8 bytes kop {lengte, breed, hoog} en de gegevens. Eerst altijd status 9 (8 bytes), dan bij hoogte 0 het tekstscherm (status 8 en
// 4000 bytes uit het geheugen), en anders het gecomprimeerde VGA-beeld. Is er niets veranderd sinds de vorige keer, dan blijft het bij status 9.
static void zet64(uint8_t *b, uint64_t v) { for (int i = 0; i < 8; i++) b[i] = v >> (56 - 8 * i); }
// Terwijl het ene beeld over de kabel gaat, pakt de encoder het volgende al in, in het andere van twee stukken van 256 KB.
// Status 11 telt beeldtijden. Bij de VGA verandert dat nummer alleen met een nieuw beeld, maar bij de Vérité (bit 48) loopt het altijd door, 60 keer per seconde.
// Daar telt dus of het beeldadres (status 6) veranderd is; staat dat stil, dan toch na 12 beeldtijden, voor programma's die in het zichtbare beeld tekenen.
static struct { int gezien, loopt, stuk; uint32_t adres; } sch = {-1, 0, 0, 0};
static int nieuw(uint64_t *v) {
    *v = brug_st(11); int nr = *v >> 40 & 255; if (nr == sch.gezien) return 0;
    if (!(*v >> 48 & 1)) return 1;
    uint32_t a = brug_st(6) >> 32; if (a == sch.adres && sch.gezien >= 0 && ((nr - sch.gezien) & 255) < 12) return 0;
    sch.adres = a; return 1;
}
static void pak_in(uint64_t v, uint64_t doel) { sch.gezien = v >> 40 & 255; sch.stuk ^= 1; brug_op(9, doel + sch.stuk * 0x40000); brug_op(10, 0); sch.loopt = 1; }
static int is_beeld(uint64_t v) { return !(v >> 32 & 1) && v & 0x7FF; }
// Geluid van de DOS-pc (macro GELUID): status 15 = {regels tot nu toe, tot waar er iets te horen is}. Een regel is 64 bytes, 16 paren van 16 bits op 44100 Hz;
// regel k staat op 8FF00000 + 64 * (k mod 4096), dus de ring houdt anderhalve seconde vast. Stuurt {aantal, nummer van de eerste} en de regels; stilte niet.
// De ontvanger ziet aan het nummer waar een stuk hoort. Wie te lang wegblijft, krijgt alleen het laatste.
static struct { uint32_t gezien; int begonnen; } gel;
static void geluid(FILE *uit) {
    static uint8_t b[8 + 64 * 2048]; uint64_t v = brug_st(15); uint32_t n = v >> 32, luid = v, van = gel.gezien, k = 0;
    if (!gel.begonnen || van > n || n - van > 3000) { van = !gel.begonnen || n < 256 ? n : n - 256; gel.begonnen = 1; }       // begin, pc opnieuw aangezet, of te laat
    if (luid > van && luid <= n) k = luid - van > 2048 ? 2048 : luid - van;
    zet64(b, (uint64_t)k << 32 | van);
    for (uint32_t i = 0; i < k;) { uint32_t p = (van + i) & 4095, m = k - i > 4096 - p ? 4096 - p : k - i; haal_blok(0x8FF00000u + 64 * p, b + 8 + 64 * i, 64 * m); i += m; }
    gel.gezien = k ? van + k : n; fwrite(b, 1, 8 + 64 * k, uit);
}
static void scherm(FILE *uit, uint64_t doel, int altijd) {
    static uint8_t b[0x40000 + 32]; uint64_t v = 0; size_t n = 16; unsigned breed = 0, hoog = 0; int zien = 1;
    if (!sch.loopt) {
        zien = 0; for (int i = 0; i < 12 && !zien; i++) zien = nieuw(&v) || altijd;
        if (zien && is_beeld(v)) pak_in(v, doel);
        else if (zien) sch.gezien = v >> 40 & 255;
    }
    if (sch.loopt) {
        uint64_t van = doel + sch.stuk * 0x40000, w; do v = brug_st(4); while (v & 1);
        size_t m = v >> 32; sch.loopt = 0;
        if (v & 2 || m > 0x40000) stop("het gecomprimeerde beeld is te groot");
        breed = v >> 13 & 0x7FF; hoog = v >> 2 & 0x7FF; n = 16 + m;
        for (size_t i = 0; i < m; i += 8192) {                // tussen de stukken kijken of er al een volgend beeld is
            if (!sch.loopt && nieuw(&w) && is_beeld(w)) pak_in(w, doel);
            haal_blok(van + i, b + 16 + i, m - i > 8192 ? 8192 : m - i);
        }
    } else if (zien && v >> 32 & 1) { uint64_t s = brug_st(8); zet64(b + 16, s); haal_blok(0x800B8000u + 2 * (s >> 48 & 0x3FFF), b + 24, 4000); n = 4024; }
    zet64(b, (uint64_t)(n - 8) << 32 | breed << 16 | hoog); zet64(b + 8, brug_st(9)); fwrite(b, 1, n, uit);
}

// Zelfde opdrachten als Sources/vrtjtag/main.swift: op, st, w, f, r en s; en alleen hier: b BRON DOEL VORM (zie beelden()) en v DOEL VLAGGEN (zie scherm();
// bit 0: ook sturen als er niets veranderd is, bit 1: met het geluid erachter).
static void bedien(FILE *in, FILE *uit) {
    char r[100], c; unsigned long long a, n, v3;
    while (fgets(r, sizeof r, in)) {
        if (sscanf(r, "op %llu %llx", &n, &a) == 2) brug_op(n, a & 0xFFFFFFFF);
        else if (sscanf(r, "st %llu", &n) == 1) { uint64_t v = brug_st(n); for (int i = 56; i >= 0; i -= 8) putc(v >> i & 255, uit); }
        else if (sscanf(r, "%c %llx %llu", &c, &a, &n) == 3 && (c == 'w' || c == 'r') && n && n % 8 == 0) {
            if (c == 'w') { brug_op(2, a); brug_stroom(in, n); }
            else while (n) {
                static uint8_t b[1 << 16]; size_t k = n > sizeof b ? sizeof b : n; haal_blok(a, b, k); fwrite(b, 1, k, uit); a += k; n -= k;
            }
        }
        else if (sscanf(r, "f %llu", &n) == 1 && n && n % 8 == 0) { brug_op(4, 0); brug_stroom(in, n); }
        else if (sscanf(r, "b %llx %llx %llx", &a, &n, &v3) == 3) beelden(in, uit, a, n, v3);
        else if (sscanf(r, "v %llx %llu", &a, &n) == 2) { scherm(uit, a, n & 1); if (n & 2) geluid(uit); }
        else if (!strcmp(r, "s\n")) putc(1, uit);
        else stop("onbekende opdracht");
        fflush(uit);
    }
}
