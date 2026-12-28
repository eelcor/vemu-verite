/* De Vérité rekent, de Voodoo tekent; zie koppel.c */
#pragma once
#include <stdint.h>
enum { STROOK = 1, KLEUR = 2, HERHAAL = 4, KEER = 8, LICHT = 16, ANDERSOM = 32, NU = 96, NV = 10 };
int scene_kamer(uint32_t *), scene_knoop(uint32_t *), scene_begin(double, uint32_t *), scene_midden(double, uint32_t *), scene_eind(uint32_t, uint32_t *); /* geven het aantal woorden */
uint16_t scene_textuur(int k, int s, int t);
void reken(const uint32_t *w, int n);                                    /* wat microcode/koppel.s doet, op de processor */
/* waar de registers van de Voodoo staan. Met KOPPEL_LOG komt elke schrijfopdracht in een lijst, voor de toets */
#ifdef KOPPEL_LOG
extern uint32_t lijst[][2]; extern int lijst_n;
#define ZET(r, w) (lijst[lijst_n][0] = (r), lijst[lijst_n++][1] = (uint32_t)(w))
#else
extern volatile uint8_t *voodoo;
#define ZET(r, w) (*(volatile uint32_t *)(voodoo + (r)) = (uint32_t)(w))
#endif
