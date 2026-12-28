// SPDX-License-Identifier: GPL-2.0-or-later
/* GLQuake op een kale RISC-V: beeldkant voor de Verite. GPL-2.0-or-later, omdat het bij de bron van Quake hoort.
 * -bewaar N: van elk N-de beeld gaan het geheugen van de kaart en de opdrachten naar de host; riscv/speel.py laat vemu ze tekenen. */
#include "quakedef.h"
#include "bord.h"
#include "gl_verite.h"
viddef_t vid; unsigned short d_8to16table[256]; unsigned d_8to24table[256]; unsigned char d_15to8table[65536];
int texture_mode = GL_LINEAR, texture_extension_number = 1; float gldepthmin, gldepthmax; cvar_t gl_ztrick = {"gl_ztrick", "0"};
const char *gl_vendor = "vemu", *gl_renderer = "Verite V2200", *gl_version = "1.1", *gl_extensions = "";
qboolean isPermedia = false, gl_mtexable = false, scr_skipupdate; glvert_t glv; static int elk; int vid_beeld;
void D_BeginDirectRect(int x, int y, byte *b, int w, int h) {}
void D_EndDirectRect(int x, int y, int w, int h) {}
qboolean VID_Is8bit(void) { return false; }
void VID_ShiftPalette(unsigned char *p) {}
void VID_SetPalette(unsigned char *p) { int i; for (i = 0; i < 256; i++, p += 3) d_8to24table[i] = 255u << 24 | p[0] | p[1] << 8 | p[2] << 16; d_8to24table[255] &= 0xffffff; }
void VID_Shutdown(void) {}
void VID_Init(unsigned char *p) {
    int b = 640, h = 480, i;
    if ((i = COM_CheckParm("-width"))) b = Q_atoi(com_argv[i + 1]);
    if ((i = COM_CheckParm("-height"))) h = Q_atoi(com_argv[i + 1]);
    if ((i = COM_CheckParm("-bewaar"))) elk = Q_atoi(com_argv[i + 1]);
    Cvar_RegisterVariable(&gl_ztrick); vid.width = b; vid.height = h; vid.conwidth = 320; vid.conheight = 200; vid.rowbytes = vid.conrowbytes = b; vid.maxwarpwidth = 320; vid.maxwarpheight = 200;
    vid.aspect = (float)h / b * (320.0 / 240.0); vid.numpages = 2; vid.colormap = host_colormap; vid.fullbright = 256 - LittleLong(*((int *)vid.colormap + 2048));
    gv_begin(b, h); glEnable(GL_TEXTURE_2D); glCullFace(GL_FRONT); glEnable(GL_ALPHA_TEST); glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA); glTexEnvf(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE); VID_SetPalette(p);
}
void GL_BeginRendering(int *x, int *y, int *b, int *h) { *x = *y = 0; *b = vid.width; *h = vid.height; gv_beeld_begin(); Sbar_Changed(); }
void GL_EndRendering(void) {
    char naam[32]; gv_beeld_klaar();
    if (elk && vid_beeld % elk == 0) {
        static unsigned kop[4]; kop[0] = vid.width; kop[1] = vid.height; kop[2] = gv_adres(); kop[3] = gv_woorden();
        sprintf(naam, "gl%05d.kop", vid_beeld); bord_bewaar(naam, kop, 16); sprintf(naam, "gl%05d.mem", vid_beeld); bord_bewaar(naam, (void *)(VRT_MEM + 0x100000), gv_tel.geheugen - 0x100000); sprintf(naam, "gl%05d.fifo", vid_beeld); bord_bewaar(naam, (void *)VRT_FIFO, 4 * gv_woorden());
    }
    gv_wissel(); vid_beeld++;
}
void vid_verslag(void) {
    double n = gv_tel.beelden ? gv_tel.beelden : 1;
    printf("per beeld: %.0f woorden (hoogstens %u), %.0f hoekpunten, %.0f driehoeken, %.0f achterkanten, %.0f keer binden, %.0f kB textuur, %.2f miljoen pixels; %.2f MB in de kaart\n", gv_tel.woorden / n, gv_max, gv_tel.punten / n,
        gv_tel.driehoeken / n, gv_tel.achterkant / n, gv_tel.binden / n, gv_tel.texbytes / n / 1024, gv_tel.pixels / n / 1e6, gv_tel.geheugen / 1048576.0);
}
unsigned vid_som(void) { unsigned s = 0, *w = (unsigned *)VRT_FIFO; int i, n = gv_woorden(); for (i = 0; i < n; i++) s = s * 31 + w[i]; return s; }
