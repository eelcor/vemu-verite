# Quake op een RISC-V met de Vérité

De DOS-pc in dit project heeft een x86-processor nodig, en die is groot: ongeveer 59% van de FPGA, op 57 MHz. Quake zelf heeft geen x86 nodig, want de
broncode is openbaar. Deze map onderzoekt daarom een andere machine: een kleine RISC-V-processor, rechtstreeks aan de nagebouwde Vérité, zonder DOS.

![GLQuake, gerekend door een RISC-V en getekend door de Vérité](schermen/quake_riscv.png)

*GLQuake op 640x480. Het spel draait op een RISC-V in QEMU, het beeld is getekend door Renditions eigen GL-microcode op `vemu`.*

**Stand van zaken:** dit werkt in simulatie. Er is nog geen processor voor op de FPGA, en je kunt het nog niet spelen: het speelt de demo's af en meet.

## Wat er uit kwam

`timedemo demo1`, 969 beelden, geteld in QEMU `[M]`. Instructies per beeld zijn die van het afspelen zelf, zonder opstarten.

| Versie | Resolutie | Miljoen instructies per beeld |
|---|---|---|
| Quake, de processor tekent zelf | 320x200 | 3,1 |
| Quake, de processor tekent zelf | 512x384 | 7,6 |
| Quake, de processor tekent zelf | 640x480 | 11,0 |
| GLQuake, de Vérité tekent | 320x200 | 1,29 |
| GLQuake, de Vérité tekent | 512x384 | 1,34 |
| GLQuake, de Vérité tekent | 640x480 | 1,37 |

Met de Vérité erbij doet de processor op 640x480 dus acht keer minder, en maakt de resolutie voor hem bijna niets meer uit.

**Hoeveel beelden per seconde is dat?** Dat hangt af van het aantal klokslagen per instructie, en dat weten we pas met een echte kern en zijn caches. Als rekenvoorbeeld:
op 100 MHz is 1,37 miljoen instructies goed voor 73 beelden per seconde bij één klokslag per instructie, en voor 36 bij twee. Een eenvoudige kern zit daar meestal tussenin of eronder `[A]`.

**De Vérité is de rem, niet de processor.** Een beeld van 320x200 is ook door de RTL van de chip getekend, precies gelijk aan `vemu`. Dat kostte 912.000 klokslagen bij ideaal geheugen en
960.000 met blok-RAM `[M]`: ongeveer 3,7 per getekend beeldpunt. Omgerekend naar een gemiddeld beeld van 640x480 is dat bijna 4 miljoen klokslagen, dus rond 26 beelden per seconde op 100 MHz `[A]`.
Met het tragere DDR4 van de kaart wordt het minder. Voor 26 beelden per seconde hoeft de processor maar 36 miljoen instructies per seconde te doen; een kleine kern op een matige klok is dan genoeg.
Op 320x200 ligt het andersom: daar kan de Vérité meer dan 100 beelden aan. Ter vergelijking: vQuake haalt op de kaart nu 15,2 (640x480) en 24,8 (320x200) met de x86 op 57 MHz.

**Waar de processor aan werkt** (GLQuake, 640x480, opstarten meegeteld): ruim 60% zit in de tekenlaag, dus in het omrekenen en doorsturen van hoekpunten.
Dubbele precisie is samen nog geen 2% van de instructies. Een kern met alleen enkele precisie, waarbij dubbele in software gaat, is dus het uitzoeken waard.

Per beeld gaan er gemiddeld 21.400 woorden naar de Vérité (hoogstens 57.600), voor 1.147 driehoeken en 1,03 miljoen beeldpunten. Texturen en beelden samen nemen
11,7 MB in; de Vérité kan er 16 aan.

## Hoe het werkt

| Bestand | Wat |
|---|---|
| `start.s`, `kern.ld` | de eerste instructies en de indeling van het geheugen; er is geen besturingssysteem |
| `libc/` | een kleine eigen C-bibliotheek, net genoeg voor Quake |
| `bord.h`, `bord_qemu.c` | wat het programma van de machine nodig heeft; voor een FPGA komt hier een tweede versie naast |
| `gl_verite.c` | **de tekenlaag:** het stukje OpenGL dat GLQuake gebruikt, omgezet in opdrachten voor de GL-microcode |
| `sys_rv.c`, `vid_rv.c`, `vid_gl_rv.c` | de aansluiting op de bron van Quake |
| `bouw.py`, `draai.sh`, `meet.sh`, `profiel.py` | bouwen, draaien, meten en tellen waar de tijd blijft |
| `speel.py`, `beeld_rtl.py` | een bewaard beeld laten tekenen door `vemu` of door de RTL |

De tekenlaag rekent hoekpunten om, knipt af aan de rand van het beeld, gooit achterkanten weg en stuurt elke veelhoek als waaier naar de FIFO. De rest doet de Vérité:
textuur met perspectief, bilineair filteren, Z-buffer en mengen. Het licht gaat in een tweede ronde over de muren heen, zoals GLQuake dat altijd doet.
De Vérité kiest geen textuurniveau per beeldpunt. De tekenlaag kiest er daarom een per veelhoek, op de verhouding tussen de vlakken in de textuur en op het scherm;
bij grote vloeren kan dat zichtbaar zijn.

## Zelf proberen

Nodig: LLVM met RISC-V, lld, QEMU en Pillow (`brew install llvm lld qemu`), een eigen `pak0.pak`, en voor het tekenen `V2000GL.UC` uit een eigen driver.
De shareware-versie van Quake is genoeg. Niets daarvan zit in dit project; zie [DERDEN.md](DERDEN.md).

```sh
make riscv-test                                                      # de toetsen; Quake is hier niet voor nodig
git clone --depth 1 https://github.com/id-Software/Quake riscv/bron/quake
python3 riscv/bouw.py                                                # Quake: riscv/uit/quake.elf
python3 riscv/bouw.py gl                                             # GLQuake: riscv/uit/gl/glquake.elf
cp pak0.pak riscv/uit/ && cp pak0.pak riscv/uit/gl/
riscv/meet.sh riscv/uit quake.elf -width 640 -height 480
riscv/meet.sh riscv/uit/gl glquake.elf -bewaar 200                   # bewaart elk 200e beeld
python3 riscv/speel.py riscv/uit/gl/gl00200 beeld.png --uc V2000GL.UC
```

De klok van het spel loopt op uitgevoerde instructies: standaard is 100 miljoen instructies een seconde, met `-mips N` iets anders. Het aantal beelden per seconde dat Quake meldt, geldt dus
voor een processor die precies één instructie per klokslag haalt.

## Wat er nog moet

1. Een RISC-V-kern met kommagetallen kiezen, en met een proefsynthese kijken hoe groot en hoe snel hij op de Arria 10 is.
2. Die kern in simulatie aan het geheugen en de Vérité hangen, en dan het echte aantal beelden per seconde meten.
3. Wachten tot de Vérité klaar is voordat een lichtkaart wordt overschreven. In de simulatie staat elk beeld op zichzelf en speelt dat niet.
4. Toetsen, geluid en bewaarde spellen. Die zijn er nu niet.

## Licentie

De bron van Quake is van id Software en valt onder de GPL (versie 2 of later). De bestanden die erop aansluiten (`sys_rv.c`, `vid_rv.c`, `vid_gl_rv.c`) en `profiel.c` (hoort bij QEMU) zijn
daarom ook GPL-2.0-or-later. De rest is eigen werk onder Apache 2.0. Een gebouwde `quake.elf` bevat beide; verspreiden kan dan alleen onder GPL versie 3, en zonder de spelbestanden.
