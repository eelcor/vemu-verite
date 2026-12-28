// SPDX-License-Identifier: GPL-2.0-or-later
/* Quake op een kale RISC-V: systeemdeel. GPL-2.0-or-later, omdat het bij de bron van Quake hoort. */
#include "quakedef.h"
#include "bord.h"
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
void Sys_Error(char *f, ...) { va_list a; va_start(a, f); printf("Sys_Error: "); vprintf(f, a); printf("\n"); exit(1); }
void Sys_Printf(char *f, ...) { va_list a; va_start(a, f); vprintf(f, a); va_end(a); }
void vid_verslag(void);
void Sys_Quit(void) { vid_verslag(); printf("KLAAR na %u miljoen instructies\n", (unsigned)(bord_tel() / 1000000)); exit(0); }
static double vast;                                              /* -vast: elk beeld duurt 1/60 s, zodat twee machines hetzelfde spelen */
double Sys_FloatTime(void) { if (vast > 0) return vast; return (double)bord_tel() / mips; }
char *Sys_ConsoleInput(void) { return 0; }
void Sys_Sleep(void) {}
void Sys_SendKeyEvents(void) {}
void Sys_LowFPPrecision(void) {}
void Sys_HighFPPrecision(void) {}
void Sys_SetFPCW(void) {}
/* -beelden N: na N beelden van de timedemo stoppen, met de tellers over die beelden (de eerste 10 tellen niet mee) en een controlegetal over het laatste beeld */
unsigned vid_som(void);
static void beelden(int n) {
    static uint64_t i0, k0; static int begin; if (!cls.timedemo) return;
    if (!begin && host_framecount > cls.td_startframe + 10) { i0 = bord_tel(); k0 = bord_klok(); begin = host_framecount; }
    if (begin && host_framecount == begin + n) { double i = bord_tel() - i0, k = bord_klok() - k0; printf("%d beelden: %.0f instructies, %.0f klokslagen per beeld, %.3f per instructie; som %08x\n", n, i / n, k / n, k / i, vid_som()); exit(0); }
}
static int tijdproef(double nu) { static int bezig; if (cls.timedemo) bezig = 1; else if (bezig) return 1; return 0; }              /* -stop: klaar na timedemo */
int main(void) {
    static char regel[512], *argv[32]; static quakeparms_t p; int n = 0; double oud, nu; char *s;
    strcpy(regel, bord_opdracht());
    for (s = regel; *s && n < 31; ) { while (*s == ' ') *s++ = 0; if (*s) argv[n++] = s; while (*s && *s != ' ') s++; }
    if (!n) argv[n++] = "quake";
    p.memsize = 16 * 1024 * 1024; p.membase = malloc(p.memsize); p.basedir = "."; COM_InitArgv(n, argv); p.argc = com_argc; p.argv = com_argv;
    n = COM_CheckParm("-mips"); if (n) mips = atof(com_argv[n + 1]) * 1e6;
    Host_Init(&p); oud = Sys_FloatTime();
    if (COM_CheckParm("-vast")) vast = 1; n = COM_CheckParm("-beelden"); n = n ? Q_atoi(com_argv[n + 1]) : 0; oud = Sys_FloatTime();
    for (;;) { if (vast > 0) vast += 1 / 60.; if (n) beelden(n); nu = Sys_FloatTime(); Host_Frame(nu - oud); oud = nu; if (COM_CheckParm("-stop") && tijdproef(nu)) Sys_Quit(); }
}
