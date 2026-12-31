# Een Rendition Vérité, nagebouwd: van emulator tot spelende pc op een FPGA

> **In short (English):** a from-scratch recreation of the 1997 Rendition Vérité V2100/V2200 graphics chip, first as a C emulator that runs the
> original microcode, then in SystemVerilog on a Microsoft Catapult 1768 card (Intel Arria 10). Around it sits a complete DOS PC, with VGA, a Voodoo 1
> and a Sound Blaster 16. It runs FreeDOS, vQuake and GLQuake; picture and sound are streamed over the JTAG cable to a browser.
> The documentation and code comments are in Dutch.

![GLQuake op de FPGA](docs/schermen/glquake_voodoo.jpg)

*GLQuake op 640x480, van de FPGA-kaart afgelezen.*

De Vérité was een van de eerste 3D-kaarten voor de pc. In plaats van alleen vaste rekenblokken zat er een kleine programmeerbare processor in, en
juist daar maakt dit project gebruik van. Het begon met een emulator in C, om precies vast te leggen wat de chip doet. Daarna is dezelfde chip in
SystemVerilog gebouwd en per instructie met de emulator vergeleken. Omdat een videokaart zonder pc niet veel doet, is de pc eromheen er ook bij gekomen.

De kaart heeft geen beeldscherm-, toetsenbord- of geluidsaansluiting. Alles loopt over de USB-JTAG-kabel: een JPEG-encoder op de FPGA verkleint
het beeld, het geluid reist mee, en een webpagina op een laptop of tablet laat het zien en horen en stuurt toetsen terug.

## Wat er draait

