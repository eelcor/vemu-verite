/* verite.c - RISC-kern, registerbestand, FIFO's en host-I/O van de Vérité V2x00.
 * Bronnen en aannames: zie SPEC_NOTES.md. Markeringen [A] = aanname, [S] = uit de spec.
 */
#include "verite.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>

/* ---------------------------------------------------------------- constanten [S] tabel 2.2a */
static const uint32_t K[32] = {
    0x00000000, 0x00000000, 0x00008000, 0x80000000, 0xFF000000, 0x00FF0000, 0x0000FF00, 0x000000FF,
    0xFFFF0000, 0x0000FFFF, 0xFF00FF00, 0x00FF00FF, 0x00000000, 0xFFFFFFFF, 0x00000000, 0x00010000,
    0xFFFFFFFF, 0x00010000, 0x007FFFFF, 0x02000000, 0x00800000, 0x00020000, 0x0000B000, 0x0000B800,
    0x0000C000, 0x0000C800, 0x0000D000, 0x0000D800, 0x0000E000, 0x0000E800, 0x0000F000, 0x0000F800 };
static const char *KN[32] = {
    "zero","zer1","if0_5","msb","b0msk","b1msk","b2msk","b3msk","h0msk","h1msk","b0b2msk","b1b3msk",
    "zer2","minus1","zer3","if1_0","allfs","bit16","fpfrac","bit25","bit23","bit17","b000","b800",
    "c000","c800","d000","d800","e000","e800","f000","f800" };

#define FLAG_FIFOOUTFORCE (1u << 30)       /* [S] bit 30 van Flag */
#define INTR_HALT  (1u << 3)               /* [S] */
#define INTR_IDLE  (1u << 10)              /* [S] */
#define INTR_FIFOLOW (1u << 1)             /* [S] tabel 5.5 */
#define INTR_RISC  (1u << 2)               /* [S] via SignalSys in Flag */
#define INTR_FIFOERR (1u << 4)             /* [S] */
#define FLAG_RW (0xF8u | FLAG_FIFOOUTFORCE) /* [S] tabel 3.2: ICacheOff, Status, FIFOOutForce */
#define DBG_SOFTRESET 0x01
#define DBG_HOLD      0x02
#define DBG_STEP      0x04

static inline uint32_t sext(uint32_t v, int bits) { uint32_t m = 1u << (bits - 1); v &= (bits == 32) ? ~0u : ((1u << bits) - 1); return (v ^ m) - m; }
static inline uint32_t bswap_mode(uint32_t v, int mode) {
    switch (mode & 3) {
    case 1: return (v >> 24) | ((v >> 8) & 0xFF00) | ((v << 8) & 0xFF0000) | (v << 24);  /* B3<->B0, B2<->B1 */
    case 2: return ((v >> 8) & 0x00FF00FF) | ((v << 8) & 0xFF00FF00);                     /* B3<->B2, B1<->B0 */
    case 3: return (v >> 16) | (v << 16);                                                  /* B3<->B1, B2<->B0 */
    default: return v;
    }
}

/* ---------------------------------------------------------------- aanmaken / reset */
vrt_t *vrt_new(uint32_t memsize) {
    vrt_t *v = calloc(1, sizeof *v);
    v->memsize = memsize ? memsize : 4u << 20;
    v->mem = calloc(1, v->memsize);
    memset(v->rom, 0xFF, sizeof v->rom);
    vrt_reset(v, 1);
    return v;
}
void vrt_free(vrt_t *v) { if (v) { free(v->mem); free(v); } }

void vrt_reset(vrt_t *v, int hard) {           /* [S] hoofdstuk 12 */
    v->pc = VRT_RESET_PC; v->npc = VRT_RESET_PC + 4;
    v->fin_head = v->fin_cnt = v->fout_head = v->fout_cnt = 0;
    v->halted = 0; v->held = 1; v->debug = DBG_HOLD;  /* HoldRISC wordt door Reset gezet */
    v->status = VRT_HELD; v->ir_valid = 0; v->fe_busy = 0;
    /* Interne toestand: ook bij SoftReset [S] hoofdstuk 12 */
    v->seg = v->clip = v->timer = v->drawctl = v->riscintr = 0;
    v->flag = 8;                                      /* ICacheOff [S] 3.2 */
    v->scale = v->seed = v->seedidx = 0;
    v->pe_x = v->pe_y = v->pe_u = v->pe_v = v->pe_cnt = v->pe_z = v->pe_f = 0; v->pe_xdir = 1; v->pe_zovf = 0;
    v->pe_udir = v->pe_vdir = 0;
    memset(v->spr, 0, sizeof v->spr); v->spr[24] = 41;   /* YUVContrast [S] 4.15 */
    v->spr[7] = 0xFFFFFFFFu;                          /* [A] PMask: alles schrijven; beginwaarde niet genoemd */
    if (hard) {                                       /* SoftReset raakt de PCI-kant niet; de GPR's blijven dan staan [A] */
        memset(v->gpr, 0, sizeof v->gpr); memset(v->tri, 0, sizeof v->tri);
        v->comm = 0; v->lowwater = 0;
        v->intr = v->intren = 0; v->mode = 0x02;      /* VGA_Mode wordt door Reset gezet */
        v->cycles = v->instret = v->draws = v->tris = v->unimpl = 0;
        memset(v->op_hist, 0, sizeof v->op_hist);
    }
}

/* ---------------------------------------------------------------- Pixel Engine-registers
 * [S] tabel 4 en 4.1-4.7: spr 48-83 zijn bitvelden van SrcMode, SrcMask, Stride, DstMode en PatMode.
 * De bitpositie blijft gelijk; alleen het veld verandert. spr 27 = FGColor zonder alfa. */
static void spr_write(vrt_t *v, unsigned n, uint32_t val) {
    static const struct { uint8_t reg; uint32_t mask; } F[128] = {
        [27] = {19, 0xFFFFFF},
        [48] = {1, 0xF}, [49] = {1, 0x70}, [50] = {1, 0x80}, [51] = {1, 1u << 9}, [52] = {1, 1u << 10}, [53] = {1, 1u << 11},
        [54] = {1, 1u << 12}, [55] = {1, 1u << 13}, [61] = {1, 1u << 14}, [62] = {1, 1u << 15}, [63] = {1, 1u << 16}, [83] = {1, 1u << 17},
        [56] = {2, 0x7FF}, [57] = {2, 0x7FF0000}, [58] = {3, 0x77}, [59] = {3, 0x7700}, [60] = {3, 0x770000},
        [64] = {5, 0xF}, [65] = {5, 0xF0}, [66] = {5, 0xF00}, [67] = {5, 0x7000}, [68] = {5, 1u << 16}, [69] = {5, 1u << 18},
        [70] = {5, 1u << 19}, [71] = {5, 1u << 20}, [72] = {5, 1u << 21}, [73] = {5, 1u << 22}, [74] = {5, 1u << 23},
        [75] = {5, 1u << 24}, [76] = {5, 1u << 25},
        [80] = {12, 0x1F}, [81] = {12, 1u << 16}, [82] = {12, 1u << 17},
    };
    n &= 127;
    if (F[n].mask) v->spr[F[n].reg] = (v->spr[F[n].reg] & ~F[n].mask) | (val & F[n].mask);
    else v->spr[n] = val;
    if (n == 19 || n == 27)                                               /* [S] 2.10: spr FGColor mag A, R, G, B van tri zetten */
        for (int k = (n == 27); k < 4; k++) v->tri[(const uint8_t[]){ 5, 4, 6, 7 }[k]] = (val >> (24 - 8 * k) & 255) << 16;
    if (n == 10) {                                                        /* IPat: woord op een willekeurig byteadres */
        v->spr[8] = 0;
        for (uint32_t k = 0; k < 4; k++) v->spr[8] = v->spr[8] << 8 | (vrt_mem_r(v, val + k, 1) & 255);
    }
    if (n == 8 || n == 10) v->spr[13] = 0;                                /* [S] tabel 4: PatOffset terug naar 0 */
}
/* 16.16 met teken -> 0..255 [S] 2.6 */
static uint32_t sat8(uint32_t r) { int32_t x = (int32_t)r >> 16; return x < 0 ? 0 : x > 255 ? 255 : (uint32_t)x; }
static void pe_set_z(vrt_t *v, uint32_t z) {                              /* 21.11; ZOvf bij het schrijven [S] 4.1 */
    v->pe_z = z; v->pe_zovf = (z & 0xF8000000u) && (v->spr[1] >> 12 & 1);
}
static void pe_set_fg(vrt_t *v, int shift, uint32_t val) {
    v->spr[19] = (v->spr[19] & ~(255u << shift)) | (sat8(val) << shift);
}

/* Uitleesbare toestand [S] tabel 10 (index 128-130 = decodeerstand, zie vrt_io_read) */
static uint32_t pe_state(vrt_t *v, unsigned n) {
    switch (n) {
    case 112: return v->pe_x & 0xFFFF0000u;
    case 113: return v->pe_y & 0xFFFF0000u;
    case 114: return (v->pe_z & 0x07FFF800u) | (v->pe_zovf ? 1u << 27 : 0);
    case 117: return sat8(v->pe_f) << 16;
    case 119: return v->pe_u & 0x07FFFF00u;
    case 121: return v->pe_v & 0x07FFFF00u;
    case 123: return v->pe_udir ? 0x80000000u : 0;
    case 125: return v->pe_vdir ? 0x80000000u : 0;
    case 131: return v->drawctl & 0xFFFF;
    case 132: return (v->pe_x & 0xFFFF0000u) | (v->pe_xdir < 0);
    case 133: return v->pe_cnt << 16;
    default: return n < 40 ? v->spr[n] : 0;
    }
}

/* ---------------------------------------------------------------- geheugen (big-endian) [S] */
static uint8_t *memp(vrt_t *v, uint32_t a, int wr) {
    if (a < 0x01000000u) return (a < v->memsize) ? v->mem + a : NULL;
    if (a >= VRT_ROM_BASE) return wr ? NULL : v->rom + (a - VRT_ROM_BASE);
    return NULL;
}
/* Beeldregisters [S] 5.14: voor de host op 0x80-0x9C, voor de RISC op 0xFFE00400 en verder, om de 32 bytes. */
#define CTL_WISSEL 0x44000u                                       /* FrameDisplayed (14) en FrameSwitched (18): alleen lezen */
static void crtc_w(vrt_t *v, unsigned n, uint32_t x) {
    switch (n) {
    case 1: v->crtc[1] = (v->crtc[1] & CTL_WISSEL) | (x & ~CTL_WISSEL); break;
    case 2: v->crtc_horz = x; break;
    case 3: v->crtc[3] = x; v->crtc[2] = v->crtc_horz; break;
    case 4: v->crtc_fbb = x; break;
    case 5: v->crtc[5] = x; v->crtc[4] = v->crtc_fbb; v->crtc[1] &= v->vblank ? ~0x4000u : ~CTL_WISSEL; break;
    default: v->crtc[n] = x;
    }
}
void vrt_vsync(vrt_t *v, int blank) { v->vblank = blank; v->crtc[1] |= blank ? 0x40000u : 0x4000u; }
/* Kleurentabel [S] tabel 7a: voor de host op 0xB0-0xBF (bytes), voor de RISC op 0xFFE00580 en verder, om de 8 bytes. Rood, groen, blauw na
 * elkaar; daarna schuift de index op. Alleen opslag: het beeld loopt er niet doorheen, en de resolutie (Command Register 0) telt niet mee [A]. */
