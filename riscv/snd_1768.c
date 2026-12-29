// SPDX-License-Identifier: GPL-2.0-or-later
/* Geluid van Quake op de 1768: Quake mengt in een buffer op 11025 of 22050 Hz, en bij elk beeld gaat wat intussen verstreken is naar de ring die de host leest (44100 Hz,
 * stereo, regels van 16 paren). GPL-2.0-or-later, omdat het bij de bron van Quake hoort. */
#include "quakedef.h"
#include "bord_1768.h"
#define N 16384                                                          /* monsters, links en rechts apart geteld */
static short buf[N]; static dma_t dma; static unsigned long long begin; static unsigned regel, laatst; static int maal;
static unsigned long long paren(void) { return (bord_us() - begin) * shm->speed / 1000000; }
qboolean SNDDMA_Init(void) {
    int i; shm = &dma; memset(&dma, 0, sizeof dma); shm->channels = 2; shm->samplebits = 16; shm->speed = 11025; if ((i = COM_CheckParm("-sndspeed")) && Q_atoi(com_argv[i + 1]) == 22050) shm->speed = 22050;
    maal = 44100 / shm->speed; shm->samples = N; shm->submission_chunk = 1; shm->buffer = (unsigned char *)buf; begin = bord_us(); return true;
}
int SNDDMA_GetDMAPos(void) { return shm->samplepos = paren() * 2 % N; }
void SNDDMA_Submit(void) {
    unsigned tot = paren() * maal / 16, i, k;                            /* zoveel regels zijn er in de tijd verstreken; meer dan een halve seconde achter: overslaan */
    if (tot - regel > 1378) regel = tot - 1378;
    for (; regel != tot; regel++) {
        volatile uint32_t *r = RING + 16 * (regel % 4096); uint32_t of = 0;
        for (i = 0; i < 16; i += maal) { uint32_t w = ((uint32_t *)buf)[(regel * 16 + i) / maal % (N / 2)]; of |= w; for (k = 0; k < maal; k++) r[i + k] = w; }
        if (of) laatst = regel + 1;
    }
    (void)RING[0]; REG[5] = laatst; REG[4] = regel;                      /* eerst het geluid, dan het nummer */
}
void SNDDMA_Shutdown(void) {}
