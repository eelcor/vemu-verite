/* Kleine OpenGL voor GLQuake op de Voodoo 2; zie gl_voodoo2.c */
#pragma once
#include <stdint.h>
typedef struct { uint32_t beelden, hoekpunten, muren, driehoeken, texbytes, geladen, gewisseld, woorden, wachten, wissel, vrt_muren, vrt_leeg, vrt_woorden; uint64_t t_rij, t_wissel, t_muur, t_vrt; } v2_tel_t;   /* driehoeken: naar de chip gestuurd */
extern v2_tel_t v2_tel; extern volatile uint32_t *v2_kaart; extern int v2_terugslag;    /* 1 = wisselen op de terugslag */
void v2_begin(int b, int h), v2_eind(void), v2_wissel(void), v2_rust(void);
/* rechtstreeks, zonder een aanroep per hoekpunt */
uint32_t v2_poly(float *v, int n, int tex);                              /* bij het laden van een level: hele herhalingen eraf, en naar de Vérité; geeft zijn plaats daar */
void v2_muur(const float *v, int n, uint32_t hand, int tex, int licht), v2_stort(void);  /* muren verzamelen, en ze per textuur gesorteerd tekenen */
void v2_licht(int tex, int y, int h, const uint8_t *d);                  /* regels van een lichtkaart vervangen */
void v2_strook(int waaier, int n, const float *st, const uint8_t *p, const float *licht, float sterkte);     /* stuk van een model: punten van vier bytes */
void glMTexCoord2f(unsigned eenheid, float s, float t), glKiesTextuur(unsigned eenheid);
/* de Vérité als rekenaar (v2_dos.c); vrt_mb = 0: niet gebruiken */
extern int vrt_mb; extern volatile uint32_t *vrt_fifo; extern volatile uint8_t *vrt_stand;   /* FIFO, en de bytes op 0x40 (vrij) en 0x41 (klaar) */
void v2_vrt_leeg(void);                                                  /* nieuw level: alle bewaarde muren vergeten */
