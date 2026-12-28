// Testbank (Verilator) voor een VexiiRiscv-kern met AXI4: geheugen met een vaste vertraging, letters en het einde op 10000000 en 10000004.
// Gebruik: sim programma.elf pak0.pak vertraging "opdrachtregel" [hoogstens zoveel miljoen klokslagen]
// De vertraging geldt voor de eerste acht bytes van een leesopdracht; daarna komt er elke klokslag een. Bouwen: riscv/sim_kern.sh.
#include "VVexiiRiscv.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <vector>
static const uint32_t BASIS = 0x80000000u, MAAT = 0x0C000000u; static std::vector<uint8_t> mem(MAAT); static uint64_t t; static int uit = -1;
static uint64_t lees(uint32_t a) { a &= ~7u; uint64_t w = 0; if (a - BASIS < MAAT) memcpy(&w, &mem[a - BASIS], 8); return w; }
static void schrijf(uint32_t a, uint64_t d, unsigned be) {
    a &= ~7u;
    if (a - BASIS < MAAT) { for (int i = 0; i < 8; i++) if (be >> i & 1) mem[a - BASIS + i] = d >> 8 * i; }
    else if (a == 0x10000000) { if (be & 15) { putchar(d & 255); fflush(stdout); } if (be & 0xF0) uit = d >> 32; }
    else { printf("\nschrijven buiten het geheugen: %08x\n", a); uit = 2; }
}
struct Lezer {                                               // meerdere opdrachten tegelijk open, antwoorden op volgorde
    struct Op { uint32_t a; int n, id; uint64_t klaar; }; std::deque<Op> rij; uint64_t woorden = 0;
    void vraag(uint32_t a, int len, int id, int lat) { rij.push_back({ a, len + 1, id, t + lat }); }
    bool er() { return !rij.empty() && rij.front().klaar <= t; }
    void volgende() { woorden++; rij.front().a = (rij.front().a & ~7u) + 8; if (!--rij.front().n) rij.pop_front(); }
};
struct Schrijver { struct Op { uint32_t a; int id; }; std::deque<Op> rij; std::deque<Op> af; std::deque<std::pair<uint64_t, unsigned>> data; std::deque<bool> eind;
    void werk() { while (!rij.empty() && !data.empty()) { schrijf(rij.front().a, data.front().first, data.front().second); rij.front().a = (rij.front().a & ~7u) + 8; bool l = eind.front(); data.pop_front(); eind.pop_front(); if (l) { af.push_back(rij.front()); rij.pop_front(); } } } };