static void dac_w(vrt_t *v, unsigned n, uint8_t x) {
    v->dac[n] = x;
    if (n == 0) v->dac_w = x * 3; else if (n == 3) v->dac_r = x * 3;
    else if (n == 1) { v->palet[v->dac_w] = x; v->dac_w = (v->dac_w + 1) % 768; }
}
static uint8_t dac_r(vrt_t *v, unsigned n) {
    if (n != 1) return v->dac[n];
    uint8_t x = v->palet[v->dac_r]; v->dac_r = (v->dac_r + 1) % 768; return x;
}
uint32_t vrt_mem_r(vrt_t *v, uint32_t a, int size) {
    if (a >= 0xFFE00580u && a < 0xFFE00600u && size == 4) return dac_r(v, (a - 0xFFE00580u) >> 3);
    if (a >= 0xFFE00400u && a < 0xFFE00500u && size == 4) return v->crtc[(a - 0xFFE00400u) >> 5];
    if (a >= 0xFFE00800u && a < 0xFFE01000u && size == 4) {   /* [S] tabel 10: om de 8 bytes */
        uint32_t x = pe_state(v, (a - 0xFFE00800u) >> 3);
        return x;
    }
    uint32_t r = 0;
    for (int i = 0; i < size; i++) { uint8_t *p = memp(v, a + i, 0); r = (r << 8) | (p ? *p : 0); }
    return r;
}
void vrt_mem_w(vrt_t *v, uint32_t a, uint32_t val, int size) {
    if (v->commit && v->commit_store != 2)
        for (int i = 0; i < size; i++) fprintf(v->commit, "%c %08x %02x\n", "XBVWD"[v->commit_store], a + i, val >> (8 * (size - 1 - i)) & 255);
    if (a >= 0xFFE00800u && a < 0xFFE01000u && size == 4) { spr_write(v, ((a - 0xFFE00800u) >> 3) & 127, val); return; }
    if (a >= 0xFFE00400u && a < 0xFFE00500u && size == 4) { crtc_w(v, (a - 0xFFE00400u) >> 5, val); return; }
    if (a >= 0xFFE00580u && a < 0xFFE00600u && size == 4) { dac_w(v, (a - 0xFFE00580u) >> 3, (uint8_t)val); return; }
    for (int i = size - 1; i >= 0; i--) { uint8_t *p = memp(v, a + i, 1); if (p) *p = (uint8_t)val; val >>= 8; }
}

/* ---------------------------------------------------------------- FIFO's */
static uint32_t fin_pop(vrt_t *v, int pop) {
    uint32_t x = v->fin[v->fin_head];
    if (pop && v->fin_cnt > 0) { v->fin_head = (v->fin_head + 1) % VRT_FIFO_IN; v->fin_cnt--;
        if (VRT_FIFO_IN - v->fin_cnt == v->lowwater + 1) v->intr |= INTR_FIFOLOW; }   /* [S] 5.8 */
    return x;
}
static void fout_push(vrt_t *v, uint32_t x) {
    v->fout[(v->fout_head + v->fout_cnt) % VRT_FIFO_OUT] = x; v->fout_cnt++;
}

/* ---------------------------------------------------------------- registerbestand [S] 2.2 */
static unsigned resolve(vrt_t *v, unsigned idx) {          /* indirecte vensters %64..%127 */
    if ((idx & 0xC0) == 0x40) {
        unsigned s = (idx >> 4) & 3;
        unsigned p = (v->seg >> (4 * s)) & 7;
        return 128 | (p << 4) | (idx & 15);
    }
    return idx;
}
static uint32_t flag_read(vrt_t *v) {                      /* [S] tabel 3.2; PixelBusy is altijd 0: de engines werken direct */
    return v->flag | (v->fout_cnt < VRT_FIFO_OUT_FULL ? 4u : 0) | (uint32_t)(v->comm & 15) << 8
         | (v->spr[28] & 0x30000u) | (v->fin_cnt ? 0x80000000u : 0);
}
static void flag_write(vrt_t *v, uint32_t x) {
    if ((x & 1) && !(v->flag & 1)) v->intr |= INTR_RISC;   /* SignalSys: blijft staan tot de host RISCIntr wist */
    v->flag = (v->flag & 1) | (x & (FLAG_RW | 1));
}
static uint32_t rreg(vrt_t *v, unsigned idx) {
    idx = resolve(v, idx & 255);
    if (idx >= 128) return v->gpr[idx - 128];
    if (idx < 32) return K[idx];
    switch (idx) {
    case 32: return bswap_mode(fin_pop(v, 1), 1);   /* swfifo */
    case 33: return fin_pop(v, 1);                  /* fifo */
    case 34: return v->seed;
    case 35: return v->seg | 0x8888 | v->seedidx << 19;   /* b3,b7,b11,b15 lezen als 1; b31:19 seed-index [S] 3.3, 3.5 */
    case 36: return v->scale;
    case 37:
        return flag_read(v);
    case 38: return v->clip;
    case 39: return (uint32_t)v->timer;
    case 40: return bswap_mode(fin_pop(v, 0), 1);   /* npswfifo */
    case 41: return fin_pop(v, 0);                  /* npfifo */
    case 46: return v->clip & 0x3C;                 /* winclip: de laatste 4 vlaggen in b5:b2 */
    case 47: return v->riscintr | ((v->riscintr & (v->riscintr >> 16) & 0x3F) ? 0x80000000u : 0);   /* [S] 3.6 */
    case 56: return 0xFFFFF000u;
    case 57: return 0xFFFFF800u;
    default: return 0;
    }
}
/* [S] 2.10: met drawctl[3:0] = 0xB werken schrijfacties naar de startwaarden ook de Pixel Engine bij,
 * los van de vraag of de parameter itereert. */
static void tri_shadow(vrt_t *v, unsigned r, uint32_t x) {
    unsigned c = r & 15;
    v->tri[r] = x;
    /* mono (drawctl b14): R, G of B gaat naar alle drie, ook bij de hellingen. [A] R2, G2, B2 vormen een eigen drietal. */
    if ((v->drawctl >> 14 & 1) && (c == 4 || c == 6 || c == 7 || c == 8 || c == 10 || c == 11)) {
        unsigned b = c < 8 ? 4 : 8;
        v->tri[r - c + b] = v->tri[r - c + b + 2] = v->tri[r - c + b + 3] = x;
        if (r == c && b == 4) { pe_set_fg(v, 16, x); pe_set_fg(v, 8, x); pe_set_fg(v, 0, x); }
        return;
    }
    switch (r) {
    case 2: pe_set_z(v, x); break;
    case 4: pe_set_fg(v, 16, x); break;
    case 5: pe_set_fg(v, 24, x); break;
    case 6: pe_set_fg(v, 8, x); break;
    case 7: pe_set_fg(v, 0, x); break;
    case 9: v->pe_f = x; break;
    case 12: v->pe_u = x; break;
    case 13: v->pe_v = x; break;
    }
}
/* Vectorbron. swfifo haalt één woord op: even = met byteswap, oneven = zonder [S] 3.1 */
static void rpair(vrt_t *v, unsigned idx, uint32_t *e, uint32_t *o) {
    if (resolve(v, idx) == 32) { *o = fin_pop(v, 1); *e = bswap_mode(*o, 1); return; }
    *e = rreg(v, idx); *o = rreg(v, idx + 1);
}
static void wreg(vrt_t *v, unsigned idx, uint32_t x) {
    idx = resolve(v, idx & 255);
    if (v->commit) {
        if (idx == 33) fprintf(v->commit, "O %08x\n", x);
        else if (idx >= 128 || idx == 35 || idx == 37 || idx == 39 || idx == 40 || idx == 47) fprintf(v->commit, "R %02x %08x\n", idx, x);
    }
    if (idx >= 128) {
        v->gpr[idx - 128] = x;
        if (idx < 176 && (v->drawctl & 15) == 0xB) tri_shadow(v, idx - 128, x);
        return;
    }
    switch (idx) {
    case 33: fout_push(v, x); break;
    case 35: v->seg = x & 0x7777; break;
    case 37: flag_write(v, x); break;
    case 39: v->timer = x; break;
    case 40: v->drawctl = x; break;                 /* drawctl (alleen schrijven) */
    case 47: v->riscintr = (v->riscintr & 0xFFFF & ~(x & 0x3F)) | (x & 0x3F0000); break;   /* b5:0 wissen met 1, b21:16 aanzetten [S] 3.6 */
    default: break;                                 /* constanten negeren schrijven */
    }
}

/* ---------------------------------------------------------------- hulpfuncties ALU */
static uint32_t f2i(uint32_t bits, int sh) {          /* [S] afronden naar -oneindig, verzadigen */
    float f; memcpy(&f, &bits, 4);
    double x = floor((double)f * ldexp(1.0, sh));
    if (x != x) return 0x80000000u;
    if (x >= 2147483647.0) return 0x7FFFFFFFu;
    if (x <= -2147483648.0) return 0x80000000u;
    return (uint32_t)(int32_t)x;
}
/* D = seed >> (scale - S1); scale = plaats van het hoogste 1-bit + 1; seed = 2^31 / 1,m [S] 2.3b, 3.5.
 * De schaal van seed volgt ook uit de Newton-stap in V2000GL.UC (L_Sorted_*). De ROM heeft een 13-bit index;
 * de inhoud is niet gedocumenteerd [A]: index = 13 bits na het hoogste 1-bit, uitvoer op 16 bits. */
static void seed_op(vrt_t *v, uint32_t a) {
    if (a == 0) { v->scale = 0; v->seedidx = 0; v->seed = 0x7FFFFFFFu; return; }          /* [A] */
    int msb = 31 - __builtin_clz(a);
    v->scale = (uint32_t)msb + 1;
    v->seedidx = (a << (31 - msb) << 1) >> 19;
    v->seed = (uint32_t)(32768.0 * 8192.0 / (8192 + v->seedidx) + 0.5) << 16;
}
static uint32_t seedsr(vrt_t *v, uint32_t a, int sh) {
    seed_op(v, a);
    if (a == 0) return 0x7FFFFFFFu;
    int s = (int)v->scale - sh;                            /* buiten 0..30 is ongeldig [S] */
    return s >= 0 ? v->seed >> (s < 32 ? s : 31) : v->seed << (-s < 32 ? -s : 31);
}
static void clipshift(vrt_t *v, int c) { v->clip = ((v->clip << 1) & 0xFC) | (c ? 4u : 0u); }   /* [S] 2.3a */
static int alu(vrt_t *v, int k, uint32_t a, uint32_t b, uint32_t *d) {   /* k = laagste 4 bits */
    int64_t p = (int64_t)(int32_t)a * (int64_t)(int32_t)b;
    switch (k) {
    case 0x0: *d = a + b; return 1;
    case 0x1: *d = a - b; return 1;
    case 0x2: *d = a & ~b; return 1;
    case 0x3: *d = b - a; return 1;
    case 0x4: *d = a & b; return 1;
    case 0x5: *d = a | b; return 1;
    case 0x6: *d = ~(a | b); return 1;
    case 0x7: *d = a ^ b; return 1;
    case 0x8: *d = (uint32_t)p; return 1;
    case 0x9: *d = (uint32_t)(p >> 8); return 1;
    case 0xA: *d = (uint32_t)(p >> 16); return 1;
    case 0xB: *d = (uint32_t)(p >> 24); return 1;
    case 0xC: *d = (uint32_t)(p >> 32); return 1;
    case 0xD: *d = (uint32_t)(p >> 31); return 1;
    case 0xE: clipshift(v, (int32_t)a > (int32_t)b); return 0;
    case 0xF: *d = f2i(a, (int)(b & 31)); return 1;
    }
    return 0;
}

/* pixelgrootte uit SrcFmt/DstFmt [S] tabel 4.1, 4.5 */
static int pix_bytes(uint32_t fmt) {
    switch (fmt & 15) { case 4: case 5: case 6: case 0xD: return 2;   /* 0xD = 4:2:2, 4 bytes per 2 pixels */ case 0xC: return 4; default: return 1; }
}
/* Fill Engine: a0 bevat de bytes per pixel (1, 2 of 4); zo zet de 2D-microcode het ([S]-afgeleid uit V20002D.UC) */
/* pixel uit een over 32 bits herhaalde kleur [S] tabel 2.11b: de linker pixel staat in de hoogste bits */
static uint32_t rep_pix(uint32_t c, uint32_t addr, int bpp) { return bpp == 4 ? c : c >> (32 - 8 * bpp - 8 * (int)(addr & (uint32_t)(4 - bpp))); }
static int fill_bpp(uint32_t a0) { a0 &= 7; return (a0 == 1 || a0 == 2 || a0 == 4) ? (int)a0 : 1; }
/* pixel schrijven door het schrijfmasker (a1, herhaald over 32 bits) */
static void fill_put(vrt_t *v, uint32_t addr, uint32_t pix, uint32_t wmask, int bpp) {
    uint32_t wm = rep_pix(wmask, addr, bpp);
    if (wmask != 0xFFFFFFFFu) pix = (pix & wm) | (vrt_mem_r(v, addr, bpp) & ~wm);
    if (v->commit)                                             /* V = byte van de Fill Engine; gemaskeerde bytes tellen niet */
        for (int i = 0; i < bpp; i++)
            if (wm >> (8 * (bpp - 1 - i)) & 255) fprintf(v->commit, "V %08x %02x\n", addr + (uint32_t)i, pix >> (8 * (bpp - 1 - i)) & 255);
    int cs = v->commit_store; v->commit_store = 2;
    vrt_mem_w(v, addr, pix, bpp);
    v->commit_store = cs;
    v->pixels++;
}
/* mbltfo/mbltf/cbltf: leest de FIFO naar behoefte, dus een regel mag langer zijn dan de FIFO. 1 = klaar. */
static int fill_fifo_run(vrt_t *v) {
    int color = v->fe_op == 0xEF, bpp = v->fe_bpp, eb = color ? 8 * bpp : 1;
    uint32_t m = bpp == 4 ? 0xFFFFFFFFu : (1u << (8 * bpp)) - 1;
    for (; v->fe_pos < v->fe_end; v->fe_pos++) {
        uint32_t bit = v->fe_pos * (uint32_t)eb % 32;
        if (bit == 0) { if (!v->fin_cnt) return 0; v->fe_word = fin_pop(v, 1); }
        if (v->fe_pos < v->fe_skip) continue;
        uint32_t a = v->fe_addr + (v->fe_pos - v->fe_skip) * (uint32_t)bpp;
        if (color) {
            uint32_t p = v->fe_word >> (32 - eb - (int)bit) & m;
            if (!v->fe_key || p != (v->fe_fg & m)) fill_put(v, a, p, v->fe_wmask, bpp);
        } else if (v->fe_word >> (31 - bit) & 1) fill_put(v, a, rep_pix(v->fe_fg, a, bpp), v->fe_wmask, bpp);
        else if (v->fe_op == 0xE7) fill_put(v, a, rep_pix(v->fe_bg, a, bpp), v->fe_wmask, bpp);
    }
    v->fe_busy = 0;
    return 1;
}

