# De emulator vemu

Een eerste emulator voor de RISC-kern van de Vérité V2x00, geschreven volgens Renditions eigen technische specificatie. Het doel is de stap vóór een FPGA-versie: eerst in software precies krijgen wat de chip doet, en dat daarna in Verilog nabouwen.

## Wat werkt

- **De RISC-kern:** alle instructies uit de tabellen 2.3–2.6 en 2.8–2.10. Dat zijn rekenen (scalair, vector en vector-scalair), vaste-kommavermenigvuldiging, f2i, schuiven, vergelijken, laden en opslaan (big-endian, geschaalde offsets, verspreide bytes), sprongen met delay slot, step-instructies, draws en tri.
- **Het registerbestand:** 32 constanten, speciale registers, indirecte vensters via Seg en 128 algemene registers.
- **FIFO's** met de juiste diepte. De RISC wacht als de invoer leeg of de uitvoer vol is.
- **Host-interface:** FIFO-poorten met byteswap, Status, Intr, Debug (vasthouden, stap voor stap, soft reset) en StateIndex/StateData (tabel 10) om toestand te lezen en instructies in te schrijven, waarmee ook registers en pc bereikbaar zijn.
- **Opstarten** vanaf de resetvector in de BIOS-ROM (0xFFFFFFF0), of direct een microcode-ELF laden.
- **Fill Engine** (0xE7–0xEF) en **Pixel Engine**: parallelle draws, draw1–5 (lijnen) en driehoeken met Z-buffer, textuur, mist, blending, dithering, ROP's en scissor.
- **Disassembler en opcode-statistiek** voor microcodebestanden.
- **Driehoekenlog:** elke `tri` schrijft zijn parameters weg (XTop, YTop, gradiënten en zo verder).

## Met echte microcode

De microcode uit Renditions V2200-driver (`V20002D.UC`, `V2000GL.UC`) blijkt uit gewone ELF-bestanden te bestaan, inclusief symbolen. `vemu` laadt ze direct:

```sh
./vemu --hist V20002D.UC                 # (op de .text-sectie) welke opcodes, hoeveel onbekend
./vemu --elf-dis V20002D.UC > 2d.dis     # disassembly met de originele labels
./vemu --elf V20002D.UC                  # opstarten: wacht daarna in ReadFifo op opdrachten
python3 tools/uc_table.py V20002D.UC     # de 79 opdrachten van de 2D-microcode
python3 tools/uc2d_demo.py V20002D.UC demo.png   # opdrachtstroom erdoor, framebuffer als PNG
```

Resultaat: beide bestanden worden volledig gedecodeerd en starten op. De 2D-microcode tekent via `Setup`, `Spr1` en `FillRectSolid` een testbeeld (`docs/demo2d.png`): 131 opdrachtwoorden, 5722 RISC-instructies, 2440 draws. De echte code bewees meteen één aanname fout: `getpc` geeft het adres + 8.

De driverbestanden zitten niet in dit pakket. Gebruik je eigen kopie.

Zie `SPEC_NOTES.md` voor wat uit de specificatie komt, wat is aangenomen en wat nog ontbreekt.

## Tests

```sh
make test
```

110 testprogramma-controles en 18 host-interfacecontroles, allemaal geslaagd: Fibonacci met delay slot, big-endian geheugen, FIFO-echo en wachten op een lege FIFO, vectorbewerkingen en indirecte registers, vaste komma en f2i, tri, opstarten vanuit de ROM, stap voor stap via het Debug-register, byteswap op de FIFO-poorten, Z-buffer, blending, mist, dithering en textuur, clip en sort, Flag/Comm/Status, de Fill Engine met kleurpixels uit de FIFO, en draw1–5 met lijnen, spans en dots, het patroonregister, ChromaKey, YUV naar RGB, BGR, PMask, Pick en mono.

## Gebruik

```sh
make                                   # bouwt vemu
python3 tools/vasm.py prog.s prog      # assembleren -> prog.ram.bin / prog.rom.bin
./vemu --load prog.ram.bin@0 --start 0x100 --trace
./vemu --rom bios.bin                  # start op de resetvector in de ROM
./vemu --load prog.ram.bin@0 --start 0x100 --fifo 10,20,30 --trilog tri.txt
./vemu --dis microcode.uc@0x0          # disassembleren (big-endian woorden)
./vemu --hist microcode.uc             # welke opcodes gebruikt een microcodebestand?
```

**Een goede eerste stap met echte microcode:** draai `--hist` op de microcodebestanden (`.uc`) uit drivers of games die je zelf bezit. Het aandeel "niet te decoderen" laat zien hoe volledig de opcodetabellen zijn. Let op: zo'n bestand kan een kop hebben, dus de eerste woorden kunnen onzin opleveren.

## Bestanden