static void bestand(const char *n, uint32_t a) { FILE *f = fopen(n, "rb"); if (!f) { perror(n); exit(1); } if (!fread(&mem[a - BASIS], 1, MAAT - (a - BASIS), f)) exit(1); fclose(f); }
static void elf(const char *n) {
    std::vector<uint8_t> b(16 << 20); FILE *f = fopen(n, "rb"); if (!f) { perror(n); exit(1); } size_t m = fread(b.data(), 1, b.size(), f); (void)m; fclose(f);
    uint32_t ph; uint16_t k; memcpy(&ph, &b[28], 4); memcpy(&k, &b[44], 2);
    for (int i = 0; i < k; i++) { uint32_t p[8]; memcpy(p, &b[ph + 32 * i], 32); if (p[0] == 1) memcpy(&mem[p[3] - BASIS], &b[p[1]], p[4]); }
}
int main(int argc, char **argv) {
    if (argc < 5) { printf("gebruik: sim elf pak vertraging opdrachtregel [miljoen klokslagen]\n"); return 1; }
    elf(argv[1]); bestand(argv[2], 0x86000000); int lat = atoi(argv[3]); snprintf((char *)&mem[0x85FFFE00 - BASIS], 512, "%s", argv[4]); uint64_t max = (argc > 5 ? atoll(argv[5]) : 2000) * 1000000ull;
    VVexiiRiscv *v = new VVexiiRiscv; Lezer ld, lf, lc; Schrijver sd, sc;
#define D(x) v->LsuL1Axi4Plugin_logic_axi_##x
#define F(x) v->FetchL1Axi4Plugin_logic_axi_##x
#define C(x) v->LsuCachelessAxi4Plugin_logic_axi_##x
    uint64_t stap = getenv("STAP") ? atoll(getenv("STAP")) * 1000000ull : 0; uint32_t pc = 0;                  // STAP=N: elke N miljoen klokslagen een regel
    v->reset = 1; D(aw_ready) = D(w_ready) = D(ar_ready) = F(ar_ready) = C(aw_ready) = C(w_ready) = C(ar_ready) = 1;
    for (t = 0; t < max && uit < 0; t++) {
        if (t == 20) v->reset = 0;
        v->clk = 0; D(r_valid) = ld.er(); if (ld.er()) { D(r_payload_data) = lees(ld.rij.front().a); D(r_payload_id) = ld.rij.front().id; D(r_payload_last) = ld.rij.front().n == 1; }
        F(r_valid) = lf.er(); if (lf.er()) { F(r_payload_data) = lees(lf.rij.front().a); F(r_payload_last) = lf.rij.front().n == 1; }
        C(r_valid) = lc.er(); if (lc.er()) { C(r_payload_data) = lees(lc.rij.front().a); C(r_payload_last) = 1; }
        D(b_valid) = !sd.af.empty(); if (!sd.af.empty()) D(b_payload_id) = sd.af.front().id;
        C(b_valid) = !sc.af.empty();
        v->eval();
        bool dr = D(r_valid) && D(r_ready), fr = F(r_valid) && F(r_ready), cr = C(r_valid) && C(r_ready), db = D(b_valid) && D(b_ready), cb = C(b_valid) && C(b_ready), nr = !v->reset;
        if (nr && D(aw_valid)) sd.rij.push_back({ D(aw_payload_addr), D(aw_payload_id) });
        if (nr && D(w_valid)) { sd.data.push_back({ D(w_payload_data), D(w_payload_strb) }); sd.eind.push_back(D(w_payload_last)); }
        if (nr && C(aw_valid)) sc.rij.push_back({ C(aw_payload_addr), 0 });
        if (nr && C(w_valid)) { sc.data.push_back({ C(w_payload_data), C(w_payload_strb) }); sc.eind.push_back(1); }
        if (dr) ld.volgende(); if (fr) lf.volgende(); if (cr) lc.volgende(); if (db) sd.af.pop_front(); if (cb) sc.af.pop_front();
        sd.werk(); sc.werk();                                 // eerst schrijven, dan nieuwe leesopdrachten aannemen
        if (nr && D(ar_valid)) ld.vraag(D(ar_payload_addr), D(ar_payload_len), D(ar_payload_id), lat);
        if (nr && F(ar_valid)) pc = F(ar_payload_addr), lf.vraag(F(ar_payload_addr), F(ar_payload_len), 0, lat);
        if (nr && C(ar_valid)) lc.vraag(C(ar_payload_addr), 0, 0, lat);
        v->clk = 1; v->eval();
        if (stap && t % stap == 0) fprintf(stderr, "[%llu miljoen: laatst opgehaalde regel %08x, %.1f MB gelezen, wachtend %zu %zu %zu, schrijven %zu %zu, los %zu %zu]\n", (unsigned long long)(t / 1000000), pc, ld.woorden * 8 / 1048576., ld.rij.size(), lf.rij.size(), lc.rij.size(), sd.rij.size(), sd.data.size(), sc.rij.size(), sc.data.size());
    }
    printf("\n%s na %.1f miljoen klokslagen; gelezen: %.1f MB gegevens, %.1f MB instructies\n", uit < 0 ? "niet klaar" : uit ? "FOUT" : "klaar", t / 1e6, ld.woorden * 8 / 1048576., lf.woorden * 8 / 1048576.); return uit < 0 ? 3 : uit;
}