/* ---------------------------------------------------------------- pixel-engine
 * Stride [S] tabel 4.3a: twee velden met elk een (of twee) schuifafstanden. */
static uint32_t stride_terms(uint32_t f0, uint32_t f1) {
    static const uint16_t S0[8] = { 0, 256, 512, 1024, 4, 256 + 512, 512 + 64, 1024 + 128 };
    static const uint16_t S1[8] = { 0, 16, 32, 64, 128, 1024, 2048, 4096 };
    return (uint32_t)S0[f0 & 7] + S1[f1 & 7];
}
static uint32_t pe_dst_stride(vrt_t *v) { return stride_terms(v->spr[3] >> 8, v->spr[3] >> 12); }
static uint32_t pe_src_stride(vrt_t *v) { return stride_terms(v->spr[3], v->spr[3] >> 4); }
static uint32_t pe_z_stride(vrt_t *v)   { return stride_terms(v->spr[3] >> 16, v->spr[3] >> 20); }
/* 8888 ARGB -> pixel; dit = waarde uit de dithermatrix (0 = geen dithering) [S] 4.5, 4.8 */
static uint32_t q8(uint32_t c, uint32_t d, int bits) { c += d; return (c > 255 ? 255 : c) >> (8 - bits); }
static uint32_t pe_pack(uint32_t argb, uint32_t fmt, uint32_t dit) {
    uint32_t a = argb >> 24, r = (argb >> 16) & 255, g = (argb >> 8) & 255, b = argb & 255;
    uint32_t d6 = dit >> 2, d5 = dit >> 1, d4 = dit, d3 = dit << 1, d2 = dit << 2;
    switch (fmt & 15) {
    case 1: return q8(r, d3, 3) << 5 | q8(g, d3, 3) << 2 | q8(b, d2, 2);
    case 3: return a;
    case 4: return q8(r, d5, 5) << 11 | q8(g, d6, 6) << 5 | q8(b, d5, 5);
    case 5: return (a >> 4) << 12 | q8(r, d4, 4) << 8 | q8(g, d4, 4) << 4 | q8(b, d4, 4);
    case 6: return (a >> 7) << 15 | q8(r, d5, 5) << 10 | q8(g, d5, 5) << 5 | q8(b, d5, 5);
    case 0xC: return argb;
    default: return r;
    }
}
/* pixel of texel -> 8888 ARGB; nopad = lage bits op 0 laten in plaats van herschalen [S] 4.1, 4.4 */
static uint32_t x8(uint32_t c, int bits, int nopad) {
    uint32_t m = (1u << bits) - 1; c &= m;
    return nopad ? c << (8 - bits) : (c * 510 + m) / (2 * m);             /* floor(c*255/m + 0.5) */
}
static uint32_t pe_unpack(uint32_t p, uint32_t fmt, int np) {
    uint32_t a = 255, r, g, b;
    switch (fmt & 15) {
    case 1: r = x8(p >> 5, 3, np); g = x8(p >> 2, 3, np); b = x8(p, 2, np); break;
    case 3: a = p & 255; r = g = b = 255; break;
    case 4: r = x8(p >> 11, 5, np); g = x8(p >> 5, 6, np); b = x8(p, 5, np); break;
    case 5: a = x8(p >> 12, 4, np); r = x8(p >> 8, 4, np); g = x8(p >> 4, 4, np); b = x8(p, 4, np); break;
    case 6: a = (p >> 15 & 1) ? 255 : 0; r = x8(p >> 10, 5, np); g = x8(p >> 5, 5, np); b = x8(p, 5, np); break;
    case 0xC: return p;
    default: r = g = b = p & 255; break;                                  /* intensiteit */
    }
    return a << 24 | r << 16 | g << 8 | b;
}
/* SrcBGR / DstBGR [S] 4.1, 4.4: rood in de laagste bits. Bij 332 wordt dat bb ggg rrr. Intensiteit en alfa veranderen niet. */
static uint32_t swap_rb(uint32_t c) { return (c & 0xFF00FF00u) | (c >> 16 & 255) | (c & 255) << 16; }
static int has_rgb(uint32_t fmt) { fmt &= 15; return (fmt >= 4 && fmt <= 6) || fmt == 0xC; }
static uint32_t pe_unpack_o(uint32_t p, uint32_t fmt, int np, int bgr) {
    if (bgr && (fmt & 15) == 1) return 0xFF000000u | x8(p, 3, np) << 16 | x8(p >> 3, 3, np) << 8 | x8(p >> 6, 2, np);
    uint32_t c = pe_unpack(p, fmt, np);
    return bgr && has_rgb(fmt) ? swap_rb(c) : c;
}
static uint32_t pe_pack_o(uint32_t c, uint32_t fmt, uint32_t dit, int bgr) {
    if (bgr && (fmt & 15) == 1) return q8(c & 255, dit << 2, 2) << 6 | q8(c >> 8 & 255, dit << 1, 3) << 3 | q8(c >> 16 & 255, dit << 1, 3);
    return pe_pack(bgr && has_rgb(fmt) ? swap_rb(c) : c, fmt, dit);
}
/* [S] 4.15: Cr = r, Y = g, Cb = b. YUVBlack = groen van FogColor, YUVContrast = spr 24. Begrenzen op 0..255 [A]. */
static uint32_t yuv2rgb(vrt_t *v, uint32_t c) {
    int32_t cr = (int32_t)(c >> 16 & 255) - 128, y = (int32_t)(c >> 8 & 255), cb = (int32_t)(c & 255) - 128;
    int32_t sy = (int32_t)((v->spr[24] & 255) + 256) * (y - (int32_t)(v->spr[21] >> 8 & 255)) + 128;
    int32_t o[3] = { sy + 407 * cr, sy - 207 * cr - 100 * cb, sy + 515 * cb };
    uint32_t out = c & 0xFF000000u;
    for (int k = 0; k < 3; k++) { int32_t q = o[k] < 0 ? 0 : o[k] / 255; out |= (uint32_t)(q > 255 ? 255 : q) << (16 - 8 * k); }
    return out;
}
/* ROP: ALUMode (DstMode bits 3:0) is een waarheidstabel f(S,D), bit (S<<1 | D).
 * Afgeleid uit de ROP-tabel van FillRectSolidRop (Windows R2-code - 1, 12 = kopiëren). */
static uint32_t rop2(uint32_t alu, uint32_t s, uint32_t d) {
    return ((alu & 8) ? (s & d) : 0) | ((alu & 4) ? (s & ~d) : 0) | ((alu & 2) ? (~s & d) : 0) | ((alu & 1) ? (~s & ~d) : 0);
}
/* [S] 4.7 Patroon: geeft het patroonbit van deze pixel (1 = voorgrond) en schuift PatOffset op, ook als de scissor de
 * pixel weggooit. Bit 31 is het linker patroonbit. Zonder patroon is elke pixel voorgrond. */
static int pat_step(vrt_t *v) {
    uint32_t pm = v->spr[12], o = v->spr[13] & 31;
    if (!(pm >> 16 & 1)) return 1;
    v->spr[13] = (o != (pm & 31)) ? (o + 1) & 31 : 0;
    return v->spr[8] >> (31 - o) & 1;
}
/* [S] 4.14 ChromaKey: ruwe brondata tegen ChromaColor (spr 23) onder ChromaMask (spr 26); 8 en 16 bpp herhaald over 32 bits. */
static int chroma_match(vrt_t *v, uint32_t raw, uint32_t bpp) {
    if (!(v->spr[1] >> 11 & 1)) return 0;
    raw = bpp == 1 ? (raw & 0xFF) * 0x01010101u : bpp == 2 ? (raw & 0xFFFF) * 0x10001u : raw;
    return !((raw ^ v->spr[23]) & v->spr[26]);
}
/* Eén spanne van cnt pixels. SrcFunc (SrcMode bits 6:4) 0 = voorgrondkleur, 1 = bronpixels op (U,V) [A]. */
static void pe_draw_row(vrt_t *v, int32_t x, int32_t y, uint32_t u, uint32_t cnt) {
    uint32_t fmt = v->spr[6], bpp = pix_bytes(fmt), mask = bpp == 4 ? 0xFFFFFFFFu : (1u << (8 * bpp)) - 1;
    uint32_t alu = v->spr[5] & 15, srcfunc = (v->spr[1] >> 4) & 7;
    int32_t sl = (v->spr[14] >> 16) & 0xFFF, sr = v->spr[14] & 0xFFF, st = (v->spr[15] >> 16) & 0xFFF, sb = v->spr[15] & 0xFFF;
    int dir = v->pe_xdir ? v->pe_xdir : 1;
    int yin = y >= st && y >= 0 && y < sb && y < 2048, opaque = v->spr[12] >> 17 & 1;   /* [S] Scissor: rechts/onder exclusief */
    uint32_t dstride = pe_dst_stride(v), sstride = pe_src_stride(v);
    int32_t sx = (int32_t)u >> 16, sy = (int32_t)v->pe_v >> 16;
    for (uint32_t k = 0; k < cnt && k < 4096; k++) {
        int32_t px = x + dir * (int32_t)k;
        int fg = pat_step(v);
        if (!yin || px < sl || px < 0 || px >= sr || px >= 2048 || (!fg && !opaque)) continue;
        /* [S] 4.9: bij parallel tekenen bevat FGColor pixels, de linker in de hoogste bits */
        uint32_t s = v->spr[19] >> (32 - 8 * bpp * (1 + ((uint32_t)px & (4 / bpp - 1))));
        if (srcfunc == 1) {
            s = vrt_mem_r(v, v->spr[0] + (uint32_t)sy * sstride + (uint32_t)(sx + dir * (int32_t)k) * bpp, (int)bpp);
            if (chroma_match(v, s, bpp)) continue;                        /* [S] 4.14: byte-enables uit, doel blijft staan */
        }
        if (!fg) s = v->spr[20] >> (32 - 8 * bpp * (1 + ((uint32_t)px & (4 / bpp - 1))));   /* BGColor, uitgelijnd als FGColor */
        uint32_t a = v->spr[4] + (uint32_t)y * dstride + (uint32_t)px * bpp;
        uint32_t out = (alu == 12) ? s : rop2(alu, s, vrt_mem_r(v, a, (int)bpp));
        v->spr[28] |= 1u << 17;                                           /* PickHit [S] 4.13: vóór PMask */
        uint32_t pm = v->spr[7], pmb = 0xFFFFFFFFu;
        if (pm != 0xFFFFFFFFu) {                                          /* [S] 4.6: herhaald over 32 bits */
            pm >>= 32 - 8 * bpp * (1 + ((uint32_t)px & (4 / bpp - 1)));
            out = (out & pm) | (vrt_mem_r(v, a, (int)bpp) & ~pm);
            pmb = pm;
        }
        if (v->commit)                                                    /* W = byte van een parallelle draw; gemaskeerd telt niet */
            for (uint32_t i = 0; i < bpp; i++)
                if (pmb >> (8 * (bpp - 1 - i)) & 255) fprintf(v->commit, "W %08x %02x\n", a + i, out >> (8 * (bpp - 1 - i)) & 255);
        v->commit_store = 2;
        vrt_mem_w(v, a, out & mask, (int)bpp);
        v->commit_store = 0;
        v->pixels++;
    }
}

