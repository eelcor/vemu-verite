// SPDX-License-Identifier: GPL-2.0-or-later
/* Quake op een kale RISC-V: systeemdeel. GPL-2.0-or-later, omdat het bij de bron van Quake hoort. */
#include "quakedef.h"
#include "bord.h"
#ifdef BORD_1768
#include "bord_1768.h"
#endif
qboolean isDedicated; static double mips = 100e6;                /* de klok loopt op uitgevoerde instructies: zoveel per seconde */
static struct { const byte *p; int n, plek; } h[16];
int Sys_FileOpenRead(char *naam, int *hndl) { const void *p; int i, n = bord_bestand(naam, &p); *hndl = -1; if (n < 0) return -1; for (i = 1; i < 16; i++) if (!h[i].p) { h[i].p = p; h[i].n = n; h[i].plek = 0; *hndl = i; return n; } Sys_Error("te veel bestanden"); return -1; }
int Sys_FileOpenWrite(char *naam) { return -1; }
void Sys_FileClose(int i) { if (i > 0) h[i].p = 0; }
void Sys_FileSeek(int i, int p) { h[i].plek = p; }
int Sys_FileRead(int i, void *d, int n) { memcpy(d, h[i].p + h[i].plek, n); h[i].plek += n; return n; }
int Sys_FileWrite(int i, void *d, int n) { return n; }
int Sys_FileTime(char *naam) { const void *p; return bord_bestand(naam, &p) < 0 ? -1 : 1; }
void Sys_mkdir(char *p) {}
void Sys_MakeCodeWriteable(unsigned long a, unsigned long n) {}
#ifdef BORD_1768
void VID_Shutdown(void); void bord_stil(void) { VID_Shutdown(); }     /* voor elk einde: het beeld terug naar tekst */
#endif
void Sys_Error(char *f, ...) { va_list a; va_start(a, f); printf("Sys_Error: "); vprintf(f, a); printf("\n"); exit(1); }
void Sys_Printf(char *f, ...) { va_list a; va_start(a, f); vprintf(f, a); va_end(a); }
#ifdef BORD_1768
static void vid_verslag(void) {}                                     /* vid_vrt.c meldt zelf */
unsigned vid_som(void) { return 0; }
#else
void vid_verslag(void);
unsigned vid_som(void);
#endif
void Sys_Quit(void) { vid_verslag(); printf("KLAAR na %u miljoen instructies\n", (unsigned)(bord_tel() / 1000000)); exit(0); }
static double vast;                                              /* -vast: elk beeld duurt 1/60 s, zodat twee machines hetzelfde spelen */
#ifdef BORD_1768
double Sys_FloatTime(void) { return vast > 0 ? vast : bord_us() * 1e-6; }
/* toetsen: scancodes van set 1, zoals de host ze stuurt; de grijze toetsen (na E0) krijgen dezelfde betekenis als die op het cijferblok, zoals Quake voor DOS doet */
static const byte codes[128] = {
    0, 27, '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '=', K_BACKSPACE, K_TAB, 'q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p', '[', ']', K_ENTER, K_CTRL, 'a', 's',
    'd', 'f', 'g', 'h', 'j', 'k', 'l', ';', '\'', '`', K_SHIFT, '\\', 'z', 'x', 'c', 'v', 'b', 'n', 'm', ',', '.', '/', K_SHIFT, '*', K_ALT, ' ', 0, K_F1, K_F2, K_F3, K_F4, K_F5,
    K_F6, K_F7, K_F8, K_F9, K_F10, 0, 0, K_HOME, K_UPARROW, K_PGUP, '-', K_LEFTARROW, '5', K_RIGHTARROW, '+', K_END, K_DOWNARROW, K_PGDN, K_INS, K_DEL, 0, 0, 0, K_F11, K_F12 };
void Sys_SendKeyEvents(void) {
    static int e0; uint32_t v;
    while ((v = bord_toets()) >> 31) {
        int c = v & 255, k = codes[c & 127]; if (c == 0xE0 || c == 0xE1) { e0 = 1; continue; }
        if (e0 && ((c & 127) == 0x2A || (c & 127) == 0x36)) k = 0; e0 = 0; if (k) Key_Event(k, !(c & 128));     /* E0 2A is een schijnshift */
    }
}
#else
double Sys_FloatTime(void) { if (vast > 0) return vast; return (double)bord_tel() / mips; }
void Sys_SendKeyEvents(void) {}
#endif
char *Sys_ConsoleInput(void) { return 0; }
void Sys_Sleep(void) {}
void Sys_LowFPPrecision(void) {}
void Sys_HighFPPrecision(void) {}
void Sys_SetFPCW(void) {}
/* -beelden N: na N beelden van de timedemo stoppen, met de tellers over die beelden (de eerste 10 tellen niet mee) en een controlegetal over het laatste beeld */
static void beelden(int n) {
    static uint64_t i0, k0; static int begin; if (!cls.timedemo) return;
    if (!begin && host_framecount > cls.td_startframe + 10) { i0 = bord_tel(); k0 = bord_klok(); begin = host_framecount; }
    if (begin && host_framecount == begin + n) { double i = bord_tel() - i0, k = bord_klok() - k0; printf("%d beelden: %.0f instructies, %.0f klokslagen per beeld, %.3f per instructie; som %08x\n", n, i / n, k / n, k / i, vid_som()); exit(0); }
}
static int tijdproef(double nu) { static int bezig; if (cls.timedemo) bezig = 1; else if (bezig) return 1; return 0; }              /* -stop: klaar na timedemo */
int main(void) {
    static char regel[512], *argv[32]; static quakeparms_t p; int n = 0, stop = 0; double oud, nu; char *s;
    strcpy(regel, bord_opdracht());
    for (s = regel; *s && n < 31; ) { while (*s == ' ') *s++ = 0; if (*s) argv[n++] = s; while (*s && *s != ' ') s++; }
    if (!n) argv[n++] = "quake";
#ifdef BORD_1768
    p.memsize = 32 * 1024 * 1024;
#else
    p.memsize = 16 * 1024 * 1024;
#endif
    p.membase = malloc(p.memsize); p.basedir = "."; COM_InitArgv(n, argv); p.argc = com_argc; p.argv = com_argv;
    n = COM_CheckParm("-mips"); if (n) mips = atof(com_argv[n + 1]) * 1e6;
    Host_Init(&p); oud = Sys_FloatTime();
    if (COM_CheckParm("-vast")) vast = 1; n = COM_CheckParm("-beelden"); n = n ? Q_atoi(com_argv[n + 1]) : 0; oud = Sys_FloatTime();
#ifndef BORD_1768                                                     /* anders regelt vid_vrt.c dat, met zijn eigen meting */
    if (COM_CheckParm("-stop")) stop = 1;
#endif
    for (;;) { if (vast > 0) vast += 1 / 60.; if (n) beelden(n); nu = Sys_FloatTime(); Host_Frame(nu - oud); oud = nu; if (stop && tijdproef(nu)) Sys_Quit(); }
}