| | |
|---|---|
| `src/verite.h`, `src/verite.c` | de emulator: kern, registers, FIFO's, host-I/O, disassembler (~550 regels C) |
| `src/main.c` | de opdrachtregel `vemu` |
| `tools/vasm.py` | assembler (syntaxis zoals de disassembler) |
| `tools/uc_table.py` | dispatch-tabel van een microcode-ELF uitlezen |
| `tools/uc2d_demo.py` | 2D-opdrachten door de echte microcode sturen, framebuffer als PNG |
| `tools/ucgl_demo.py` | 3D-opdrachten door de echte OpenGL-microcode sturen, framebuffer als PNG |
| `docs/demogl.png` | testbeeld van de OpenGL-microcode: Z-buffer, mist, blending, textuur |
| `docs/demogl_vormen.png` | tweede testbeeld (`--vormen`): lijnen, gladde lijnen, strip, waaier, punten en dots |
| `docs/demo2d_patronen.png` | 2D-testbeeld (`uc2d_demo.py --patronen`): arcering, stippellijnen, penselen en 1-bit bitmaps |
| `docs/demo2d_schalen.png` | 2D-testbeeld (`uc2d_demo.py --schalen`): StretchBlt, doorzichtige kleur en bilineair schalen |
| `docs/demo2d_video.png` | 2D-testbeeld (`uc2d_demo.py --video`): YUV 4:2:2 naar RGB, ook geschaald en doorzichtig |
| `docs/demo2d_mpeg.png` | 2D-testbeeld (`uc2d_demo.py --mpeg`): MPEG-bewegingscompensatie en YUV 4:2:0 |
| `docs/demo2d.png` | testbeeld, getekend door de originele 2D-microcode in de emulator |
| `rtl/` | de RISC-kern, de Fill Engine, de Pixel Engine, de driehoeksengine, caches en geheugenregeling in SystemVerilog, met testbank |
| `tools/rtl_cmp.py` | RTL en emulator per instructie vergelijken |
| `tests/` | testprogramma's, `run_tests.py` en `test_host.c` |
| `SPEC_NOTES.md` | specificatie tegenover aannames, open vragen, volgende stappen |

## Op weg naar de FPGA

De RISC-kern, de Fill Engine, de Pixel Engine en de driehoeksengine bestaan nu ook in SystemVerilog (`rtl/`, zie `../rtl/README.md`) en doen hetzelfde als de emulator:
`make rtl-test` (vereist Icarus Verilog).

Hoe het daarna verder ging, met een complete pc op een FPGA, staat in [UITLEG.md](UITLEG.md).

## Nieuw: kopiëren, ROP's en tekst

De 2D-microcode tekent nu ook schermkopieën (ScreenBlt, ook overlappend), ROP-vullingen (zoals XOR) en tekst
(DrawGlyphs met 1-bit tekenbitmaps). Zie `docs/demo2d.png` en `SPEC_NOTES.md`.

![2D-microcode](demo2d.png)

## Een x86-programma

`pc/demo.asm` zoekt de Vérité op de PCI-bus en laat haar een belichte ring tekenen: `python3 tools/pc_demo.py ring.gif`. Zie `pc/README.md`.

## Eigen microcode

`microcode/water.s` is een eigen demo: spiegelend water met een berekening per pixel (een "pixelshader"), helemaal los van de
Rendition-microcode en dus zonder driverbestanden te draaien. Vereist Pillow en numpy.

```sh
python3 tools/water_demo.py water.gif          # bewegend; water.png geeft één beeld
python3 tools/water_demo.py --meet             # één beeld in de RTL, met het aantal cycli (vereist iverilog)
```

![water](demo_water.gif)

`microcode/tnl.s` doet transform en lighting op de kaart zelf: het model staat in het kaartgeheugen en de pc stuurt per beeld 23 woorden
(matrix, licht, aantallen). Ook dit is eigen code zonder driverbestanden.

```sh
python3 tools/tnl_demo.py knoop.gif            # ook --model ring of bol, en --delen 0.5 voor een grover model
python3 tools/tnl_demo.py --meet               # cycli per hoekpunt en per driehoek in de RTL (vereist iverilog); --geheugen 0 ideaal, 1 blok-RAM, 2 SDRAM
```

![transform en lighting](demo_tnl.gif)

**Vlucht over een landschap** (`microcode/landschap.s`): bergen met textuur, mist en een meer dat ze spiegelt, uitgerekend op de RISC-kern.
De zon komt op en gaat onder; de kern rekent ook het zonlicht en de slagschaduwen uit.

```sh
python3 tools/landschap_demo.py vlucht.gif     # rondvlucht; vlucht.png geeft één beeld
python3 tools/landschap_demo.py --meet         # één beeld in de RTL, met het aantal cycli (duurt enkele minuten)
```

![vlucht over een landschap](demo_landschap.png)

`microcode/snelblt.s` is een eigen, snellere inlaadroute voor plaatjes en video; `microcode/snellijn.s` een snellere lus voor gladde
OpenGL-lijnen. `tools/uc_plan.py` zet de voorbereiding van OpenGL-driehoeken in een snellere volgorde. Zet alles in een lokale kopie van de microcode met:

```sh
python3 tools/uc_patch.py drv/V20002D.UC drv/V20002D_snel.UC
python3 tools/uc_patch.py drv/V2000GL.UC drv/V2000GL_snel.UC
```

De kopieën bevatten microcode van Rendition en zijn alleen voor lokaal gebruik. De voorwaarden en metingen staan in SPEC_NOTES.md, ronde 9 tot en met 11.