/* ---- Kleurpijplijn per pixel --------------------------------------------------------- */
/* Eén texel als 8888 ARGB [S] 4.1-4.3. YUV 4:2:2 (0xD) geeft Cr, Y, Cb als r, g, b. */
static uint32_t texel(vrt_t *v, int32_t u, int32_t w) {
    uint32_t mode = v->spr[1], fmt = mode & 15, um = v->spr[2] & 0x7FF, vm = v->spr[2] >> 16 & 0x7FF;
    int np = mode >> 9 & 1, bgr = mode >> 13 & 1;
    uint32_t black = (mode >> 14 & 1) ? 0x00801080u : 0;                  /* [S] tabel 4.1 b14: zwart in YUV of RGB, alfa 0 */
    if (mode >> 10 & 1) { int32_t t = u; u = w; w = t; }                  /* SwapUV */
    u = (mode >> 15 & 1) ? (u < 0 ? 0 : u > (int32_t)um ? (int32_t)um : u) : (int32_t)((uint32_t)u & um);
    w = (mode >> 16 & 1) ? (w < 0 ? 0 : w > (int32_t)vm ? (int32_t)vm : w) : (int32_t)((uint32_t)w & vm);
    if (!fmt) fmt = v->spr[6] & 15;                                       /* 0 = DstFmt */
    uint32_t row = v->spr[0] + (uint32_t)w * pe_src_stride(v);
    if (fmt >= 8 && fmt <= 10) {                                          /* 4-bit index via Tex4Pal */
        uint32_t b = vrt_mem_r(v, row + (uint32_t)u / 2, 1), ix = (u & 1) ? b & 15 : b >> 4;   /* [A] linker texel hoog */
        uint32_t c = v->spr[32 + ix / 2]; c = (ix & 1) ? c & 0xFFFF : c >> 16;
        return pe_unpack_o(c, fmt == 8 ? 4 : fmt == 9 ? 5 : 6, np, bgr);
    }
    if (fmt == 0xD) {                                                     /* woord Y0 Cr Y1 Cb, met SrcBGR Y0 Cb Y1 Cr */
        uint32_t t = vrt_mem_r(v, row + ((uint32_t)u >> 1) * 4, 4), y = (u & 1) ? t >> 8 & 255 : t >> 24, c1 = t >> 16 & 255, c0 = t & 255;
        if (chroma_match(v, y << 24 | c1 << 16 | y << 8 | c0, 4)) return black;   /* [A] sleutel tegen de eigen Y van de pixel */
        return 0xFF000000u | (bgr ? c0 : c1) << 16 | y << 8 | (bgr ? c1 : c0);
    }
    uint32_t bpp = (uint32_t)pix_bytes(fmt);
    uint32_t raw = vrt_mem_r(v, row + (uint32_t)u * bpp, (int)bpp);
    if (chroma_match(v, raw, bpp)) return black;
    return pe_unpack_o(raw, fmt, np, bgr);
}
static uint32_t ch(uint32_t c, int k) { return c >> (8 * k) & 255; }      /* k: 3 A, 2 R, 1 G, 0 B */
static uint32_t mul8(uint32_t a, uint32_t b) { return (a * b + 127) / 255; }   /* [A] afronding */
/* Textuur op (u,w) in 16.16. Bilineair [A]: gewichten uit 8 fractiebits, zonder verschuiving van 0,5 texel. */
static uint32_t tex_sample(vrt_t *v, int32_t u, int32_t w) {
    int32_t iu = u >> 16, iw = w >> 16;
    if (!(v->spr[1] & 0x80)) return texel(v, iu, iw);
    uint32_t fu = (uint32_t)u >> 8 & 255, fw = (uint32_t)w >> 8 & 255, out = 0;
    uint32_t t00 = texel(v, iu, iw), t10 = texel(v, iu + 1, iw), t01 = texel(v, iu, iw + 1), t11 = texel(v, iu + 1, iw + 1);
    for (int k = 0; k < 4; k++) {
        uint32_t a = ch(t00, k) * (256 - fu) + ch(t10, k) * fu, b = ch(t01, k) * (256 - fu) + ch(t11, k) * fu;
        out |= ((a * (256 - fw) + b * fw) >> 16) << (8 * k);
    }
    return out;
}
/* Blendfactor voor kanaal k [S] tabel 4.4. own/oth: bij de bronfactor is 0 = DstColor en 10 = SrcColor,
 * bij de doelfactor is dat omgekeerd. */
static uint32_t blend_factor(uint32_t fn, uint32_t own, uint32_t oth, uint32_t s, uint32_t d, int k) {
    uint32_t f;
    switch (fn & 14) {
    case 0: f = ch(oth, k); break;
    case 2: f = ch(s, 3); break;
    case 4: f = ch(d, 3); break;
    case 6: return (fn & 1) ? 255 : 0;                                    /* Blend0 / Blend1 */
    case 8: f = ch(s, 3) < 255 - ch(d, 3) ? ch(s, 3) : 255 - ch(d, 3); if (k == 3) f = 255; break;   /* [A] als OpenGL */
    case 10: f = ch(own, k); break;
    default: return 255;                                                  /* 15 = AddSigned, zie pe_blend */
    }
    return (fn & 1) ? 255 - f : f;
}
static uint32_t pe_blend(uint32_t mode, uint32_t s, uint32_t d) {
    uint32_t sf = mode >> 4 & 15, df = mode >> 8 & 15, out = 0;
    for (int k = 0; k < 4; k++) {
        int32_t c = (int32_t)(mul8(ch(s, k), blend_factor(sf, s, d, s, d, k)) + mul8(ch(d, k), blend_factor(df, d, s, s, d, k)));
        if (sf == 15 || df == 15) c -= 128;                               /* [A] AddSigned = S + D - 128 */
        out |= (uint32_t)(c < 0 ? 0 : c > 255 ? 255 : c) << (8 * k);
    }
    return out;
}
/* Z-test [S] tabel 4.4: nieuw tegen oud; 0 = altijd, 7 = nooit */
static int z_pass(uint32_t mode, uint32_t n, uint32_t o) {
    switch (mode & 7) {
    case 0: return 1;       case 1: return n < o;  case 2: return n == o; case 3: return n <= o;
    case 4: return n > o;   case 5: return n != o; case 6: return n >= o; default: return 0;
    }
}
typedef struct { uint32_t col, spec, fog, z; int zovf; int32_t u, w; } frag_t;
/* Eén pixel: scissor, textuur, alfatest, Z, specular, mist, blending, dithering, ROP, PMask.
 * [A] volgorde alfatest-Z en specular-mist; de specificatie noemt alleen de afzonderlijke tests (4.13). */
static void pe_pixel(vrt_t *v, int32_t x, int32_t y, const frag_t *f) {
    uint32_t sm = v->spr[1], dm = v->spr[5], fmt = v->spr[6], bpp = (uint32_t)pix_bytes(fmt);
    int32_t sl = v->spr[14] >> 16 & 0xFFF, sr = v->spr[14] & 0xFFF, st = v->spr[15] >> 16 & 0xFFF, sb = v->spr[15] & 0xFFF;
    int fg = pat_step(v);                                                 /* telt ook buiten de scissor door */
    if (x < sl || x < 0 || x >= 2048 || x >= sr || y < st || y < 0 || y >= 2048 || y >= sb) return;   /* [S] */
    if (f->zovf || (!fg && !(v->spr[12] >> 17 & 1))) return;
    uint32_t c = f->col, func = sm >> 4 & 7;
    if (func) {
        uint32_t t = tex_sample(v, f->u, f->w), ta = t >> 24, ca = c >> 24;
        if (func == 1) c = t;
        else if (func == 2) {
            uint32_t o = ca << 24;
            for (int k = 0; k < 3; k++) o |= ((ch(c, k) * (255 - ta) + ch(t, k) * ta + 127) / 255) << (8 * k);
            c = o;
        } else {
            uint32_t o = 0;
            for (int k = 0; k < 4; k++) o |= mul8(ch(c, k), ch(t, k)) << (8 * k);
            c = o;
        }
    }
    if (!fg) c = v->spr[20];                                              /* [A] BGColor vervangt kleur en textuur; mist en blending volgen */
    if ((dm >> 25 & 1) && (c >> 24) <= (v->spr[29] & 255)) return;        /* TranspReject */
    uint32_t zm = dm >> 12 & 7, za = v->spr[16] + (uint32_t)y * pe_z_stride(v) + (uint32_t)x * 2;
    if (zm == 7 || (zm && !z_pass(zm, f->z, vrt_mem_r(v, za, 2)))) return;
    if (dm >> 16 & 1) {                                                   /* ZBufWrMode; in het logboek een eigen letter, want de RTL schrijft Z los van de kleur */
        int cs = v->commit_store; v->commit_store = 4;
        vrt_mem_w(v, za, f->z, 2);
        v->commit_store = cs;
    }
    if (sm >> 17 & 1) {                                                   /* SpecularEn */
        uint32_t o = c & 0xFF000000u;
        for (int k = 0; k < 3; k++) { uint32_t q = ch(c, k) + ch(f->spec, k); o |= (q > 255 ? 255 : q) << (8 * k); }
        c = o;
    }
    int yuv = dm >> 18 & 1, dbgr = dm >> 24 & 1;                          /* [S] YUV2RGB gebruikt de mist- en mengrekenaar */
    if (yuv) c = yuv2rgb(v, c);
    else if (dm >> 21 & 1) {                                                   /* mist: f*(S - F) + F, 255 = geen mist */
        uint32_t o = c & 0xFF000000u;
        for (int k = 0; k < 3; k++) o |= ((ch(c, k) * f->fog + ch(v->spr[21], k) * (255 - f->fog) + 127) / 255) << (8 * k);
        c = o;
    }
    uint32_t a = v->spr[4] + (uint32_t)y * pe_dst_stride(v) + (uint32_t)x * bpp;
    uint32_t mask = bpp == 4 ? 0xFFFFFFFFu : (1u << (8 * bpp)) - 1, old = vrt_mem_r(v, a, (int)bpp), dit = 0;
    int nord = dm >> 23 & 1;                                              /* DstRdDisable: DstColor als doel */
    if (!yuv && (dm >> 19 & 1)) c = pe_blend(dm, c, nord ? v->spr[22] : pe_unpack_o(old, fmt, dm >> 22 & 1, dbgr));
    if (dm >> 20 & 1) {
        static const uint8_t D[4][4] = { {0, 12, 3, 15}, {7, 11, 4, 8}, {13, 1, 14, 2}, {10, 6, 9, 5} };   /* D[Y][X] */
        dit = D[((uint32_t)y + (v->spr[17] >> 4)) & 3][((uint32_t)x + v->spr[17]) & 3];
    }
    uint32_t p = pe_pack_o(c, fmt, dit, dbgr), alu = dm & 15, pm = v->spr[7];
    if (alu != 12) p = rop2(alu, p, nord ? pe_pack_o(v->spr[22], fmt, 0, dbgr) : old);
    v->spr[28] |= 1u << 17;                                               /* PickHit [S] 4.13 */
    if (pm != 0xFFFFFFFFu) {
        pm = bpp == 4 ? pm : pm >> (32 - 8 * bpp * (1 + ((uint32_t)x & (4 / bpp - 1))));
        p = (p & pm) | (old & ~pm);
    }
    vrt_mem_w(v, a, p & mask, (int)bpp);
    v->pixels++;
}

/* a * 2^24 / q, exact, naar beneden afgerond en begrensd op 32 bits; q = 0 telt als 1 [A] */
static int32_t deel_q(int32_t a, int32_t q) {
    int64_t n = (int64_t)a * 16777216, d = q ? q : 1, r = n / d;
    if (n % d && (n < 0) != (d < 0)) r--;
    return r > INT32_MAX ? INT32_MAX : r < INT32_MIN ? INT32_MIN : (int32_t)r;
}

