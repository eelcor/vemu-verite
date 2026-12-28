// SPDX-License-Identifier: GPL-2.0-or-later
/* GLQuake voor DOS op de Vérité: beeldkant. GPL-2.0-or-later, omdat het bij de bron van Quake hoort. */
#include "quakedef.h"
#include "gl_verite.h"
#include "vrt_dos.h"
unsigned _stklen = 2 << 20;                                             /* R_TranslatePlayerSkin zet 512 KB op de stapel, evenveel als DJGPP standaard geeft */
viddef_t vid; unsigned short d_8to16table[256]; unsigned d_8to24table[256]; unsigned char d_15to8table[65536];
int texture_mode = GL_LINEAR, texture_extension_number = 1; float gldepthmin, gldepthmax; cvar_t gl_ztrick = {"gl_ztrick", "0"};
const char *gl_vendor = "vemu", *gl_renderer = "Verite V2200", *gl_version = "1.1", *gl_extensions = "";
qboolean isPermedia = false, gl_mtexable = false, scr_skipupdate; glvert_t glv; static int vooruit = 1, stop;
void D_BeginDirectRect(int x, int y, byte *b, int w, int h) {}
void D_EndDirectRect(int x, int y, int w, int h) {}
qboolean VID_Is8bit(void) { return false; }
void VID_ShiftPalette(unsigned char *p) {}
void VID_SetPalette(unsigned char *p) { int i; for (i = 0; i < 256; i++, p += 3) d_8to24table[i] = 255u << 24 | p[0] | p[1] << 8 | p[2] << 16; d_8to24table[255] &= 0xffffff; }
/* -toestand: de registers van de Pixel Engine achter GLV.TXT zetten, om naast die van vemu te leggen */
void VID_Shutdown(void) {
    if (COM_CheckParm("-toestand")) { uint32_t u[40]; int i; FILE *f = fopen("GLV.TXT", "a"); vrt_toestand(u); if (f) { for (i = 0; i < 40; i++) fprintf(f, "%d:%x%s", i, u[i], i % 10 == 9 ? "\n" : " "); fclose(f); } }
    vrt_dicht();
}
/* -stop: na een timedemo de meting achter GLV.TXT zetten en stoppen; Quake laat bij het afsluiten zijn eigen scherm zien */
static void meting(void) {
    double n = gv_tel.beelden ? gv_tel.beelden : 1, t = realtime - cls.td_starttime; int b = host_framecount - cls.td_startframe - 1; FILE *f = fopen("GLV.TXT", "a"); if (!f) return;
    fprintf(f, "%dx%d: %d beelden in %.1f s = %.1f per seconde; per beeld %.0f woorden, %.0f hoekpunten, %.0f driehoeken, %.0f kB textuur, %.2f miljoen pixels; FIFO %.0f keer gelezen, %.0f keer vol, %.0f keer op een beeld gewacht; %.1f van %d MB op de kaart, %.1f MB texturen, %.1f per beeld gewisseld\n",
        vid.width, vid.height, b, t, b / t, vrt_wacht.woorden / n, gv_tel.punten / n, gv_tel.driehoeken / n, gv_tel.texbytes / n / 1024, gv_tel.pixels / n / 1e6, vrt_wacht.gelezen / n, vrt_wacht.vol / n, vrt_wacht.beeld / n, gv_tel.geheugen / 1048576.0, gv_mb, gv_tel.texturen / 1048576.0, gv_tel.weggezet / n);
    fclose(f);
}
void VID_Init(unsigned char *p) {
    int b = 640, h = 480, i; float g = 0.7;                             /* zoals GLQuake zelf: donkere kleuren lichter; -gamma 1 is ongewijzigd */
    if ((i = COM_CheckParm("-width"))) { b = Q_atoi(com_argv[i + 1]); h = b * 3 / 4; if (b == 320) h = 200; }
    if ((i = COM_CheckParm("-height"))) h = Q_atoi(com_argv[i + 1]);
    if ((i = COM_CheckParm("-gamma"))) g = Q_atof(com_argv[i + 1]);
    if (COM_CheckParm("-samen")) vooruit = 0;                           /* elk beeld op de chip wachten, om te meten */
    stop = COM_CheckParm("-stop");                                      /* klaar na een timedemo */
    for (i = 0; i < 768; i++) { float f = pow((p[i] + 1) / 256.0, g) * 255 + 0.5; p[i] = f < 0 ? 0 : f > 255 ? 255 : f; }
    Cvar_RegisterVariable(&gl_ztrick); vid.width = b; vid.height = h; vid.conwidth = 320; vid.conheight = 200; vid.rowbytes = vid.conrowbytes = b; vid.maxwarpwidth = 320; vid.maxwarpheight = 200;
    vid.aspect = (float)h / b * (320.0 / 240.0); vid.numpages = 2; vid.colormap = host_colormap; vid.fullbright = 256 - LittleLong(*((int *)vid.colormap + 2048));
    vrt_open(b, h); if ((i = COM_CheckParm("-kaart"))) { int m = Q_atoi(com_argv[i + 1]); if (m >= 4 && m < gv_mb) gv_mb = m; } gv_begin(b, h);
    if (gv_over() < 512 << 10) Sys_Error("%dx%d past niet op een kaart van %d MB", b, h, gv_mb);
    glEnable(GL_TEXTURE_2D); glCullFace(GL_FRONT); glEnable(GL_ALPHA_TEST); glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA); glTexEnvf(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE); VID_SetPalette(p);
}
void GL_BeginRendering(int *x, int *y, int *b, int *h) { *x = *y = 0; *b = vid.width; *h = vid.height; gv_beeld_begin(); Sbar_Changed(); }
void GL_EndRendering(void) { gv_beeld_klaar(); gv_wissel(); vrt_beeld(vooruit); if (stop) { if (cls.timedemo) stop = -1; else if (stop < 0) { meting(); Sys_Quit(); } } }
