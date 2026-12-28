# Plan: een complete pc met Vérité op de Catapult 1768

Doel: Pentium-klasse, Windows 95, de miniGL-driver van Rendition en Quake, alles op één kaart. Opgesteld 23 december 2026.
Gemerkt met `[M]` = zelf gemeten, `[B]` = volgens de bron, `[A]` = schatting of aanname.

## Uitkomst

Het lijkt haalbaar. De ruimte is er, het geheugen is er, en er bestaat een open x86-kern die Windows 95 en Quake al op een FPGA draait.
Het grootste risico is de kloksnelheid van die kern op de Arria 10. Dat is met één proefsynthese te meten, dus dat komt eerst.

## Bouwstenen

| Onderdeel | Keuze | Staat |
|---|---|---|
| Processor | [z86](https://github.com/nand2mario/z86), Apache 2.0, i686 met x87, zonder MMX | draait Windows 95/98/NT4 en Quake op Xilinx UltraScale+ `[B]` |
| Pc-onderdelen | [z86_pc](https://github.com/nand2mario/z86_pc): IDE, PS/2, timers, SB16 (delen BSD, LGPL), Bochs-BIOS | idem `[B]`; geen PCI-brug |
| Videokaart | onze Vérité | rekenend deel op 100 MHz op de kaart gelijk aan vemu `[M]`; CRTC, PCI en VGA ontbreken |
| Geheugen | 2 kanalen DDR4-2133, elk 72 bits | beide kanalen werken op onze kaart (2 × 2 GB), de Vérité op kanaal 1 `[M]` |

## Geheugen

De kaart heeft 5 GB aan chips (SK hynix H5AN4G6NAFR-UHC), waarvan 4,5 GB bruikbaar: twee losse kanalen van 2,25 GB `[B]`.
Elk kanaal is 64 bits data plus 8 bits ECC. **Met ECC blijft er 2 × 2 GB over**; zonder ECC zijn alle 4,5 GB te gebruiken.
De snelheid is maximaal DDR4-2133 (vaste referentieklok van 266,667 MHz). Beide kanalen moeten één gezamenlijke reset hebben.
Gemeten door derden: 18,3 GB/s opeenvolgend per kanaal. De pennen staan in de bronnen onderaan.

Voorstel: kanaal 1 voor het pc-geheugen (64 MB) en de Vérité (8 MB, waar nu 4 MB blok-RAM voor dient), kanaal 2 voor de schijf.

## Ruimte op de FPGA

| | ALM's | M20K | DSP |
|---|---|---|---|
| Beschikbaar | 427.200 | 2.713 | 1.518 |
| Vérité met blok-RAM `[M]` | 21.156 | 2.103 (vooral de 4 MB beeldgeheugen) | 41 |
| Vérité met DDR4, twee kanalen `[M]` | 27.060 | 397 | 41 |
| z86-pc, klein (95.600 Xilinx-LUT's `[B]`) | 50.000 tot 65.000 `[A]` | 300 tot 500 `[A]` | 20 tot 60 `[A]` |
| z86-pc, volledig (185.000 Xilinx-LUT's `[B]`) | 95.000 tot 125.000 `[A]` | 450 tot 800 `[A]` | 25 tot 60 `[A]` |

De twee schattingen voor z86-pc waren te laag: zie de proefsynthese hieronder. Kleine kern plus Vérité met DDR4 is samen ongeveer 101.000 ALM's (24%),
de volledige ongeveer 281.000 (66%), nog zonder de overige pc-onderdelen.

## Proefsynthese van z86 (fase 0, 23 en 24 december 2026)

Alleen de processor met L1- en L2-cache, Quartus Pro 25.3, eis 100 MHz, één plaatsing, slechtste geval `[M]`:

| | ALM's | M20K | DSP | Klok |
|---|---|---|---|---|
| Klein | 73.620 (17%) | 296 | 15 | **90,03 MHz** |
| Volledig | 253.938 (59%) | 501 | 20 | **56,03 MHz** |

- Het langste pad van de kleine versie zit in het klaarzetten van instructies (`grabbed_target` naar `next_window_pc_q`, 18 lagen logica).
  Van de 400 langste paden begint ongeveer de helft bij hetzelfde register.
- Het langste pad van de volledige versie loopt van de opslagrij (`mob|store_queue|issue_cursor`) naar de telling van vuile cacheregels, 29 lagen logica.
  Veel andere lange paden lopen van `next_pc_q` naar het klaarzetten van instructies.
- **Gekozen: de kleine versie** (gebruiker, 24 dec 2026). Per klokslag is de volledige 1,7 keer zo snel, maar haar klok is 1,6 keer zo laag. Omgerekend zijn ze ongeveer even
  snel `[A]`, en de kleine gebruikt minder dan een derde van de ruimte.
- **Later toch de volledige** (25 dec 2026): in het complete ontwerp op 57 MHz is vQuake daarmee 18 tot 20% sneller dan met de kleine op 80 MHz `[M]`. Zie ronde 35 in `SPEC_NOTES.md`.
- Quartus bouwt veel kleine geheugens met meer leespoorten uit losse registers op (volledig: 175.601 registers na plaatsing, op Xilinx 60.000).
  Daar is nog ruimte op te winnen.
- Nagebouwd met `fpga1768/proef_z86.py <map z86> <uitvoermap>`, na `make microcode-rtl` in z86. De werking op de Arria 10 is niet getoetst, alleen klok en ruimte.

## Snelheid

| Quake `demo1`, 320 × 200, zonder 3D-kaart `[B]` | beelden/s |
|---|---|
| Pentium 100 | 23,0 |
| z86 klein, 100 MHz | 15,1 |
| z86 volledig, 100 MHz | 25,6 |

Die 100 MHz geldt voor UltraScale+ (16 nm). De kleine versie haalt op de Arria 10 90 MHz `[M]`;
omgerekend is dat ongeveer 13 tot 14 beelden/s `[A]`. De volledige versie haalt 56 MHz `[M]`, omgerekend ruim 14 beelden/s `[A]`. Met miniGL neemt de Vérité het vullen van de driehoeken over,
maar de geometrie blijft op de processor. Hoeveel beelden per seconde dat geeft, is nu niet te zeggen.

De code is voor Xilinx geschreven. Er staan geheugens in met Xilinx-aanwijzingen (`ram_style`, URAM), en een klokpoort (`BUFGCE`) in het platformdeel;
die hebben een Intel-tegenhanger nodig. De rest is gewoon SystemVerilog, voor zover een zoekactie door de bron laat zien.

## In- en uitvoer via de Mac

De kaart heeft geen beeldscherm-, toetsenbord- of schijfaansluiting. Alles loopt daarom over de JTAG-brug, zoals nu het livebeeld.

- **Beeld:** de bestaande MJPEG-stroom; 29 tot 41 beelden/s bij 320 × 240 `[M]`.
  640 × 480 is vier keer zoveel; reken op ongeveer 10 tot 15 beelden/s `[A]`.
- **Toetsenbord en muis:** via de browserpagina, zoals nu de vliegbesturing, naar de PS/2-poort van de pc.
- **Schijf:** het schijfbeeld in DDR4-kanaal 2. De brug haalt ruim 0,5 MB/s (153.600 bytes in 0,28 s `[M]`), dus 500 MB vooraf laden duurt zo'n kwartier.
  Beter: alleen de gevraagde blokken ophalen en in DDR4 bewaren. Wijzigingen gaan terug naar het bestand op de Mac.
- **Geluid:** gebouwd in simulatie: Sound Blaster 16 met OPL3, stereo op 44,1 kHz over de kabel (ronde 52 in `SPEC_NOTES.md`).

PCIe zou veel sneller zijn, maar vraagt een pc met een slot als gastheer.

## Wat er aan de Vérité nog gebouwd moet worden

1. **DDR4-aansluiting.** Klaar, twee kanalen (`fpga1768/ddr4_mem.sv`), op de kaart gelijk aan vemu.
2. **Beelduitvoer (CRTC).** Ontwerp ligt klaar.
3. **PCI-kant.** Configuratieregisters, vensters, FIFO en de belangrijkste registers zijn er (`pc/vrt_host.sv`), getoetst met een x86-programma op
   de z86 in simulatie. Nog te doen: StateData en StepRISC, DMA, interrupts, plus een PCI-brug in de pc en PCI-steun in de BIOS.
   z486_MiSTer heeft een klein PCI-configuratieblok voor een Voodoo dat als voorbeeld kan dienen.
4. **VGA.** Windows 95 kent geen tweede beeldscherm (dat kwam met Windows 98), dus de Vérité moet de hoofdkaart zijn, met VGA-standen
   en een video-BIOS. Het VGA-deel van de pc is te hergebruiken; de BIOS is een open vraag.

## Fasen

De eerste helft van fase 2 (DOS) staat uitgewerkt in `DOS_PLAN.md`.

| Fase | Resultaat | Beslispunt |
|---|---|---|
| 0. Proefsynthese van z86 op de Arria 10 | gemeten kloksnelheid en ruimte, klein en volledig | onder 50 MHz: terug naar de kleinere z486 (Quake 6,8 beelden/s op 85 MHz `[B]`) of eerst de kern aanpassen |
| 1. DDR4 op de kaart, Vérité erop | dezelfde beelden als vemu, vanuit DDR4 | **gehaald op 24 dec 2026**, met beide kanalen |
| 2. Pc zonder Vérité | DOS en daarna Windows 95 op de kaart, bediend vanuit de browser | |
| 3. CRTC, PCI en VGA in vemu en RTL | Windows 95-driver vindt en gebruikt de Vérité, eerst in simulatie | |
| 4. Alles samen | miniGL en Quake | |

Fase 0 en 1 staan los van elkaar.

## Wat de gebruiker aanlevert

Windows 95, Quake en de Windows 95-driver met miniGL van Rendition, uit eigen exemplaren. In `drv/` staat nu alleen de NT-driver.
Gebruikers melden dat GLQuake op een V2200 met de miniGL-driver werkt en dat de volledige OpenGL-driver traag is `[B]`.
Deze bestanden komen, net als `drv/`, nooit in een oplevering.

## Open vragen

- Welke video-BIOS gebruiken we voor de Vérité?
- Gebruikt de Windows 95-driver delen van de chip die vemu nog niet kent? Dat blijkt pas met de driver erbij.

## Bronnen

- Kaart: [tow3rs/catapult-v3-smartnic-re](https://github.com/tow3rs/catapult-v3-smartnic-re),
  [KiritakeKumi/MS1768-Arria10-BasePackage](https://github.com/KiritakeKumi/MS1768-Arria10-BasePackage) (pennen en DDR4-toets, MIT),
  [chdxD1/catapult-v3-smartnic-fpga](https://github.com/chdxD1/catapult-v3-smartnic-fpga) (DDR4-metingen)
- Pc: [z86](https://github.com/nand2mario/z86), [z86_pc](https://github.com/nand2mario/z86_pc),
  [z486_MiSTer](https://github.com/nand2mario/z486_MiSTer), [zSST](https://github.com/nand2mario/zSST)
- Driver: [VOGONS over de V2200 en miniGL](https://www.vogons.org/viewtopic.php?p=171417)