| | |
|---|---|
| ![vQuake](docs/schermen/vquake_verite.jpg) | **vQuake op de Vérité.** De Quake-versie voor kaarten van Rendition, met Renditions eigen microcode op onze nagebouwde kern. |
| ![GLQuake](docs/schermen/glquake_e1m1.jpg) | **GLQuake op de Voodoo 1.** QDOS met de echte Glide-bibliotheek. De Voodoo zelf is [zSST](https://github.com/nand2mario/zSST); wij hebben hem aangesloten en er vijf fouten in hersteld. |
| ![GLQuake op de Voodoo 2](docs/schermen/glquake_voodoo2.jpg) | **GLQuake op de Voodoo 2.** Dezelfde kaart met een eigen voorstuk dat de driehoeken in de chip opzet, en een tweede textuureenheid. De echte Glide voor de Voodoo 2 werkt ermee. Zie [pc/README.md](pc/README.md). |
| ![GLQuake met eigen laag](docs/schermen/glquake_eigen_laag.jpg) | **GLQuake op de Voodoo 2 met onze eigen tekenlaag**, zonder Mesa en Glide: 24,6 in plaats van 20,3 beelden per seconde. De Vérité kan de muren omrekenen. Zie [pc/README.md](pc/README.md#glquake-op-de-voodoo-2-met-een-eigen-tekenlaag). |
| ![FreeDOS](docs/schermen/freedos.jpg) | **FreeDOS** op de z86-processor, met een schijf die in het DDR4 van de kaart staat. |
| ![landschap](docs/demo_landschap.png) | **Eigen microcode:** een vlucht over een landschap met textuur, mist, spiegelend water, slagschaduwen, dag en nacht, uitgerekend op de RISC-kern van de Vérité. |
| ![Quake op RISC-V](docs/schermen/quake_riscv_kaart.jpg) | **Quake zonder pc** op de FPGA-kaart (46 beelden per seconde op 320x200): een kleine RISC-V rekent, de Vérité tekent. Zie [docs/RISCV.md](docs/RISCV.md). |
| ![Vérité en Voodoo samen](docs/schermen/koppeling.jpg) | **Twee kaarten, een beeld**: de Vérité rekent (transform en lighting), de Voodoo tekent. Zie [docs/KOPPELING.md](docs/KOPPELING.md). |
| ![GLQuake onder DOS](docs/schermen/glquake_verite.jpg) | **GLQuake op de Vérité onder DOS** op de FPGA-kaart: onze eigen tekenlaag, met de originele OpenGL-microcode. Zie [pc/README.md](pc/README.md#glquake-voor-dos). |

![water](docs/demo_water.gif) ![transform en lighting](docs/demo_tnl.gif)

*Links water met een berekening per beeldpunt, een soort pixelshader. Rechts transform en lighting op de videokaart zelf. Beide zijn eigen microcode en draaien
ook in de emulator, zonder bestanden van derden.*

## Hoe snel is het?

Gemeten op de kaart met `timedemo demo1` (969 beelden). *Stand 0* is de klok van 57 MHz, *stand 3* is overgeklokt naar 76 MHz.

| Spel | Resolutie | Stand 0 | Stand 3 |
|---|---|---|---|
| vQuake op de Vérité | 320x200 | 24,8 | 32,2 |
| vQuake op de Vérité | 640x480 | 15,2 | 19,1 |
| GLQuake op de Vérité, met geluid | 320x200 | – | 29,7 |
| GLQuake op de Vérité, met geluid | 640x480 | – | 15,9 |
| GLQuake op de Voodoo, zonder geluid | 640x480 | – | 16,9 |
| GLQuake op de Voodoo, met geluid | 640x480 | – | 16,6 |

**En toen?** vQuake loopt hiermee ongeveer als op een Vérité V1000 met een AMD K5 PR166. Een echte Voodoo 1 haalde in GLQuake 27 tot 34 beelden per seconde. De [vergelijking met echte kaarten](docs/VERGELIJKING.md) gebruikt onder meer metingen uit 1997 en 1998 van Bjorn3D.

Bij vQuake is de processor meestal de rem, niet de videokaart; bij GLQuake is het de Voodoo zelf. Hoe dat is uitgezocht en wat er aan te doen was, staat in het [logboek van vQuake](docs/LOGBOEK_VQUAKE.md):
van 10,1 naar 24,8 beelden per seconde op 320x200.

## Hoe zit het in elkaar?

![Schema: de pc op de FPGA en de weg naar de browser](docs/schema_pc.svg)

Lees verder in **[docs/UITLEG.md](docs/UITLEG.md)**: wat elk blok doet, hoe een driehoek op het scherm komt, hoe het beeld door een dunne kabel past en hoe
alles wordt getoetst.

## Zelf proberen

**Zonder FPGA**, met alleen een C-compiler en Python 3:

```sh
make                                      # bouwt de emulator
make test                                 # alle controles van de emulator
pip install pillow numpy
python3 tools/water_demo.py water.gif     # eigen microcode; ook tnl_demo.py en landschap_demo.py
```

**De RTL toetsen** (met Icarus Verilog): `make rtl-test`. **De pc in simulatie** vraagt Verilator 5, yasm, QEMU en de broncode van z86; zie [pc/README.md](pc/README.md).

**Op de kaart** heb je een Catapult 1768 nodig, Quartus Pro met een licentie voor de Arria 10, en geduld: een synthese duurt ruim drie uur. Zie [fpga1768/README.md](fpga1768/README.md).
**Zet er een ventilator op; zonder koeling wordt de kaart snel te heet.**

Drivers, BIOS'en, spellen en kant-en-klare FPGA-bestanden zitten er niet bij. Wat je zelf moet halen, staat in [docs/DERDEN.md](docs/DERDEN.md).

## Documentatie

| Document | Waarover |
|---|---|
| [docs/UITLEG.md](docs/UITLEG.md) | het hele ontwerp in gewone taal: begin hier |
| [docs/EMULATOR.md](docs/EMULATOR.md) | de emulator `vemu`, de assembler, de demo's en eigen microcode |
| [SPEC_NOTES.md](SPEC_NOTES.md) | alle technische bevindingen in 57 rondes: wat uit de specificatie komt, wat gemeten is en wat is aangenomen |
| [rtl/README.md](rtl/README.md) | de chip in SystemVerilog en hoe hij met de emulator wordt vergeleken |
| [pc/README.md](pc/README.md) | de DOS-pc: VGA, schijf, toetsenbord, Voodoo, geluid, en het bouwen in simulatie |
| [fpga1768/README.md](fpga1768/README.md) | het bordontwerp: DDR4, JTAG, JPEG-encoder, synthese |
| [docs/DOS_PLAN.md](docs/DOS_PLAN.md) en [docs/PC_PLAN.md](docs/PC_PLAN.md) | de plannen, met uitkomsten per stap; Windows 95 is nog een doel |
| [docs/LOGBOEK_VQUAKE.md](docs/LOGBOEK_VQUAKE.md) | hoe vQuake aan de praat kwam, inclusief een fout in de processor |
| [docs/BITNET_ONDERZOEK.md](docs/BITNET_ONDERZOEK.md) | een ternair taalmodel (BitNet) op dezelfde kaart: het kleine model `trit` schrijft er ruim 3.800 tokens per seconde; de grote modellen zijn doorgerekend met `tools/bitnet_model.py` |
| [bitnet/README.md](bitnet/README.md) | de code van dat taalmodel: in C, in SystemVerilog, het bordontwerp en de livepagina |
| [docs/NEEDLE_ONDERZOEK.md](docs/NEEDLE_ONDERZOEK.md) | kan een beslismodel (Needle 3, Strands Decider) op deze kaart, en hoe goed kiest het? |
| [needle/README.md](needle/README.md) | Needle 3 in C met alleen gehele getallen, met proef en toets |
| [docs/VERGELIJKING.md](docs/VERGELIJKING.md) | onze snelheid naast die van echte kaarten, met bronnen |
| [docs/RISCV.md](docs/RISCV.md) | Quake op een RISC-V met de Vérité, zonder x86 en zonder DOS |
| [docs/KOPPELING.md](docs/KOPPELING.md) | de Vérité als rekenaar voor de Voodoo, met metingen en een vergelijking met de GeForce 256 |
| [docs/DERDEN.md](docs/DERDEN.md) | bronnen, licenties van anderen en wat niet is meegeleverd |

In de documenten staat achter elke bewering waar die vandaan komt: `[S]` specificatie, `[M]` zelf gemeten, `[B]` uit een andere bron, `[A]` aanname.

## Wat nog niet af is

- Er is nog niet vergeleken met een **echte V2100 of V2200**. Wat de specificatie openlaat, zoals de afronding in de kleurpijplijn, is een aanname.
- De nieuwste versie, met geluid, **mist de timing met 0,025 ns** in het zwaarste geval (100 °C). Hij draait goed op de gekoelde kaart, maar gegarandeerd is dat niet. Stand 1 tot 3 is altijd overklokken.
- Er is geen muis, geen diskette en geen DMA van de Vérité. Windows 95 is nog niet geprobeerd.
- Van de Vérité ontbreekt `aaedge`, een vorm van de driehoeksopdracht.

## Verantwoording

Dit project is gemaakt samen met Claude, een AI-assistent van Anthropic: die schreef het grootste deel van de code en de teksten, in opdracht van en getoetst op de hardware van de eigenaar.

De eigen code en teksten vallen onder [Apache 2.0](LICENSE); `pc/qemu/verite_pci.c` en in `riscv/` de bestanden `sys_rv.c`, `vid_rv.c`, `vid_gl_rv.c` en `profiel.c`, en `pc/quake/vid_vrt.c`, zijn GPL-2.0-or-later. Copyright 2026 eelcor.

Dit is een hobbyproject zonder band met Rendition, 3dfx, id Software, Creative, Microsoft of Intel. Quake en de afgebeelde spelbeelden zijn van id Software; merknamen zijn van hun eigenaren.
