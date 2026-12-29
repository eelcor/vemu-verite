/* Adressen van pc/rv_brug.sv, gezien vanaf de RISC-V; de host leest hetzelfde geheugen op 80000000 en verder (tools/rv1768.py). */
#pragma once
#include <stdint.h>
#define REG      ((volatile uint32_t *)0x10010000)           /* 0 en 1 microseconden, 2 toets, 3 klaar, 4 regels geluid, 5 laatste met beweging, 6 stand, 7 cursor */
#define SCHERM   ((volatile uint16_t *)0x110B8000)           /* 80 x 25, letter en kleur; voor de host 800B8000 */
#define LOGBOEK  0x11200000                                  /* aantal letters tot nu toe en dan een ring; voor de host 8F200000 */
#define LOGMAAT  65536
#define RING     ((volatile uint32_t *)0x11F00000)           /* 4096 regels van 16 paren, 44100 Hz; voor de host 8FF00000 */
#define TABEL    0x8E000000                                  /* bestanden die de host heeft neergezet */
uint32_t bord_toets(void);                                   /* bit 31: er was er een; dan de code (set 1) */
uint64_t bord_us(void);
int bord_stand(void);
void bord_uit32(uint16_t poort, uint32_t v); uint32_t bord_in32(uint16_t poort);     /* poorten van de PCI-kant */
void bord_stil(void);