/* ---- Driehoeksengine [S] 2.10 ----------------------------------------------------------
 *   a0/a1 = x,y van het bovenste hoekpunt (16.16), a16/a17 = middelste, q1 = y onderste
 *   a14 = dx/dy lange rand (0->2), a30 = dx/dy rand 0->1, q14 = dx/dy rand 1->2
 *   q0 bit 31 = stapt naar links (lange rand rechts)
 *   parameter p: a[p] = startwaarde, a[16+p] = per pixel vanaf de lange rand, a[32+p] = per rij langs de
 *   lange rand. p: 2 Z (21.11), 3 Q (0.24), 4 R, 5 A, 6 G, 7 B, 8/10/11 specular, 9 mist, 12/13 U/V (×Q)
 *   drawctl: 4 Z, 5 Q (perspectief), 6 U, 7 V, 8 RGB, 9 A, 10 specular, 11 mist. Wat niet itereert, houdt
 *   de huidige waarde van de Pixel Engine. mono (b14) zit in tri_shadow.
 *   q0 (dX): b0 = rijen aflopend, b3:b1 = vorm (0 driehoek, 1 lijn, 2 span, 3 dot, 5 aaedge), b5 = swapxy (OF met drawctl b12).
 *   Bij swapxy staat de hoofdrichting in de Y-registers; alleen de geschreven pixel wordt gespiegeld (zo ook in vu_*_aaline).
 *   Lijn: één pixel per rij op floor(x) [A]. Span: één rij, xTop tot xMid. aaedge: gedrag niet beschreven, dus trap.
 *   Dot: pixel op xTop + 1 [A]: vu_fifo_dot zet xTop = floor(x - 0,5) en yTop = floor(y + 0,5), en alleen zo valt een dot
 *   samen met een punt van 1 pixel uit vu_fifo_point.
 * Rasterregel: links <= x < rechts, ook in y. Alleen Z, Q, U en V krijgen subpixelcorrectie. */
/* Rekent in gehele getallen, zoals rtl/driehoek.sv: startwaarde + (afstand * helling) >> 16 naar beneden, daarna alleen nog optellen,
 * alles modulo 2^32 [A]. Begint de onderste korte rand boven de eerste rij, dan telt alleen zijn eigen subpixelcorrectie [A]. */
static int32_t naar_boven(int64_t x) { return (int32_t)((x + 0xFFFF) >> 16); }
static uint32_t maal16(uint32_t afstand, uint32_t helling) { return (uint32_t)((int64_t)afstand * (int32_t)helling >> 16); }
static void tri_pixel(vrt_t *v, int sw, int32_t xi, int32_t yi, const uint32_t *p) {
    uint32_t dc = v->drawctl;
    frag_t f = { v->spr[19], v->spr[30], sat8(v->pe_f), v->pe_z >> 11 & 0xFFFF, v->pe_zovf, (int32_t)v->pe_u, (int32_t)v->pe_v };
    if (dc >> 4 & 1) { f.zovf = (p[2] & 0xF8000000u) && (v->spr[1] >> 12 & 1); f.z = p[2] >> 11 & 0xFFFF; }   /* [S] tabel 10: Z = b26:b11 */
    if (dc >> 8 & 1) f.col = (f.col & 0xFF000000u) | sat8(p[4]) << 16 | sat8(p[6]) << 8 | sat8(p[7]);
    if (dc >> 9 & 1) f.col = (f.col & 0x00FFFFFFu) | sat8(p[5]) << 24;
    if (dc >> 10 & 1) f.spec = sat8(p[8]) << 16 | sat8(p[10]) << 8 | sat8(p[11]);
    if (dc >> 11 & 1) f.fog = sat8(p[9]);
    if (dc >> 6 & 1) f.u = (int32_t)p[12];
    if (dc >> 7 & 1) f.w = (int32_t)p[13];
    if (dc >> 5 & 1) { f.u = deel_q(f.u, (int32_t)p[3]); f.w = deel_q(f.w, (int32_t)p[3]); }
    if (sw) pe_pixel(v, yi, xi, &f); else pe_pixel(v, xi, yi, &f);
}
/* Eén rij: van de lange rand xl naar de korte rand xs; e = waarden op de lange rand. */
static void tri_rij(vrt_t *v, int sw, int left, uint32_t xl, uint32_t xs, int32_t row, const uint32_t *e) {
    const uint32_t *dx = v->tri + 16;
    int32_t a = naar_boven((int32_t)(left ? xs : xl)), b = naar_boven((int32_t)(left ? xl : xs)), n = b - a, x = left ? b - 1 : a;
    if (n <= 0 || n > 4096) return;
    uint32_t p[16], af = left ? xl - ((uint32_t)x << 16) : ((uint32_t)x << 16) - xl;    /* 0 tot en met 1,0 */
    for (int k = 0; k < 16; k++) p[k] = e[k] + ((k == 2 || k == 3 || k == 12 || k == 13) ? maal16(af, dx[k]) : 0);
    for (; n > 0; n--, x += left ? -1 : 1) {
        tri_pixel(v, sw, x, row, p);
        for (int k = 2; k < 14; k++) p[k] += dx[k];
    }
}
static void tri_raster(vrt_t *v) {
    uint32_t *a = v->tri, q0 = a[32], e[16];              /* a0 = tri[0], q0 = tri[32] */
    int left = q0 >> 31, type = q0 >> 1 & 7, sw = (q0 >> 5 & 1) | (v->drawctl >> 12 & 1), af = q0 & 1;
    for (int k = 0; k < 16; k++) e[k] = a[k];
    if (type == 3) { tri_pixel(v, sw, ((int32_t)a[0] >> 16) + 1, (int32_t)a[1] >> 16, e); return; }
    if (type == 2) { tri_rij(v, sw, left, a[0], a[16], (int32_t)a[1] >> 16, e); return; }
    int64_t y0 = (int32_t)a[1], y1 = (int32_t)a[17], y2 = (int32_t)a[33];
    if (af) { y0 = -y0; y1 = -y1; y2 = -y2; }             /* aflopend: reken met -y, dezelfde rasterregel */
    if (y2 <= y0 || y2 - y0 > 4096 * 65536LL) return;
    int32_t ys = naar_boven(y0), ym = naar_boven(y1), ye = naar_boven(y2);
    uint32_t c0 = (uint32_t)(-y0 & 0xFFFF), c1 = (uint32_t)(-y1 & 0xFFFF);
    uint32_t xl = a[0] + maal16(c0, a[14]), xt = a[0] + maal16(c0, a[30]), xb = a[16] + maal16(c1, a[46]);
    e[2] += maal16(c0, a[34]); e[3] += maal16(c0, a[35]); e[12] += maal16(c0, a[44]); e[13] += maal16(c0, a[45]);
    for (int32_t y = ys; y < ye; y++) {
        int32_t row = af ? -y : y;
        if (type == 1) tri_pixel(v, sw, (int32_t)xl >> 16, row, e);
        else tri_rij(v, sw, left, xl, y < ym ? xt : xb, row, e);
        xl += a[14];
        if (y < ym) xt += a[30]; else xb += a[46];
        for (int k = 2; k < 14; k++) e[k] += a[32 + k];
    }
}

/* ---- draw1-5 / rdraw1-5 [S] 2.9 ----------------------------------------------------------
 * DrawCtl kiest per registerpaar welke parameters itereren (tabel 2.9b/c); paar 5 is altijd G, B.
 * pair1 oneven = met Q: dan komt de coördinaat uit XShadow, die per pixel XDir opschuift. Bij pair1 = 15 is dat Y
 * (vu_KaFXYZUVQ_glline zet daar "step x" met y en dy). Wat niet itereert, houdt de waarde van de Pixel Engine.
 * [A] elke pixel deelt door zijn eigen Q; op de chip loopt Q via "step q" één pixel voor (2.9). */
enum { PN, PX, PY, PZ, PU, PV, PQ, PR, PG, PB, PA, PF, PI };
static void param_draw(vrt_t *v, unsigned op, unsigned d, unsigned s2, unsigned s1) {
    static const uint8_t P1[8] = { PN, PY, PU, PR, PA, PX, PF, PU };      /* tweede van paar 1, per twee codes */
    static const uint8_t P2[32][2] = {
        {PN,PN}, {PN,PN}, {PN,PN}, {PN,PN}, {PN,PN}, {PN,PN}, {PN,PN}, {PN,PN},
        {PX,PV}, {PY,PV}, {PR,PV}, {PN,PV}, {PI,PV}, {PZ,PV}, {PA,PV}, {PZ,PU}, {PG,PB}, {PZ,PA}, {PZ,PN}, {PN,PF},
        {PZ,PF}, {PF,PV}, {PR,PF}, {PR,PA}, {PR,PN}, {PZ,PR}, {PN,PA}, {PF,PA}, {PI,PN}, {PZ,PI}, {PI,PA}, {PI,PF} };
    static const uint8_t P3[16][2] = { {PG,PB}, {PZ,PA}, {PZ,PN}, {PN,PF}, {PZ,PF}, {PN,PN}, {PR,PF}, {PR,PA},
        {PR,PN}, {PZ,PR}, {PN,PA}, {PF,PA}, {PI,PN}, {PZ,PI}, {PI,PA}, {PI,PF} };       /* paar 4 = de eerste acht */
    int np = op < 0xF8 ? 1 + ((op & 2) >> 1) : 3 + ((op & 7) >> 1), rep = op & 1, cnt = (int16_t)v->pe_cnt;
    uint32_t dc = v->drawctl, p1 = dc & 15, val[10], del[10];
    uint8_t what[10] = { p1 & 1 ? PQ : p1 == 10 ? PZ : p1 == 14 ? PY : PX, P1[p1 >> 1],
        P2[dc >> 4 & 31][0], P2[dc >> 4 & 31][1], P3[dc >> 9 & 15][0], P3[dc >> 9 & 15][1],
        P3[dc >> 13 & 7][0], P3[dc >> 13 & 7][1], PG, PB };
    if (cnt <= 0) return;
    for (int k = 0; k < 2 * np; k++) { val[k] = rreg(v, s2 + (unsigned)k); del[k] = rreg(v, s1 + (unsigned)k); }
    for (int n = rep ? cnt : 1; n > 0; n--) {
        uint32_t x = v->pe_x, q = 0;
        for (int k = 0; k < 2 * np; k++) {
            uint32_t w = val[k];
            switch (what[k]) {
            case PX: x = w; if (!(p1 & 1)) v->pe_x = w; break;
            case PY: v->pe_y = w; break;
            case PZ: pe_set_z(v, w); break;
            case PU: v->pe_u = w; break;
            case PV: v->pe_v = w; break;
            case PQ: q = w; break;
            case PR: pe_set_fg(v, 16, w); break;
            case PG: pe_set_fg(v, 8, w); break;
            case PB: pe_set_fg(v, 0, w); break;
            case PA: pe_set_fg(v, 24, w); break;
            case PF: v->pe_f = w; break;
            case PI: pe_set_fg(v, 16, w); pe_set_fg(v, 8, w); pe_set_fg(v, 0, w); break;
            }
            val[k] = w + del[k];
        }
        frag_t f = { v->spr[19], v->spr[30], sat8(v->pe_f), v->pe_z >> 11 & 0xFFFF, v->pe_zovf, (int32_t)v->pe_u, (int32_t)v->pe_v };
        if (p1 & 1) {
            f.u = deel_q(f.u, (int32_t)q); f.w = deel_q(f.w, (int32_t)q);
        }
        pe_pixel(v, (int32_t)x >> 16, (int32_t)(p1 == 15 ? v->pe_x : v->pe_y) >> 16, &f);
        if (p1 & 1) v->pe_x += v->pe_xdir < 0 ? 0xFFFF0000u : 0x10000u;
        v->pe_cnt = (v->pe_cnt - 1) & 0xFFFF;
    }
    if (!rep) for (int k = 0; k < 2 * np; k++) wreg(v, d + (unsigned)k, val[k]);   /* rdraw laat D staan */
}

static void trap(vrt_t *v, uint32_t insn) {
    v->unimpl++;
    if (v->strict) { v->status = VRT_TRAP; v->trap_op = insn; v->trap_pc = v->pc; }
}

/* ---------------------------------------------------------------- driehoek-log */
static void log_tri(vrt_t *v) {
    v->tris++;
    if (!v->trilog) return;
    fprintf(v->trilog, "tri %llu drawctl=%04x", (unsigned long long)v->tris, v->drawctl & 0xFFFF);
    static const char *nm[48] = {
        "XTop","YTop","Z","Q","R","A","G","B","R2","F","G2","B2","U","V","dXLong/dy","-",
        "XMid","YMid","dZ/dx","dQ/dx","dR/dx","dA/dx","dG/dx","dB/dx","dR2/dx","dF/dx","dG2/dx","dB2/dx","dU/dx","dV/dx","dXTop/dy","-",
        "dX","YBot","dZ/dy","dQ/dy","dR/dy","dA/dy","dG/dy","dB/dy","dR2/dy","dF/dy","dG2/dy","dB2/dy","dU/dy","dV/dy","dXBot/dy","-" };
    for (int i = 0; i < 48; i++)
        if (nm[i][0] != '-') fprintf(v->trilog, " %s=%.4f", nm[i], (int32_t)v->tri[i] / 65536.0);
    fprintf(v->trilog, "\n");
}

