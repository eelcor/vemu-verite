// SPDX-License-Identifier: GPL-2.0-or-later
/* Quake op een kale RISC-V: beeld van de gewone tekenroutines (8 bits). GPL-2.0-or-later. Met -bewaar N gaat elk N-de beeld als PPM naar de host. */
#include "quakedef.h"
#include "d_local.h"
#include "bord.h"
viddef_t vid; unsigned short d_8to16table[256]; unsigned d_8to24table[256];
static byte palet[768], *ppm; static int elk; int vid_beeld;
void VID_SetPalette(unsigned char *p) { memcpy(palet, p, 768); }
void VID_ShiftPalette(unsigned char *p) { VID_SetPalette(p); }
void VID_Init(unsigned char *p) {
    int b = 320, h = 200, i, n;
    if ((i = COM_CheckParm("-width"))) b = Q_atoi(com_argv[i + 1]);
    if ((i = COM_CheckParm("-height"))) h = Q_atoi(com_argv[i + 1]);
    if ((i = COM_CheckParm("-bewaar"))) elk = Q_atoi(com_argv[i + 1]);
    vid.width = vid.conwidth = vid.rowbytes = vid.conrowbytes = b; vid.height = vid.conheight = h; vid.maxwarpwidth = WARP_WIDTH; vid.maxwarpheight = WARP_HEIGHT;
    vid.aspect = (float)h / b * (320.0 / 240.0); vid.numpages = 1; vid.colormap = host_colormap; vid.fullbright = 256 - LittleLong(*((int *)vid.colormap + 2048));
    vid.buffer = vid.conbuffer = vid.direct = malloc(b * h); d_pzbuffer = malloc(b * h * 2); n = D_SurfaceCacheForRes(b, h); D_InitCaches(malloc(n), n); ppm = malloc(b * h * 3 + 32); VID_SetPalette(p);
}
void VID_Shutdown(void) {}
void VID_Update(vrect_t *r) {
    char naam[32]; int i, n; byte *d;
    if (elk && vid_beeld % elk == 0) { n = sprintf((char *)ppm, "P6 %d %d 255\n", vid.width, vid.height); d = ppm + n; for (i = 0; i < vid.width * vid.height; i++, d += 3) memcpy(d, palet + 3 * vid.buffer[i], 3); sprintf(naam, "beeld%05d.ppm", vid_beeld); bord_bewaar(naam, ppm, d - ppm); }
    vid_beeld++;
}
void D_BeginDirectRect(int x, int y, byte *b, int w, int h) {}
void D_EndDirectRect(int x, int y, int w, int h) {}
void vid_verslag(void) { printf("%d beelden\n", vid_beeld); }
unsigned vid_som(void) { unsigned s = 0; int i; for (i = 0; i < vid.width * vid.height; i++) s = s * 31 + vid.buffer[i]; return s; }
