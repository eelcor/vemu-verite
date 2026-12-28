/* Wat het programma van het bord nodig heeft. bord_qemu.c vult dit in voor QEMU (-M virt, met semihosting). */
#pragma once
#include <stdint.h>
#define RAM_EIND 0x86000000u
#define PAK      0x86000000u            /* pak0.pak, door de host neergezet */
void bord_tekst(const char *);
int bord_bestand(const char *naam, const void **p);              /* lengte, of -1 */
uint64_t bord_tel(void);                                         /* uitgevoerde instructies */
void bord_bewaar(const char *naam, const void *, int);           /* bestand op de host */
const char *bord_opdracht(void);                                 /* opdrachtregel */
