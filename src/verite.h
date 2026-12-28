/* verite.h - emulator van de RISC-kern van de Rendition Vérité V2100/V2200.
 *
 * Gebaseerd op "V2200 Integrated 3D/2D/Video Accelerator - Technical Specifications
 * (including RISC programming)", Rendition 1159-001 RevB 1/98. Wat uit de
 * specificatie komt en wat een aanname is, staat in SPEC_NOTES.md.
 */
#ifndef VERITE_H
#define VERITE_H
#include <stdint.h>
#include <stdio.h>

#define VRT_ROM_BASE   0xFFFE0000u
#define VRT_ROM_SIZE   0x20000u          /* 128 KB BIOS-ROM */
#define VRT_RESET_PC   0xFFFFFFF0u
#define VRT_FIFO_IN    32
#define VRT_FIFO_OUT   8
#define VRT_FIFO_OUT_FULL 6              /* RISC ziet de uitvoer-FIFO vol bij 6 */

enum { VRT_RUN = 0, VRT_STALL_FIFO_IN, VRT_STALL_FIFO_OUT, VRT_HALTED, VRT_HELD, VRT_TRAP };

typedef struct {
    float xtop, ytop, xmid, ymid, ybot;  /* 16.16 omgerekend */
    uint32_t raw[48];                    /* %128..%175 zoals bij 'tri' */
    uint32_t drawctl;
} vrt_tri_t;

typedef struct vrt {
    uint32_t gpr[128];                   /* %128..%255 */
    uint32_t tri[48];                    /* schaduwregisters van de driehoeksengine: a0-a31, q0-q15 [S] 2.10 */
    uint32_t pc, npc;                    /* huidige en volgende pc (delay slot) */
    uint8_t *mem; uint32_t memsize;      /* lokaal geheugen, big-endian */
    uint8_t rom[VRT_ROM_SIZE];

    uint32_t fin[VRT_FIFO_IN];  int fin_head, fin_cnt;
    uint32_t fout[VRT_FIFO_OUT]; int fout_head, fout_cnt;

    uint32_t seg, flag, clip, timer, drawctl, riscintr, scale, seed, seedidx;
    uint32_t spr[128];                   /* Pixel Engine-registers */
    uint32_t shadow[16];                 /* ruwe step-waarden (debug) */
    uint32_t pe_x, pe_y, pe_u, pe_v, pe_cnt; int pe_xdir;   /* Pixel Engine-schaduwregisters */
    uint32_t pe_z, pe_f; int pe_zovf;    /* Z (21.11), mistfactor (16.16), Z-overloop */
    int pe_udir, pe_vdir;
    /* Fill Engine: lopende overdracht uit de FIFO */
    int fe_busy, fe_bpp, fe_key; unsigned fe_op;
    uint32_t fe_addr, fe_wmask, fe_fg, fe_bg, fe_skip, fe_pos, fe_end, fe_word;

    /* host-zichtbare I/O-registers */
    uint8_t  comm, memendian, debug, mode;
    uint16_t intr, intren;
    uint32_t stateindex, ir; int ir_valid;   /* StateData schrijft het decodeer-instructieregister */
    int lowwater;
    uint8_t dac[16], palet[768]; int dac_w, dac_r;   /* 0xB0-0xBF en de kleurentabel [S] 7 */
    uint32_t crtc[8], crtc_horz, crtc_fbb; int vblank;   /* 0x80-0x9C [S] 5.14; crtc_horz en crtc_fbb wachten op CRTCVert en FrameBaseA */

    int halted, held, status;            /* status = laatste VRT_* */
    uint32_t halt_cause, trap_op, trap_pc;
    uint64_t cycles, instret, draws, tris, fills, pixels, unimpl;
    uint32_t op_hist[256];

    FILE *trace;                         /* instructietrace (of NULL) */
    FILE *trilog;                        /* driehoekenlog (of NULL) */
    FILE *commit;                        /* logboek om de RTL mee te vergelijken (of NULL), zie rtl/README.md */
    int commit_store;                    /* log: 1 = store-instructie (B), 0 = tri (X), 2 = al gelogd (V, W), 3 = draw1-5 (W), 4 = Z (D) */
    int strict;                          /* 1 = stoppen bij onbekende opcode */
    const char *(*symname)(uint32_t addr, uint32_t *off);   /* optioneel: symbolen voor de trace */
} vrt_t;

vrt_t *vrt_new(uint32_t memsize);
void   vrt_free(vrt_t *v);
void   vrt_reset(vrt_t *v, int hard);
int    vrt_step(vrt_t *v);               /* voert één instructie uit, geeft VRT_* terug */
void   vrt_set_pc(vrt_t *v, uint32_t pc); /* hulpfunctie van de emulator, geen hardware */
int    vrt_run(vrt_t *v, uint64_t max);  /* tot halt/stall/trap of max instructies */

/* host-kant (PCI I/O-poorten, offsets uit tabel 5.2) */
uint32_t vrt_io_read(vrt_t *v, uint32_t port, int size);
void     vrt_io_write(vrt_t *v, uint32_t port, uint32_t val, int size);

void     vrt_vsync(vrt_t *v, int blank);  /* 1 = begin, 0 = einde van de verticale onderdrukking: zet FrameSwitched en FrameDisplayed */

/* geheugen (vanuit RISC- of host-perspectief) */
uint32_t vrt_mem_r(vrt_t *v, uint32_t addr, int size);
void     vrt_mem_w(vrt_t *v, uint32_t addr, uint32_t val, int size);

/* disassembler: schrijft één instructie als tekst */
void vrt_disasm(uint32_t insn, uint32_t pc, char *out, size_t n);
const char *vrt_regname(unsigned idx);
#endif
