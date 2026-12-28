#pragma once
#include <stdint.h>
#define VRT_MEM  0x88000000u            /* geheugen van de Verite, zoals de processor het ziet */
#define VRT_MB   16
#ifdef GV_FIFO                          /* de chip zelf (pc/quake/vrt_dos.c): opdrachten gaan tussendoor weg, texturen via de FIFO */
extern uint32_t gv_buffer[]; void gv_spoel(const uint32_t *w, int n);
#define VRT_FIFO gv_buffer
#define GV_VOL   512                    /* zoveel woorden sparen */
#define GV_BEELDEN 3
extern int gv_mb; int gv_over(void);                  /* geheugen op de kaart; past niet alles, dan gaan de langst ongebruikte texturen eruit */
#else
#define VRT_FIFO 0x8A000000u            /* opdrachten van een beeld */
#define GV_BEELDEN 2
#endif
#define MAX_TEX  2048
#define MAX_PUNT 1024
typedef struct { uint64_t woorden, punten, driehoeken, achterkant, binden, texbytes; uint32_t beelden, geheugen, texturen, weggezet; float pixels; } gv_tel_t;
extern gv_tel_t gv_tel; extern uint32_t gv_max;
void gv_begin(int b, int h), gv_beeld_begin(void), gv_beeld_klaar(void), gv_wissel(void); int gv_woorden(void); uint32_t gv_adres(void);
