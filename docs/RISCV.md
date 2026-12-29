# Quake op een RISC-V met de Vérité

De DOS-pc in dit project heeft een x86-processor nodig, en die is groot: ongeveer 59% van de FPGA, op 57 MHz. Quake zelf heeft geen x86 nodig, want de
broncode is openbaar. Dit onderdeel onderzoekt daarom een andere machine: een kleine RISC-V-processor, rechtstreeks aan de nagebouwde Vérité, zonder DOS.

![GLQuake, gerekend door een RISC-V en getekend door de Vérité](schermen/quake_riscv.png)

*GLQuake op 640x480. Het spel draait op een RISC-V in QEMU, het beeld is getekend door Renditions eigen GL-microcode op `vemu`.*

**Stand van zaken:** het draait op de FPGA-kaart en is speelbaar, met geluid en toetsen via de browser. De RISC-V loopt op 120 MHz en het hele ontwerp gebruikt 9% van de FPGA.

![GLQuake op de FPGA-kaart, met een RISC-V als processor](schermen/quake_riscv_kaart.jpg)

*Rechtstreeks van de kaart, 512x384.*

| `timedemo demo1`, beelden per seconde `[M]` | 320x200 | 512x384 | 640x480 |
|---|---|---|---|
| DOS-pc (x86 op 76 MHz) met de Vérité | 29,7 | 22,4 | 15,9 |
| RISC-V op 120 MHz met de Vérité | **46,4** | **24,9** | **16,6** |

Op de hogere resoluties is de Vérité de rem. Wat hieronder staat is het onderzoek dat eraan voorafging; de schattingen daarin zijn van voor deze meting.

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

**Op 640x480 is de Vérité de rem, niet de processor.** Twee beelden zijn ook door de RTL van de chip getekend, precies gelijk aan `vemu`, met geheugen dat meteen antwoordt `[M]`:

| Beeld | Getekende beeldpunten | Klokslagen | Per beeldpunt | Tijd op 100 MHz |
|---|---|---|---|---|
| 320x200 | 245.888 | 912.051 | 3,7 | 9,1 ms |
| 640x480 | 1.341.521 | 4.698.639 | 3,5 | 47 ms |

Dit is een druk beeld. Een gemiddeld beeld van 640x480 heeft 1,03 miljoen beeldpunten, dus dan is het rond 28 beelden per seconde `[A]`, en met het tragere DDR4 van de kaart minder.
Daar hoeft de processor maar 38 miljoen instructies per seconde voor te doen. Op 320x200 ligt het andersom: daar kan de Vérité meer dan 100 beelden aan.
Ter vergelijking: vQuake haalt op de kaart nu 15,2 (640x480) en 24,8 (320x200) met de x86 op 57 MHz.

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
| `bord_kern.c`, `sim_kern.cpp`, `sim_kern.sh` | hetzelfde programma op een echte kern in Verilator |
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

## Een echte kern: VexiiRiscv