/* ---------------------------------------------------------------- uitvoeren */
#define OP(i)  ((i) >> 24)
#define FD(i)  (((i) >> 16) & 255)
#define FS2(i) (((i) >> 8) & 255)
#define FS1(i) ((i) & 255)

static int is_fifo_pop(unsigned r) { return r == 32 || r == 33; }
static int is_fifo_peek(unsigned r) { return r == 40 || r == 41; }

/* Hoeveel invoer-FIFO-woorden heeft deze instructie nodig, en schrijft ze naar de uitvoer-FIFO? */
static void fifo_need(uint32_t i, int *pops, int *peek, int *push) {
    unsigned op = OP(i), d = FD(i), s2 = FS2(i), s1 = FS1(i);
    unsigned src[4]; int n = 0, dst = -1;
    if (op < 0x10) { src[n++] = s2; dst = d; }
    else if (op < 0x20) { src[n++] = s2; src[n++] = s1; dst = d; }
    else if (op >= 0x40 && op <= 0x4D) { src[n++] = s2; dst = d; }
    else if (op == 0x4F) { src[n++] = s2; }
    else if (op >= 0x50 && op <= 0x5F) { if (op != 0x52) src[n++] = s2; src[n++] = s1; if (op != 0x5F) dst = d; }
    else if (op >= 0x60 && op <= 0x65) { src[n++] = s1; }
    else if (op == 0x6F) { src[n++] = s1; dst = d; }
    else if (op >= 0x70 && op <= 0x75) { src[n++] = s1; dst = d; }
    else if (op >= 0x78 && op <= 0x7F) { src[n++] = s1; src[n++] = s2; }   /* stores: opcode|offset8|S2|S1 */
    else if (op >= 0x20 && op < 0x40) { src[n++] = s2; src[n++] = s1; dst = d; }
    else if (op >= 0xC0 && op <= 0xC3) { src[n++] = s1; dst = d; }
    else if (op == 0xC4) { src[n++] = d; src[n++] = s2; src[n++] = s1; }
    else if (op >= 0xD0) { src[n++] = s2; src[n++] = s1; dst = d; }
    if ((op < 0x40 && (op & 15) == 0xE) || op == 0x73) dst = -1;   /* clip en pre hebben geen D [S] tabel 2.3a, 2.4 */
    *pops = 0; *peek = 0; *push = (dst == 33);
    for (int k = 0; k < n; k++) { *pops += is_fifo_pop(src[k]); *peek |= is_fifo_peek(src[k]); }
}

