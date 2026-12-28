# Hoe snel was het toen? Vergeleken met echte kaarten

Metingen van echte kaarten naast die van ons. Alles in beelden per seconde. De cijfers van anderen zijn `[B]`: overgenomen, niet nagemeten. Gezocht op 28 december 2026.

## vQuake

| Systeem | Processor | 320x200 | 512x384 | 640x480 | Bron |
|---|---|---|---|---|---|
| **Onze Vérité, stand 0** | z86 op 57 MHz | **24,8** | **17,3** | **15,2** | `[M]` ronde 38 |
| **Onze Vérité, stand 3** | z86 op 76 MHz (overgeklokt) | **32,2** | | **19,1** | `[M]` ronde 38 |
| V1000 (Screamin' 3D) | AMD K5 PR166 | 30,6 | 21,2 | 15,4 | [1] |
| V1000 (Screamin' 3D) | Pentium MMX 133 | 46,4 | 29,6 | 23,3 | [1] |
| V1000 (Screamin' 3D) | Pentium MMX 233 | 53,1 | 30,6 | 23,5 | [1] |
| V1000 (3D Blaster) | Pentium 166 | | | 21,4 | [2] |
| V1000 (Canopus Total 3D) | Pentium 166 | | | 24,0 | [2] |
| V2200 | Pentium III (Tualatin) op 1200 MHz | 59,6 | | 31,0 | [3] |

## GLQuake op een Voodoo 1, 640x480

| Systeem | Processor | Beelden per seconde | Bron |
|---|---|---|---|
| **Onze Voodoo, met geluid** | z86 op 76 MHz (overgeklokt) | **16,6** | `[M]` ronde 52 |
| Orchid Righteous 3D | AMD K5 PR166 | 26,3 | [4] |
| Orchid Righteous 3D, gewone instellingen | Pentium MMX 133 | 26,9 | [4] |
| Orchid Righteous 3D, instellingen op snelheid | Pentium MMX 133 | 29,4 | [4] |
| Orchid Righteous 3D, instellingen op snelheid | Pentium MMX 233 | 33,8 | [4] |

## Wat zegt dit?

- **vQuake loopt bij ons ongeveer zo snel als op een V1000 met een AMD K5 PR166.** Op 640x480 zijn die twee vrijwel gelijk (15,2 en 15,4). Een Pentium 133 met een V1000 is op stand 0 ongeveer anderhalf tot bijna twee keer zo snel.
- **Met een snelle processor haalde een echte V2200 op 640x480 31 beelden per seconde.** Uit onze eigen meting volgde voor onze Vérité een plafond van ongeveer 23, met een andere versie van het ontwerp (ronde 34). Wij zitten daar nog onder, omdat de processor meetelt.
- **Op echte Pentiums deed de processor er op 512x384 en hoger weinig toe.** Bij ons wel: 33% meer klok geeft op 640x480 26% meer beelden. Een mogelijke oorzaak is DMA: vQuake laat de kaart normaal zelf gegevens ophalen, terwijl wij met `-nodma` draaien en de processor alles zelf wegschrijft `[A]`.
- **Onze Voodoo haalt ongeveer 60% van een echte.** Bij een echte Voodoo 1 maakte de processor nauwelijks uit. Bij ons is de Voodoo per beeld 54 ms bezig en dus zelf de rem; driehoeken met een schuine linkerkant gaan er half zo snel (ronde 46 en 47).

## Uit de tijd zelf: Bjorn3D

Bjorn3D ("Björn's 3D-World") was in 1997 en 1998 een verzamelplek voor bezitters van een Vérité. In het webarchief staan nog zijn vergelijking van twee V1000-kaarten en zijn lijsten met uitslagen van bezoekers. Een paar regels uit de lijst voor de
demo van het spel *X*, 640x480 [5]:

| Kaart | Processor | Beelden per seconde |
|---|---|---|
| Voodoo 1 (Righteous 3D) | Pentium MMX 233 | 74,2 |
| V2100 (Stealth II) | Pentium II 233 (`P6-233`) `[A]` | 60,0 |
| V2200 (GLadiator, prototype) | Pentium MMX 225 | 54 |
| V1000 (3D Blaster) | Pentium Pro 200 | 34,5 |
| V1000 (Screamin' 3D) | Pentium 200 | 26,3 |

De V2x00 was dus duidelijk sneller dan de V1000, maar de Voodoo bleef voor. De Quake-uitslagen stonden op een andere site, Qbench. Daarvan zijn wel de voorpagina's bewaard, maar de lijst zelf is niet gevonden.

## Hoe eerlijk is de vergelijking?

- Wij en [1] en [4] gebruiken `timedemo demo1`. Bij [2] en [3] staat niet welke demo het was.
- [1] en [4] zijn gemeten met geluid aan. Onze vQuake-cijfers zijn zonder geluid; dat scheelt iets in ons voordeel.
- Bijna alles over vQuake gaat over de **V1000**, de voorganger van de chip die wij nabouwen. Een meting van een V2100 of V2200 met een Pentium uit die tijd is niet gevonden.
- [1] en [4] zijn nieuwe metingen (2026) op oude hardware. [2] en [5] komen echt uit 1997 en 1998.
- [3] is alleen gezien in de samenvatting van een zoekmachine. De schrijver merkt op dat de V2200 op 320x200 mogelijk op de beeldverversing wachtte.

## Bronnen

1. Fabien Sanglard, [Building a Quake PC: VQuake](https://fabiensanglard.net/quake_pc/vquake/)
2. Bjorn3D, [3D-Blaster vs Total 3D](https://web.archive.org/web/19980421103609/http://www.bjorn3d.com:80/3dvs.html) (webarchief, 1998)
3. swaaye op VOGONS, [vQuake op V1000 en V2200](https://vogons.org/viewtopic.php?p=171553)
4. Fabien Sanglard, [Building a Quake PC: GLQuake](https://fabiensanglard.net/quake_pc/glquake/)
5. Bjorn3D, [X-benchmark](https://web.archive.org/web/19980421103723/http://www.bjorn3d.com:80/bench/x.html) (webarchief, 1998)
