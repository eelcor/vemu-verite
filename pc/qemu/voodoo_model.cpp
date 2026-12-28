// voodoo_model.cpp - de Voodoo-RTL (pc/voodoo_sim.sv, vertaald door Verilator) als bibliotheek voor pc/qemu/voodoo_pci.c. Bouwen: tools/voodoo_qemu.py
// SPDX-License-Identifier: GPL-2.0-or-later
#include "Vvoodoo_sim.h"
#include "verilated.h"
#include <cstdint>
#include <cstring>
#include <vector>
namespace {
constexpr int L = 6;                                         // klokken tot het geheugen antwoordt
struct Model {
    VerilatedContext ctx; Vvoodoo_sim m{&ctx}; std::vector<uint64_t> geh; uint64_t q[L] = {}; bool v[L] = {}; uint64_t klok = 0;
    Model() : geh(1 << 21, 0xF81FF81FF81FF81Full) { m.m_gnt = 1; m.rst = 1; tik(20); m.rst = 0; tik(20); }
    void tik(int n) {
        while (n--) {                                        // clk 100 MHz, v_clk de helft, zoals op het bord
            bool req = m.m_req, we = m.m_we; uint32_t a = m.m_addr >> 3 & (geh.size() - 1); uint64_t d = m.m_wdata; uint8_t be = m.m_be;
            m.clk = 1; m.v_clk = klok++ & 1; m.eval();
            m.m_rv = v[L - 1]; m.m_rdata = q[L - 1];
            for (int i = L - 1; i; i--) { v[i] = v[i - 1]; q[i] = q[i - 1]; }
            v[0] = req && !we; q[0] = geh[a];
            if (req && we) { uint64_t mk = 0; for (int i = 0; i < 8; i++) if (be >> i & 1) mk |= 255ull << 8 * i; geh[a] = (geh[a] & ~mk) | (d & mk); }
            m.clk = 0; m.eval();
        }
    }
    uint32_t bus(bool we, bool io, uint32_t a, unsigned be, uint32_t d) {
        m.b_req = 1; m.b_we = we; m.b_io = io; m.b_adres = a; m.b_be = be; m.b_wd = d;
        for (long n = 0; ; n++) { tik(1); if (m.b_ack) break; if (n > 200000000) { fprintf(stderr, "voodoo: geen antwoord op %08x\n", a); break; } }
        uint32_t r = m.b_rd; m.b_req = 0; tik(1); return r;
    }
};
}
extern "C" {
void *vdx_nieuw(void) { return new Model; }
uint32_t vdx_bus(void *p, int we, int io, uint32_t a, unsigned be, uint32_t d) { return static_cast<Model *>(p)->bus(we, io, a, be, d); }
void vdx_loop(void *p, int n) { static_cast<Model *>(p)->tik(n); }
uint64_t vdx_klok(void *p) { return static_cast<Model *>(p)->klok; }
// stand: aan, breed, hoog, wissels, wachtrij
void vdx_stand(void *p, int *s) { Model *o = static_cast<Model *>(p); s[0] = o->m.aan; s[1] = o->m.breed; s[2] = o->m.hoog; s[3] = o->m.beeld_n; s[4] = o->m.rij_n; }
void vdx_lijn(void *p, int y, uint16_t *u) {
    Model *o = static_cast<Model *>(p); uint32_t a = o->m.zicht + y * o->m.stap_b;
    for (int x = 0; x < o->m.breed; x++, a += 2) u[x] = o->geh[a >> 3 & (o->geh.size() - 1)] >> (48 - 8 * (a & 6));
}
}
