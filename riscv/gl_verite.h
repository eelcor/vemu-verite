#pragma once
#include <stdint.h>
#define VRT_MEM  0x88000000u            /* geheugen van de Verite, zoals de processor het ziet */
#define VRT_MB   16
#define VRT_FIFO 0x8A000000u            /* opdrachten van een beeld */
#define MAX_TEX  2048
#define MAX_PUNT 1024
typedef struct { uint64_t woorden, punten, driehoeken, achterkant, binden, texbytes; uint32_t beelden, geheugen; float pixels; } gv_tel_t;
extern gv_tel_t gv_tel; extern uint32_t gv_max;
void gv_begin(int b, int h), gv_beeld_begin(void), gv_beeld_klaar(void), gv_wissel(void); int gv_woorden(void); uint32_t gv_adres(void);
