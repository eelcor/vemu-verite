// SPDX-License-Identifier: GPL-2.0-or-later
/* GLQuake voor DOS op de Voodoo 2 met onze eigen tekenlaag: beeldkant. GPL-2.0-or-later, omdat het bij de bron van Quake hoort. */
#include "quakedef.h"
#include "gl_voodoo2.h"
#include "v2_dos.h"
unsigned _stklen = 2 << 20;                                             /* R_TranslatePlayerSkin zet 512 KB op de stapel, evenveel als DJGPP standaard geeft */
viddef_t vid; unsigned short d_8to16table[256]; unsigned d_8to24table[256]; unsigned char d_15to8table[65536];
int texture_mode = GL_LINEAR, texture_extension_number = 1; float gldepthmin, gldepthmax; cvar_t gl_ztrick = {"gl_ztrick", "0"};
const char *gl_vendor = "vemu", *gl_renderer = "Voodoo 2", *gl_version = "1.1", *gl_extensions = "GL_SGIS_multitexture";
qboolean isPermedia = false, gl_mtexable = true, scr_skipupdate; glvert_t glv; static int stop; static v2_tel_t eerst; static unsigned long long klok0;
#ifdef __riscv
unsigned long long bord_klok(void);
#define klok bord_klok
#else
static unsigned long long klok(void) { unsigned long long k; __asm__ volatile("rdtsc" : "=A"(k)); return k; }
#endif
void D_BeginDirectRect(int x, int y, byte *b, int w, int h) {}
void D_EndDirectRect(int x, int y, int w, int h) {}
qboolean VID_Is8bit(void) { return false; }
void VID_ShiftPalette(unsigned char *p) {}
void VID_SetPalette(unsigned char *p) { int i; for (i = 0; i < 256; i++, p += 3) d_8to24table[i] = 255u << 24 | p[0] | p[1] << 8 | p[2] << 16; d_8to24table[255] &= 0xffffff; }
void VID_Shutdown(void) { v2_dicht(); }
/* -stop: na een timedemo de meting achter GL2.TXT zetten en stoppen */
static void meting(void) {
    v2_tel_t *e = &v2_tel; double n = e->beelden - eerst.beelden, t = realtime - cls.td_starttime; int b = host_framecount - cls.td_startframe - 1; double ms = (klok() - klok0) / (t * 1000) * n; FILE *f = fopen("GL2.TXT", "a"); if (!f) return;     /* klokslagen per milliseconde, keer het aantal beelden */
#define P(x) ((e->x - eerst.x) / n)
    fprintf(f, "%dx%d%s%s: %d beelden in %.1f s = %.1f per seconde; per beeld %.0f hoekpunten, %.0f driehoeken (de Verite niet meegeteld), %.0f muren door de processor, %.0f door de Verite (%.0f woorden, %.0f keer leeg), %.0f kB textuur, %.1f geladen, %.1f weggezet, ms: %.1f wachten op de rij, %.1f op de wissel, %.1f muren, waarvan %.1f Verite\n",
        vid.width, vid.height, vrt_mb ? ", met Verite" : "", v2_terugslag ? "" : ", zonder terugslag", b, t, b / t, P(hoekpunten), P(driehoeken), P(muren), P(vrt_muren), P(vrt_woorden), P(vrt_leeg), P(texbytes) / 1024, P(geladen), P(gewisseld), (e->t_rij - eerst.t_rij) / ms, (e->t_wissel - eerst.t_wissel) / ms, (e->t_muur - eerst.t_muur) / ms, (e->t_vrt - eerst.t_vrt) / ms);
    fclose(f);
}
void VID_Init(unsigned char *p) {
    int b = 640, h, i, mb = 0; float g = 0.77;                          /* de gammatabel van de kaart staat recht; -gamma 1 is ongewijzigd */
    if ((i = COM_CheckParm("-width"))) b = Q_atoi(com_argv[i + 1]);
    if (b != 512 && b != 640) Sys_Error("kies -width 512 of 640"); h = b * 3 / 4;
    if ((i = COM_CheckParm("-gamma"))) g = Q_atof(com_argv[i + 1]);
    if (COM_CheckParm("-los")) v2_terugslag = 0;                        /* niet op de terugslag wachten, om te meten */
    if (COM_CheckParm("-verite")) mb = 16;                              /* de Verite rekent de muren uit; -kaart 4: doen alsof hij 4 MB heeft */
    if (mb && (i = COM_CheckParm("-kaart"))) mb = Q_atoi(com_argv[i + 1]);
    stop = COM_CheckParm("-stop");                                      /* klaar na een timedemo */
    for (i = 0; i < 768; i++) { float f = pow((p[i] + 1) / 256.0, g) * 255 + 0.5; p[i] = f < 0 ? 0 : f > 255 ? 255 : f; }
    Cvar_RegisterVariable(&gl_ztrick); vid.width = b; vid.height = h; vid.conwidth = 320; vid.conheight = 200; vid.rowbytes = vid.conrowbytes = b; vid.maxwarpwidth = 320; vid.maxwarpheight = 200;
    vid.aspect = (float)h / b * (320.0 / 240.0); vid.numpages = 2; vid.colormap = host_colormap; vid.fullbright = 256 - LittleLong(*((int *)vid.colormap + 2048));
    v2_open(b, h, mb); qglMTexCoord2fSGIS = (void *)glMTexCoord2f; qglSelectTextureSGIS = (void *)glKiesTextuur;
    glEnable(GL_TEXTURE_2D); glCullFace(GL_FRONT); glEnable(GL_ALPHA_TEST); glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA); glTexEnvf(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE); VID_SetPalette(p);
}
void GL_BeginRendering(int *x, int *y, int *b, int *h) { *x = *y = 0; *b = vid.width; *h = vid.height; Sbar_Changed(); }
void GL_EndRendering(void) {
    v2_wissel(); if (cls.timedemo ? host_framecount <= cls.td_startframe + 1 : stop >= 0) { eerst = v2_tel; klok0 = klok(); }
    if (stop) { if (cls.timedemo) stop = -1; else if (stop < 0) { meting(); Sys_Quit(); } }
}
