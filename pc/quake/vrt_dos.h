/* De Vérité vanuit DOS; zie vrt_dos.c */
#pragma once
typedef struct { unsigned woorden, gelezen, vol, beeld; } vrt_wacht_t;  /* verstuurd, keren FIFOInFree gelezen, keren vol, keren op een beeld gewacht */
extern vrt_wacht_t vrt_wacht;
void vrt_toestand(uint32_t *u), vrt_open(int breed, int hoog), vrt_dicht(void), vrt_beeld(int hoogstens);