Voor de FPGA is [VexiiRiscv](https://github.com/SpinalHDL/VexiiRiscv) gekozen (MIT-licentie): hij wordt onderhouden, rekent met enkele én dubbele kommagetallen en heeft caches. Vergeleken zijn een versie met één
instructie per klokslag en een met twee, allebei met 16 KB cache voor instructies en 16 KB voor gegevens. Quake (320x200, de processor tekent zelf) draait in Verilator op beide en geeft hetzelfde controlegetal als in QEMU `[M]`.

| | Enkel | Dubbel |
|---|---|---|
| Klokslagen per instructie in Quake, geheugen antwoordt na 30 klokslagen `[M]` | 3,45 | 1,59 |
| Hoogste klok op de Arria 10, alleen de kern (proefsynthese) `[M]` | 169 MHz | 151 MHz |
| ALM's | 6.284 (1,5%) | 9.579 (2,2%) |
| Geheugenblokken, DSP's | 69, 8 | 77, 8 |
| Miljoen instructies per seconde op die klok, berekend `[A]` | 49 | 95 |

De dubbele kern is dus twee keer zo snel voor anderhalf keer de ruimte. In een vol ontwerp haalt een klok meestal minder dan in zo'n proef, en het DDR4 van de kaart kan trager zijn dan 30 klokslagen. Gemeten zijn 20 beelden van `demo1`.

```sh
python3 riscv/bouw.py kern riscv/uit/kern                            # het programma voor een echte kern
riscv/sim_kern.sh VexiiRiscv.v /tmp/sim                              # testbank (Verilator 5)
/tmp/sim/sim riscv/uit/kern/quake.elf pak0.pak 30 "quake -vast -beelden 20 +timedemo demo1"
python3 fpga1768/proef_riscv.py VexiiRiscv.v /tmp/proef 7            # Quartus-project voor klok en ruimte
```

De kern maken: `sbt "runMain vexiiriscv.Generate ..."` met `--with-rvm --with-rvd --with-btb --with-gshare --with-ras`, caches van 64 sets en 4 wegen met AXI4, en voor de dubbele ook
`--dual-issue --with-late-alu --with-dispatcher-buffer --with-aligner-buffer`.

**GLQuake op deze kernen** (`[M]`, zelfde proef: 20 beelden, 320x200, alleen het werk van de processor): 5,55 miljoen klokslagen per beeld met de enkele kern (3,07 per instructie) en 2,78 miljoen met de dubbele (1,54). Het geheugen
van de proef telt daarin mee. Op de gemeten klok van 151 MHz zou de dubbele kern dus ongeveer 54 beelden per seconde kunnen voeden `[A]`. Met geheugen dat twee keer zo traag antwoordt (60 in plaats van 30 klokslagen) wordt het 2,91 miljoen.

## Op de 1768-kaart

Met de macro `RISCV` staat er in het bordontwerp een RISC-V op de plaats van de DOS-pc. De rest is hetzelfde: DDR4, de Vérité als PCI-kaart, de beeldencoder, de JTAG-kabel en de livepagina.

| Bestand | Wat |
|---|---|
| `pc/rv_brug.sv` | alles wat de kern van de machine ziet: geheugen, PCI-poort, klok, toetsen, geluid. Eigen klok voor de kern, met rijen ertussen, zodat er meerdere geheugenacties tegelijk open kunnen staan |
| `pc/pc_rv.sv` | de kern met die brug, met dezelfde aansluitingen als `pc_dos.sv` |
| `pc/quartus_rv.py` | maakt het Quartus-project |
| `riscv/bord_1768.c`, `snd_1768.c` | tekstscherm, logboek, bestanden, echte klok, toetsen; geluid op 44100 Hz stereo |
| `pc/quake/vrt_dos.c`, `vid_vrt.c` | dezelfde als in de DOS-versie. Er is geen ROM: het programma geeft de Vérité zelf zijn adressen en zijn beeldstand |
| `tools/rv1768.py` | zet programma en bestanden in het DDR4 en toont beeld en geluid in de browser |
| `riscv/proef_1768.c`, `tel.s` | proefprogramma met eigen microcode, dus zonder driver en zonder Quake |

| Adres | Wat |
|---|---|
| 80000000 | geheugen, via de caches; het programma staat vanaf 80100000, `pak0.pak` op 86000000, de tabel met bestanden op 8E000000 |
| 10000000 | I/O-poorten van de PCI-bus (CF8 en CFC) |
| 10010000 | microseconden, toets, einde, geluid, stand van de klok, plaats van het tekstscherm |
| 11000000 | geheugen buiten de caches om, voor wat de host leest: tekst, logboek en geluid |
| 12000000 en 13000000 | geheugen en registers van de Vérité |

```sh
python3 riscv/bouw.py bord                                           # riscv/uit/bord/glquake.elf
python3 pc/quartus_rv.py VexiiRiscv.v /tmp/project 120               # daarna de synthese, zie het script
python3 tools/rv1768.py toets --vrtjtag vrtjtag                      # proef op de kaart
python3 tools/rv1768.py start --vrtjtag vrtjtag                      # GLQuake op http://localhost:8769
python3 tools/rv1768.py meet --vrtjtag vrtjtag                       # timedemo demo1
```

Toetsen zonder kaart: `make riscv-test` (de brug met willekeurig verkeer), en het hele bord met `pc/bouw_rv.sh`; zie `tests/rv_test.py`.

## Wat er nog moet

1. Bewaarde spellen en instellingen: het programma kan nu geen bestanden schrijven.
2. Muis: alleen toetsen gaan over de kabel.

## De Vérité rekent, de Voodoo tekent

Het idee om de Vérité het rekenwerk te laten doen voor een Voodoo 1 is gebouwd, op de DOS-pc: zie [KOPPELING.md](KOPPELING.md).

## Licentie

De bron van Quake is van id Software en valt onder de GPL (versie 2 of later). De bestanden die erop aansluiten (`sys_rv.c`, `vid_rv.c`, `vid_gl_rv.c`) en `profiel.c` (hoort bij QEMU) zijn
daarom ook GPL-2.0-or-later. De rest is eigen werk onder Apache 2.0. Een gebouwde `quake.elf` bevat beide; verspreiden kan dan alleen onder GPL versie 3, en zonder de spelbestanden.

### Met een Voodoo 2 ernaast

`pc/quartus_rv.py ... voodoo2=<map zSST>` zet er een Voodoo 2 bij (zSST, zelf op te halen). GLQuake tekent dan op de Voodoo 2 met onze eigen tekenlaag, en met `-verite` rekent de Vérité de muren om.

```sh
python3 riscv/bouw.py bord v2                                                       # riscv/uit/v2/glquake.elf
python3 tools/rv1768.py toets2 --vrtjtag vrtjtag                                    # proef: muren door de processor en door de Vérité
python3 tools/rv1768.py start --voodoo --opdracht "-width 640 -verite" --vrtjtag vrtjtag
```
Met `deler=18` loopt de Voodoo op 66,7 MHz in plaats van 50. Op de kaart: 29,6 beelden per seconde op 640x480 en 37,3 op 512x384 (op 50 MHz 25,5 en 30,6); de Vérité erbij maakt op 640x480 geen verschil. Zie ronde 63 en 64 in [SPEC_NOTES.md](../SPEC_NOTES.md).