/* logboek: opdrachten voor de engines, zoals de eng_-poort van rtl/risc_core.sv ze ziet, en wat de engine terugmeldt */
/* bron lezen zonder iets uit de FIFO te halen; k telt de woorden die deze instructie al gebruikt */
static uint32_t commit_bron(vrt_t *v, unsigned idx, int *k) {
    unsigned r = resolve(v, idx & 255);
    if (r != 32 && r != 33) return rreg(v, idx);
    uint32_t x = v->fin[(v->fin_head + (*k)++) % VRT_FIFO_IN];
    return r == 32 ? bswap_mode(x, 1) : x;
}
static void commit_paar(vrt_t *v, unsigned idx, int twee, uint32_t *e, uint32_t *o, int *k) {
    *e = commit_bron(v, idx, k);
    if (twee && resolve(v, idx & 255) == 32) --*k;            /* swfifo als vector: één woord [S] 3.1 */
    *o = twee ? commit_bron(v, idx + 1, k) : 0;
}
static void commit_eng(vrt_t *v, uint32_t i) {
    unsigned op = OP(i), s2 = FS2(i), s1 = FS1(i);
    int beats = 1, paar2 = op != 0x4F && op != 0x5F, paar1 = paar2 && !(op >= 0xE7 && op <= 0xEF);
    if (op == 0x4E) { fprintf(v->commit, "E %08x 0 %08x 00000000 %08x 00000000\n", i, i >> 8 & 0xFFFF, s1); return; }
    if (op >= 0xD0 && op <= 0xD7) paar1 = paar2 = 0;
    if (op >= 0xF0 && op <= 0xF3) beats = 1 + (op >> 1 & 1);
    if (op >= 0xF8 && op <= 0xFD) beats = 3 + (op >> 1 & 3);
    for (int k = 0, n = 0; k < 2 * beats; k += 2) {
        uint32_t a0, a1, b0 = s1, b1 = 0;
        commit_paar(v, s2 + k, paar2, &a0, &a1, &n);
        if (op != 0x4F) commit_paar(v, s1 + k, paar1, &b0, &b1, &n);
        fprintf(v->commit, "E %08x %d %08x %08x %08x %08x\n", i, k / 2, a0, a1, b0, b1);
    }
}
static int is_eng(unsigned op) {
    return op == 0x4E || op == 0x4F || op == 0x5F || (op >= 0xD0 && op <= 0xE1) || op == 0xE4 || op == 0xE5 ||
           (op >= 0xE7 && op <= 0xF3) || (op >= 0xF8 && op <= 0xFE);
}
static int stall(vrt_t *v, int why) {
    v->cycles++; v->timer++;
    if (v->status != why) v->intr |= INTR_IDLE;                   /* de chip wordt inactief [S] 5.5 */
    return v->status = why;
}
int vrt_step(vrt_t *v) {
    if (v->halted) return v->status = VRT_HALTED;
    if (v->status == VRT_TRAP) return VRT_TRAP;
    uint32_t pc = v->pc;
    if (v->fe_busy && !fill_fifo_run(v)) return stall(v, VRT_STALL_FIFO_IN);
    uint32_t i = v->ir_valid ? v->ir : vrt_mem_r(v, pc, 4);
    unsigned op = OP(i), d = FD(i), s2 = FS2(i), s1 = FS1(i);

    int pops, peek, push;
    fifo_need(i, &pops, &peek, &push);
    if (v->fin_cnt < pops || (peek && v->fin_cnt < 1)) return stall(v, VRT_STALL_FIFO_IN);
    if (push && v->fout_cnt >= ((v->flag & FLAG_FIFOOUTFORCE) ? VRT_FIFO_OUT : VRT_FIFO_OUT_FULL))
        return stall(v, VRT_STALL_FIFO_OUT);
    v->ir_valid = 0;

    if (v->trace) {
        char t[96]; vrt_disasm(i, pc, t, sizeof t);
        uint32_t off = 0; const char *sym = v->symname ? v->symname(pc, &off) : NULL;
        if (sym && off == 0) fprintf(v->trace, "%s:\n", sym);
        fprintf(v->trace, "%08x: %08x  %s\n", pc, i, t);
    }

    if (v->commit) {
        fprintf(v->commit, "P %08x %08x\n", pc, i);
        if (is_eng(op)) commit_eng(v, i);
    }
    v->commit_store = op >= 0x78 && op <= 0x7F;

    /* standaard: sequentieel binnen het 16MB-gebied (geen overloop) [S] */
    uint32_t next = v->npc;
    uint32_t after = (next & 0xFF000000u) | ((next + 4) & 0x00FFFFFFu);
    uint32_t dpc = next;                         /* pc van de delay slot */
    uint32_t x, y, a, b;
    v->op_hist[op]++;

    if (op < 0x10) {                                       /* ALU met imm8 (nul-uitgebreid) */
        if (alu(v, op & 15, rreg(v, s2), s1, &x)) wreg(v, d, x);
    } else if (op < 0x20) {                                /* ALU met registers */
        a = rreg(v, s2); b = rreg(v, s1);
        if (alu(v, op & 15, a, b, &x)) wreg(v, d, x);
    } else if (op < 0x40) {                                /* vector (v) en vector-scalair (vs) */
        int vs = op >= 0x30, k = op & 15;
        uint32_t a0, a1, b0, b1;
        rpair(v, s2, &a0, &a1);
        if (vs) b0 = b1 = rreg(v, s1); else rpair(v, s1, &b0, &b1);
        if (k == 0xF) trap(v, i);
        int w0 = alu(v, k, a0, b0, &x), w1 = alu(v, k, a1, b1, &y);
        if (w0) wreg(v, d, x);
        if (w1) wreg(v, d + 1, y);
    } else if (op < 0x60) {
        int imm = op < 0x50;
        a = (op == 0x52 || op == 0x4E) ? 0 : rreg(v, s2);
        b = imm ? s1 : rreg(v, s1);
        switch (op) {
        case 0x40: wreg(v, d, a + (b << 16)); break;           /* addif */
        case 0x41: wreg(v, d, a - (b << 16)); break;           /* subif */
        case 0x42: case 0x53: wreg(v, d, seedsr(v, a, (int)(b & 31))); break;
        case 0x43: wreg(v, d, (b << 16) - a); break;           /* subfif */
        case 0x44: case 0x54: { unsigned s = b & 31; wreg(v, d, s ? (a >> s) | (a << (32 - s)) : a); } break;
        case 0x45: case 0x55: wreg(v, d, a << (b & 31)); break;
        case 0x46: case 0x56: wreg(v, d, (uint32_t)((int32_t)a >> (b & 31))); break;
        case 0x47: case 0x57: wreg(v, d, a >> (b & 31)); break;
        case 0x48: case 0x58: wreg(v, d, (int32_t)a < (int32_t)b); break;
        case 0x49: case 0x59: wreg(v, d, a < b); break;
        case 0x4A: case 0x5A: wreg(v, d, a == b); break;
        case 0x4B: wreg(v, d, a + (b << 8)); break;            /* addsl8 */
        case 0x4C: case 0x5C: wreg(v, d, (int32_t)a < (int32_t)b ? a : b); break;
        case 0x4D: case 0x5D: wreg(v, d, (int32_t)a > (int32_t)b ? a : b); break;
        case 0x4E: spr_write(v, s1, (i >> 8) & 0xFFFF); break;   /* sprii */
        case 0x4F: spr_write(v, s1, a); break;                   /* spri */
        case 0x52: wreg(v, d, (int32_t)b < 0 ? (uint32_t)-(int32_t)b : b); break;
        case 0x5E: wreg(v, d, (a + b) & 0xFFFF0000u); break;      /* at */
        case 0x5F: spr_write(v, b, a); break;                    /* spr (S1),S2 */
        default: trap(v, i);
        }
    } else if (op < 0x70) {                                       /* sprongen [S] 2.5 */
        switch (op) {
        case 0x60: case 0x61: case 0x62: case 0x63: case 0x64: case 0x65: {
            int32_t c = (int32_t)rreg(v, s1); int t = 0;
            switch (op) { case 0x60: t = c == 0; break; case 0x61: t = c != 0; break; case 0x62: t = c >= 0; break;
                          case 0x63: t = c < 0; break;  case 0x64: t = c > 0; break;  default: t = c <= 0; }
            if (t) after = dpc + (sext((i >> 8) & 0xFFFF, 16) << 2);
        } break;
        case 0x68: after = dpc + (sext(i & 0xFFFFFF, 24) << 2); break;                         /* rjmp */
        case 0x6A: wreg(v, 254, dpc + 4); after = dpc + (sext(i & 0xFFFFFF, 24) << 2); break;  /* rjmpl */
        case 0x6B: wreg(v, d, pc + 8); break;   /* getpc: adres + 8 (bevestigd door de opstartcode van V20002D.UC: getpc op 0x1800, verwacht 0x1808) */
        case 0x6C: after = sext((i & 0xFFFFFF) << 2, 26); break;                              /* jmp */
        case 0x6D: v->halted = 1; v->halt_cause = i & 0xFFFFFF; v->intr |= INTR_HALT | INTR_IDLE;   /* halt */
                   v->instret++; v->cycles++; v->timer++; return v->status = VRT_HALTED;
        case 0x6E: wreg(v, 254, dpc + 4); after = sext((i & 0xFFFFFF) << 2, 26); break;       /* jmpl */
        case 0x6F: x = rreg(v, s1); wreg(v, d, dpc + 4); after = x; break;                     /* jmprl */
        default: trap(v, i);
        }
    } else if (op < 0x80) {                                       /* laden/opslaan [S] 2.4 */
        if (op <= 0x77) {
            uint32_t base = (op <= 0x75) ? rreg(v, s1) : 0, off = s2;   /* li/lui hebben geen basis; offset zonder teken [S] 2.4 */
            switch (op) {
            case 0x70: wreg(v, d, vrt_mem_r(v, base + off, 1)); break;
            case 0x71: wreg(v, d, vrt_mem_r(v, base + off * 2, 2)); break;
            case 0x72: wreg(v, d, vrt_mem_r(v, base + off * 4, 4)); break;
            case 0x73: break;                                      /* pre: prefetch, geen effect */
            case 0x74: case 0x75: x = base + off * 8;
                wreg(v, d, vrt_mem_r(v, x, 4)); wreg(v, d + 1, vrt_mem_r(v, x + 4, 4)); break;
            case 0x76: wreg(v, d, i & 0xFFFF); break;              /* li: opcode|D|imm16 */
            case 0x77: wreg(v, d, (i & 0xFFFF) << 16); break;      /* lui */
            }
        } else {                                                   /* stores: opcode|offset8|S2|S1 */
            uint32_t base = rreg(v, s1), off = d, val;
            if (op == 0x7C) rpair(v, s2, &val, &y); else val = rreg(v, s2);   /* ook hier: swfifo is één woord [S] 3.1 */
            switch (op) {
            case 0x78: vrt_mem_w(v, base + off, val, 1); break;
            case 0x79: vrt_mem_w(v, base + off * 2, val, 2); break;
            case 0x7A: vrt_mem_w(v, base + off * 4, val, 4); break;
            case 0x7C: x = base + off * 8; vrt_mem_w(v, x, val, 4); vrt_mem_w(v, x + 4, y, 4); break;
            case 0x7D: x = base + off * 8; for (int k = 0; k < 4; k++) vrt_mem_w(v, x + 2 * k, val >> (24 - 8 * k), 1); break;
            case 0x7E: x = base + off * 8; for (int k = 0; k < 4; k++) vrt_mem_w(v, x + 1 + 4 * k, val >> (24 - 8 * k), 1); break;
            case 0x7F: x = base + off * 8; for (int k = 0; k < 4; k++) vrt_mem_w(v, x + 3 + 4 * k, val >> (24 - 8 * k), 1); break;
            default: trap(v, i);
            }
        }
    } else if (op >= 0xC0 && op <= 0xC4) {                        /* uitpakken en sorteren */
        a = rreg(v, s1);
        switch (op) {
        case 0xC0: wreg(v, d, a & 0xFFFF0000u); wreg(v, d + 1, a << 16); break;            /* getxy */
        case 0xC1: wreg(v, d, a << 16); wreg(v, d + 1, a & 0xFFFF0000u); break;            /* getyx */
        case 0xC2: wreg(v, d, ((a >> 16) & 0xFF) << 16); wreg(v, d + 1, (a >> 24) << 16); break; /* getra */
        case 0xC3: wreg(v, d, ((a >> 8) & 0xFF) << 16); wreg(v, d + 1, (a & 0xFF) << 16); break; /* getgb */
        case 0xC4: {                                                /* sort S3,S2,S1 [S] 2.3b */
            unsigned r[3] = { resolve(v, s1), resolve(v, s2), resolve(v, d) };   /* bij gelijke waarden S1, dan S2 */
            int32_t val[3] = { (int32_t)rreg(v, s1), (int32_t)rreg(v, s2), (int32_t)rreg(v, d) };
            int o[3] = { 0, 1, 2 };
            for (int p = 0; p < 2; p++) for (int q = 0; q < 2 - p; q++)
                if (val[o[q]] > val[o[q + 1]]) { int t = o[q]; o[q] = o[q + 1]; o[q + 1] = t; }
            /* ceil(max) - 1 < ceil(min) in 16.16: de driehoek raakt geen beeldregel */
            int64_t cmax = ((int64_t)val[o[2]] + 0xFFFF) >> 16, cmin = ((int64_t)val[o[0]] + 0xFFFF) >> 16;
            for (int k = 0; k < 4; k++) clipshift(v, cmax - 1 < cmin);
            uint32_t sg = v->seg & ~0x0777u;                      /* bit 3 van elk nibble blijft staan */
            for (int k = 0; k < 3; k++) sg |= (((r[o[k]] - 128) >> 4) & 7) << (4 * k);
            v->seg = sg;
            if (v->commit) fprintf(v->commit, "R 23 %08x\n", sg);
        } break;
        }
    } else if (op >= 0xD0 && op <= 0xDF) {                        /* step / stepv [S] 2.6 */
        int vec = op >= 0xD8, odd = s2 & 1;
        uint32_t sv2, sv1, sv2b = 0, sv1b = 0;
        if (vec) { rpair(v, s2, &sv2, &sv2b); rpair(v, s1, &sv1, &sv1b); } else { sv2 = rreg(v, s2); sv1 = rreg(v, s1); }
        v->shadow[(op & 7) | (vec ? 8 : 0)] = sv2;
        switch (op) {
        case 0xD0: if (!odd) { v->pe_x = sv2; v->pe_xdir = (int32_t)sv1 < 0 ? -1 : 1; } else v->pe_y = sv2; break;
        case 0xD1: seed_op(v, sv2); break;                         /* step q */
        /* [A] S2 even met S1 oneven telt als step v: de specificatie beschrijft dat niet, maar ColorSourceBlt zet zo V op nul
         * (step v zero, zero, zer1). Als step r gelezen tekent elk plaatje na een ScreenBlt uit de verkeerde rij. */
        case 0xD2: if (odd || (s1 & 1)) { v->pe_v = sv2; v->pe_vdir = sv1 >> 31; } else pe_set_fg(v, 16, sv2); break;
        case 0xD3: if (odd) { v->pe_u = sv2; v->pe_udir = sv1 >> 31; } else { pe_set_fg(v, 16, sv2); pe_set_fg(v, 8, sv2); pe_set_fg(v, 0, sv2); } break;
        case 0xD4: v->pe_f = sv2; break;
        case 0xD5: pe_set_fg(v, odd ? 0 : 8, sv2); break;
        case 0xD6: if (odd) pe_set_fg(v, 24, sv2); else pe_set_z(v, sv2); break;
        case 0xD7: v->pe_cnt = sv2 >> 16; break;
        case 0xD8: v->pe_x = sv2; v->pe_y = sv2b; v->pe_xdir = (int32_t)sv1 < 0 ? -1 : 1; break;
        case 0xD9: seed_op(v, sv2); v->pe_u = sv2b; v->pe_udir = sv1b >> 31; break;
        case 0xDA: v->pe_v = sv2b; v->pe_vdir = sv1b >> 31; pe_set_fg(v, 16, sv2); break;
        case 0xDB: v->pe_v = sv2b; v->pe_vdir = sv1b >> 31; pe_set_fg(v, 16, sv2); pe_set_fg(v, 8, sv2); pe_set_fg(v, 0, sv2); break;
        case 0xDC: v->pe_v = sv2b; v->pe_vdir = sv1b >> 31; pe_set_z(v, sv2); break;
        case 0xDD: pe_set_fg(v, 8, sv2); pe_set_fg(v, 0, sv2b); break;
        case 0xDE: pe_set_z(v, sv2); pe_set_fg(v, 24, sv2b); break;
        case 0xDF: v->pe_cnt = sv2 >> 16; break;
        }
        v->shadow[15] = v->pe_cnt;
        wreg(v, d, sv2 + sv1);
        if (vec) wreg(v, d + 1, sv2b + sv1b);
    } else if (op == 0xFE) {                                      /* tri [S] 2.10 */
        wreg(v, d, rreg(v, s2) + rreg(v, s1)); wreg(v, d + 1, rreg(v, s2 + 1) + rreg(v, s1 + 1));
        log_tri(v);
        unsigned type = v->tri[32] >> 1 & 7;
        if (type > 3) trap(v, i); else { v->commit_store = 3; tri_raster(v); v->commit_store = 0; }              /* 5 = aaedge: niet beschreven */
    } else if (op == 0xE0 || op == 0xE1 || op == 0xE4 || op == 0xE5 ||
               (op >= 0xF0 && op <= 0xF3) || (op >= 0xF8 && op <= 0xFD)) {  /* draws [S] 2.8/2.9 */
        uint32_t a0 = rreg(v, s2), a1 = rreg(v, s2 + 1), b0 = rreg(v, s1), b1 = rreg(v, s1 + 1);
        v->draws++;
        if (op <= 0xE5) {                                          /* parallel [S] 2.8 */
            uint32_t per = 4 / (uint32_t)pix_bytes(v->spr[6]), cnt = v->pe_cnt, px = v->pe_x >> 16 & (per - 1);
            int32_t dir = v->pe_xdir < 0 ? -1 : 1;
            if (!(op & 1)) {                                       /* drawp/drawpxy: één blok, tot de woordgrens */
                uint32_t n = dir > 0 ? per - px : px + 1;
                if (cnt > n) cnt = n;
            }
            if (op >= 0xE4) {                                      /* Cnt en XShadow keren terug naar hun beginwaarde */
                v->pe_y = a1;
                pe_draw_row(v, (int32_t)v->pe_x >> 16, (int32_t)a1 >> 16, v->pe_u, cnt);
                wreg(v, d, a0 + b0); wreg(v, d + 1, a1 + b1);
            } else {
                v->pe_u = a1;
                pe_draw_row(v, (int32_t)v->pe_x >> 16, (int32_t)v->pe_y >> 16, a1, cnt);
                if (op == 0xE0 && cnt) { wreg(v, d, a0 + b0); wreg(v, d + 1, a1 + b1); }
                v->pe_x += (uint32_t)(dir * (int32_t)cnt) << 16; v->pe_cnt -= cnt;
            }
        } else if ((v->drawctl & 15) == 11) trap(v, i);            /* verboden in V2000-stand [S] 2.9 */
        else { v->commit_store = 3; param_draw(v, op, d, s2, s1); v->commit_store = 0; }
    } else if (op >= 0xE7 && op <= 0xEF) {                        /* Fill Engine [S] tabel 2.11a */
        uint32_t addr = rreg(v, s2), len = rreg(v, s2 + 1), delta = rreg(v, s1);
        uint32_t fmt = v->gpr[0], color = v->gpr[2], offs = v->gpr[3];
        uint32_t wm = v->gpr[1];
        int bpp = fill_bpp(fmt);
        v->fills++;
        if (len > 4096) len = 4096;                                /* [S] ten hoogste 1984 */
        if (op == 0xE8) {                                          /* fill: effen kleur */
            for (uint32_t k = 0; k < len; k++) fill_put(v, addr + k * bpp, rep_pix(color, addr + k * bpp, bpp), wm, bpp);
        } else if (op == 0xE9 || op == 0xEA) {                     /* mbrush (a8, 32 bits) / mblt (a8..a15, 256 bits) */
            for (uint32_t k = 0; k < len; k++) {
                uint32_t bit = (op == 0xE9) ? ((offs + k) & 31) : ((offs & 63) + k) & 255;
                if ((v->gpr[8 + bit / 32] >> (31 - bit % 32)) & 1) fill_put(v, addr + k * bpp, rep_pix(color, addr + k * bpp, bpp), wm, bpp);
            }
        } else if (op >= 0xEC && op <= 0xEE) {                     /* cbrush8/16/32: kleurpatroon in a8.., links = hoogste byte */
            uint32_t pw = 8u << (op - 0xEC);
            for (uint32_t k = 0; k < len; k++) {
                uint32_t bo = ((offs + k) & (pw - 1)) * (uint32_t)bpp;
                fill_put(v, addr + k * bpp, rep_pix(v->gpr[8 + (bo / 4 & 7)], bo, bpp), wm, bpp);
            }
        } else {                                                   /* mbltfo, mbltf, cbltf: gegevens uit de FIFO */
            v->fe_op = op; v->fe_bpp = bpp; v->fe_addr = addr; v->fe_wmask = wm;
            v->fe_fg = color; v->fe_bg = v->gpr[8]; v->fe_key = fmt >> 7 & 1;
            v->fe_skip = offs & (op == 0xEF ? 4 / (uint32_t)bpp - 1 : 31);
            v->fe_pos = 0; v->fe_end = v->fe_skip + len; v->fe_busy = 1;
            fill_fifo_run(v);
        }
        wreg(v, d, addr + delta);                                  /* D = startadres + S1 (ketenen) */
    } else {
        trap(v, i);
    }

    v->commit_store = 0;
    if (v->status == VRT_TRAP) return VRT_TRAP;
    v->pc = next; v->npc = after;
    v->instret++; v->cycles++; v->timer++;
    return v->status = VRT_RUN;
}

