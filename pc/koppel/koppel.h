/* De Vérité rekent, de Voodoo tekent; zie koppel.c */
#pragma once
#include <stdint.h>
enum { STROOK = 1, KLEUR = 2, HERHAAL = 4, KEER = 8, LICHT = 16, ANDERSOM = 32, KORT = 64, NU = 96, NV = 10 };
int scene_kamer(uint32_t *), scene_knoop(uint32_t *), scene_begin(double, uint32_t *), scene_midden(double, uint32_t *), scene_eind(uint32_t, uint32_t *); /* geven het aantal woorden */
uint16_t scene_textuur(int k, int s, int t);
extern int scene_kort;                                                   /* zet de vlag KORT bij alle veelhoeken */
int kort(const uint32_t *w, int n);                                      /* leest wat de Vérité met KORT teruggeeft en stelt de driehoeken op; geeft hoeveel woorden er op zijn */
extern int kort_wissels;
int scene_bewaar(uint32_t *uit), scene_speel_kamer(uint32_t *uit), scene_speel_knoop(uint32_t *uit);   /* eenmalig alle vormen naar de Vérité, en ze per beeld laten tekenen */
void reken(const uint32_t *w, int n);                                    /* wat microcode/koppel.s doet, op de processor */
/* waar de registers van de Voodoo staan. Met KOPPEL_LOG komt elke schrijfopdracht in een lijst, voor de toets */
/* optie n: het register dat een driehoek start en dat wat het beeld wist worden een register dat niets doet, zodat alleen het rekenen en de bus tellen */
extern uint32_t ruil[2];
static inline uint32_t doel(uint32_t r) { return r == 0x80 ? ruil[0] : r == 0x124 ? ruil[1] : r; }
#ifdef KOPPEL_LOG
extern uint32_t lijst[][2]; extern int lijst_n;
#define ZET(r, w) (lijst[lijst_n][0] = (r), lijst[lijst_n++][1] = (uint32_t)(w))
#else
extern volatile uint8_t *voodoo;
#define ZET(r, w) (*(volatile uint32_t *)(voodoo + (r)) = (uint32_t)(w))
#endif