void vrt_set_pc(vrt_t *v, uint32_t pc) { v->pc = pc; v->npc = pc + 4; v->ir_valid = 0; }
int vrt_run(vrt_t *v, uint64_t max) {
    int s = VRT_RUN;
    for (uint64_t n = 0; n < max; n++) {
        if (v->held) return v->status = VRT_HELD;
        s = vrt_step(v);
        if (s != VRT_RUN) return s;
    }
    return s;
}

/* ---------------------------------------------------------------- host-I/O [S] tabel 5.2 */
uint32_t vrt_io_read(vrt_t *v, uint32_t port, int size) {
    if (port >= 0xB0 && port < 0xC0) return dac_r(v, port & 15);
    if (port >= 0x80 && port < 0xA0) { uint32_t x = v->crtc[(port - 0x80) >> 2] >> 8 * (port & 3); return size == 4 ? x : x & ((1u << 8 * size) - 1); }
    switch (port) {
    case 0x00: case 0x04: case 0x08: case 0x0C: {
        if (!v->fout_cnt) { v->intr |= INTR_FIFOERR; return 0xFFFFFFFFu; }
        uint32_t x = v->fout[v->fout_head]; v->fout_head = (v->fout_head + 1) % VRT_FIFO_OUT; v->fout_cnt--;
        return bswap_mode(x, (int)(port >> 2));
    }
    case 0x40: return VRT_FIFO_IN - v->fin_cnt;
    case 0x41: return v->fout_cnt;
    case 0x42: return (v->comm & 15) | (v->flag & 0xF0);         /* SysStatus | RISCStatus [S] 5.3 */
    case 0x43: return v->memendian;
    case 0x44: return v->intr;
    case 0x46: return v->intren;
    case 0x48: return v->debug;
    case 0x49: return v->lowwater;
    case 0x4A: {                                                 /* [S] 5.9 */
        int in = v->status == VRT_STALL_FIFO_IN, out = v->status == VRT_STALL_FIFO_OUT, fi = !v->fe_busy;
        return (v->halted ? 1u : 0) | (v->held ? 2u : 0) | 4u | (fi ? 8u : 0) | (in ? 16u : 0) | (out ? 32u : 0)
             | ((v->halted || v->held || in || out) && fi ? 0x80u : 0);
    }
    case 0x60: return v->stateindex;
    case 0x64: {                                                 /* [S] tabel 10 */
        uint32_t ir = v->ir_valid ? v->ir : vrt_mem_r(v, v->pc, 4);
        unsigned r = resolve(v, FS1(ir));
        switch (v->stateindex) {
        case 128: return ir;
        case 129: return v->pc;
        case 130: return rreg(v, r == 32 || r == 33 ? r + 8 : r);   /* S1-operand, zonder de FIFO leeg te halen */
        default: return pe_state(v, v->stateindex);
        }
    }
    case 0x72: return v->mode;
    default: return 0;
    }
}
void vrt_io_write(vrt_t *v, uint32_t port, uint32_t val, int size) {
    if (port >= 0xB0 && port < 0xC0) { dac_w(v, port & 15, (uint8_t)val); return; }
    if (port >= 0x80 && port < 0xA0) {
        unsigned n = (port - 0x80) >> 2, h = 8 * (port & 3); uint32_t m = (size == 4 ? ~0u : (1u << 8 * size) - 1) << h;
        crtc_w(v, n, ((n == 2 ? v->crtc_horz : n == 4 ? v->crtc_fbb : v->crtc[n]) & ~m) | (val << h & m)); return;
    }
    switch (port) {
    case 0x00: case 0x04: case 0x08: case 0x0C:
        if (v->fin_cnt >= VRT_FIFO_IN) { v->intr |= INTR_FIFOERR; break; }
        v->fin[(v->fin_head + v->fin_cnt) % VRT_FIFO_IN] = bswap_mode(val, (int)(port >> 2)); v->fin_cnt++;
        if (v->status == VRT_STALL_FIFO_IN) v->status = VRT_RUN;
        break;
    case 0x42: v->comm = (v->comm & 0xF0) | (val & 0x0F); break;
    case 0x43: v->memendian = (v->memendian & 0x80) | (val & 0x03); break;
    case 0x44: v->intr &= ~val; if (val & INTR_RISC) v->flag &= ~1u; break;   /* wist ook SignalSys */
    case 0x46: v->intren = (uint16_t)val; break;
    case 0x48:
        if ((val & DBG_SOFTRESET) && !(v->debug & DBG_SOFTRESET)) vrt_reset(v, 0);
        v->debug = (uint8_t)(val & ~DBG_STEP);
        if ((val & DBG_HOLD) && !v->held) v->intr |= INTR_IDLE;  /* [S] 5.7 */
        v->held = (val & DBG_HOLD) ? 1 : 0;
        if (!v->held && v->status == VRT_HELD) v->status = VRT_RUN;
        if ((val & DBG_STEP) && v->held) vrt_step(v);            /* StepRISC: één instructie */
        break;
    case 0x49: v->lowwater = val & 31; break;
    case 0x60: v->stateindex = val & 0xFF; break;
    case 0x64: if (v->held) { v->ir = val; v->ir_valid = 1; } break;   /* vervangt de gedecodeerde instructie [S] 5.2;
                                                                        * [A] de pc loopt bij de stap gewoon door */
    case 0x72: v->mode = (uint8_t)val; break;
    default: break;
    }
}

/* ---------------------------------------------------------------- disassembler */
const char *vrt_regname(unsigned idx) {
    static char buf[8][12]; static int n;
    char *b = buf[n++ & 7];
    idx &= 255;
    if (idx < 32) return KN[idx];
    static const char *sp[] = { "swfifo","fifo","seed","seg","scale","flag","clip","timer","drawctl","npfifo","%42","%43","%44","%45","winclip","riscintr" };
    if (idx < 48) return sp[idx - 32];
    if (idx == 56) return "msk12";
    if (idx == 57) return "msk11";
    if (idx >= 64 && idx < 128) { snprintf(b, 12, "s%u[%u]", (idx >> 4) & 3, idx & 15); return b; }
    if (idx == 252) return "sp";
    if (idx == 253) return "ira";
    if (idx == 254) return "ra";
    if (idx == 255) return "fp";
    snprintf(b, 12, "%%%u", idx); return b;
}

void vrt_disasm(uint32_t i, uint32_t pc, char *o, size_t n) {
    static const char *alu[16] = { "add","sub","andn","subf","and","or","nor","xor","mul","mulsr8","mulsr16","mulsr24","mulsr32","mulsr31","clip","f2i" };
    static const char *g4[16] = { "addif","subif","seedsr","subfif","rotr","sl","asr","sr","slt","sltu","seq","addsl8","min","max","sprii","spri" };
    static const char *g5[16] = { 0,0,"abs","seedsr","rotr","sl","asr","sr","slt","sltu","seq",0,"min","max","at","spr" };
    static const char *br[6] = { "bez","bnez","bgez","blz","bgz","blez" };
    static const char *ld[8] = { "lb","lh","lw","pre","lv","lvra","li","lui" };
    static const char *st[8] = { "sb","sh","sw",0,"sv","sy","scr","scb" };
    static const char *stp[16] = { "step x/y","step q","step r/v","step i/u","step f","step g/b","step z/a","step cnt",
                                   "stepv xy","stepv qu","stepv rv","stepv iv","stepv zv","stepv gb","stepv za","stepv cnt" };
    unsigned op = OP(i), d = FD(i), s2 = FS2(i), s1 = FS1(i);
    #define R(x) vrt_regname(x)
    if (op < 0x10) { if (op == 0x0E) snprintf(o, n, "clip %s, #%u", R(s2), s1); else snprintf(o, n, "%s %s, %s, #%u", alu[op], R(d), R(s2), s1); }
    else if (op < 0x20) { if (op == 0x1E) snprintf(o, n, "clip %s, %s", R(s2), R(s1)); else snprintf(o, n, "%s %s, %s, %s", alu[op & 15], R(d), R(s2), R(s1)); }
    else if (op < 0x40) snprintf(o, n, "%s%s %s, %s, %s", alu[op & 15], op >= 0x30 ? "vs" : "v", R(d), R(s2), R(s1));
    else if (op < 0x50) {
        if (op == 0x4E) snprintf(o, n, "sprii spr%u, #0x%04x", s1, (i >> 8) & 0xFFFF);
        else if (op == 0x4F) snprintf(o, n, "spri spr%u, %s", s1, R(s2));
        else snprintf(o, n, "%s %s, %s, #%u", g4[op & 15], R(d), R(s2), s1);
    } else if (op < 0x60) {
        const char *m = g5[op & 15];
        if (!m) snprintf(o, n, ".word 0x%08x", i);
        else if (op == 0x52) snprintf(o, n, "abs %s, %s", R(d), R(s1));
        else if (op == 0x5F) snprintf(o, n, "spr (%s), %s", R(s1), R(s2));
        else snprintf(o, n, "%s %s, %s, %s", m, R(d), R(s2), R(s1));
    } else if (op <= 0x65) snprintf(o, n, "%s %s, 0x%08x", br[op - 0x60], R(s1), pc + 4 + (sext((i >> 8) & 0xFFFF, 16) << 2));
    else if (op == 0x68 || op == 0x6A) snprintf(o, n, "%s 0x%08x", op == 0x68 ? "rjmp" : "rjmpl", pc + 4 + (sext(i & 0xFFFFFF, 24) << 2));
    else if (op == 0x6B) snprintf(o, n, "getpc %s", R(d));
    else if (op == 0x6C || op == 0x6E) snprintf(o, n, "%s 0x%08x", op == 0x6C ? "jmp" : "jmpl", sext((i & 0xFFFFFF) << 2, 26));
    else if (op == 0x6D) snprintf(o, n, "halt 0x%x", i & 0xFFFFFF);
    else if (op == 0x6F) snprintf(o, n, "jmprl %s, (%s)", R(d), R(s1));
    else if (op >= 0x70 && op <= 0x77) {
        if (op == 0x76 || op == 0x77) snprintf(o, n, "%s %s, #0x%04x", ld[op & 7], R(d), i & 0xFFFF);
        else if (op == 0x73) snprintf(o, n, "pre %u(%s)", s2, R(s1));
        else snprintf(o, n, "%s %s, %u(%s)", ld[op & 7], R(d), s2, R(s1));
    } else if (op >= 0x78 && op <= 0x7F && st[op & 7]) snprintf(o, n, "%s %u(%s), %s", st[op & 7], d, R(s1), R(s2));
    else if (op >= 0xC0 && op <= 0xC3) { static const char *u[4] = { "getxy","getyx","getra","getgb" }; snprintf(o, n, "%s %s, %s", u[op & 3], R(d), R(s1)); }
    else if (op == 0xC4) snprintf(o, n, "sort %s, %s, %s", R(d), R(s2), R(s1));
    else if (op >= 0xD0 && op <= 0xDF) snprintf(o, n, "%s %s, %s, %s", stp[op & 15], R(d), R(s2), R(s1));
    else if (op == 0xFE) snprintf(o, n, "tri %s, %s, %s", R(d), R(s2), R(s1));
    else if (op >= 0xE7 && op <= 0xEF) {
        static const char *fl[9] = { "mbltfo","fill","mbrush","mblt","mbltf","cbrush8","cbrush16","cbrush32","cbltf" };
        snprintf(o, n, "%s %s, %s, %s", fl[op - 0xE7], R(d), R(s2), R(s1)); }
    else if (op == 0xE0 || op == 0xE1 || op == 0xE4 || op == 0xE5) {
        static const char *dp[6] = { "drawp","rdrawp",0,0,"drawpxy","rdrawpxy" }; snprintf(o, n, "%s %s, %s, %s", dp[op & 7], R(d), R(s2), R(s1)); }
    else if ((op >= 0xF0 && op <= 0xF3) || (op >= 0xF8 && op <= 0xFD)) {
        int k = (op <= 0xF3) ? 1 + ((op & 3) >> 1) : 3 + (((op & 7) - 0) >> 1);
        snprintf(o, n, "%sdraw%d %s, %s, %s", (op & 1) ? "r" : "", k, R(d), R(s2), R(s1)); }
    else snprintf(o, n, ".word 0x%08x  ; onbekend/niet gedocumenteerd", i);
    #undef R
}
