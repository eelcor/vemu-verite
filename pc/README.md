# De eerste pc met de Vérité

![de ring](../docs/demo_pc.gif)

`demo.asm` is een x86-programma dat zonder BIOS uit een ROM van 64 KB start. Het zoekt de Vérité op de PCI-bus, geeft haar een plek in
het geheugen, laadt de microcode, rekent een ring uit en laat hem draaien. Per beeld stuurt de processor 23 woorden; het draaien, belichten
en tekenen van 512 hoekpunten en 1024 driehoeken doet de Vérité met `microcode/tnl.s`.

Wat het programma achter elkaar doet, staat met tussenkopjes in de broncode. Een echte driver doet dezelfde stappen:
PCI afzoeken, vensters instellen, SoftReset en HoldRISC, bytevolgorde kiezen met MemEndian, laden met `rep movsd`, een sprong afdwingen via
StateData en StepRISC, loslaten, en daarna alleen nog de FIFO vullen, op Status wachten en FrameBaseA omzetten bij de beeldwissel.

| Bestand | Wat |
|---|---|
| `demo.asm` | het programma (yasm) |
| `vrt_host.sv` | de PCI-kant van de Vérité: configuratie, vensters, registers, FIFO-poorten. Bovenin staat wat er nog niet in zit. `RIJ` = 15 zet een wachtrij van 32768 woorden voor de FIFO, 0 is zoals de echte chip |
| `voodoo_host.sv`, `voodoo.sv` | een Voodoo 1 als tweede PCI-kaart: PCI-kant, geheugenbrug en beeldstand, en de koppeling met [zSST](https://github.com/nand2mario/zSST) (Apache 2.0, niet meegeleverd). Met een wachtrij van 32768 woorden (ronde 47). Zie ronde 41 in `SPEC_NOTES.md` |
| `voodoo_demo.asm` | ROM die de Voodoo zoekt, aanzet en er een driehoek met textuur mee tekent; de registerwaarden komen uit `tools/voodoo_demo.py` |
| `zsst_herstel.py` | herstelt een fout in zSST (het beeldvenster wisselde niet mee) zonder die bron te wijzigen; de bouwscripts doen dit zelf. Laat de chip ook lege punten overslaan. Zie ronde 45 en 59 |
| `voodoo_lod.sv` | het textuurniveau per beeldpunt voor de Voodoo, aangesloten door `zsst_herstel.py` (ronde 49); toets `tb_voodoo_lod.sv` |
| `tb_voodoo_host.sv`, `tb_voodoo.sv` | toetsen: de PCI-kant zonder chip (Icarus) en met zSST maar zonder processor (Verilator) |
| `pc_klein.sv` | z86, 64 KB geheugen en de overgang naar de klok van de Vérité |
| `tb_pc.sv`, `bouw.sh` | alles samen in Verilator; `bouw.sh ... bord` doet het bordontwerp van de 1768 via JTAG |
| `tb_host.sv` | `vrt_host` met de chip, zonder processor (Icarus) |
| `tb_speel.sv` | hetzelfde in Verilator: speelt een lange busstroom uit QEMU af |
| `speel.c` | speelt de busopdrachten uit `tb_pc` na op vemu |
| `fpu.asm` | meten op de pc: klokken per kommagetal-bewerking (ROM voor de simulatie; de DOS-versie is niet geprobeerd) |
| `kosten.asm`, `tel.asm` | meten op de pc: klokken per FIFO-woord en geheugenactie, en de prestatietellers van de z86 (DOS-programma's; `kosten.asm` ook als ROM voor de simulatie) |
| `vquake_fifo.asm` | snellere FIFO-routine voor vQuake, erin gezet door `tools/vquake_snel.py` |
| `vquake_ruimte.asm` | kortere routine voor vQuake die ruimte in de opdrachtbuffer reserveert, ook via `tools/vquake_snel.py` |
| `z86_herstel.py`, `deling.asm` | herstelt een fout in de z86 (dode delingen) in een eigen kopie; de bouwscripts en `quartus.py` doen dat vanzelf. `deling.asm` lokt de fout uit |
| `geluid.sv`, `geluid_herstel.py`, `geluid.sdc` | Sound Blaster 16 met OPL3 om de bron van z86_pc heen: DMA langs de caches, menger, omzetten naar 44100 Hz (ronde 52) |
| `geluid.asm`, `tb_geluid.sv` | testprogramma voor het geluid (ROM van 64 KB) en een testbank zonder processor |
| `pc_pll.py` | laat Quartus de PLL voor de eigen processorklok maken: `pc_pll.py <map met quartus> <project>/ip <MHz>`; nodig bij `klok=`. Maakt ook drie snellere klokken (1,11, 1,25 en 1,33 keer), te kiezen met `tools/dos1768.py ... --stand 1` tot `3`; die toetst Quartus niet |
| `klokkies.sv`, `tb_klok.sv` | kiest een van de vier klokken zonder halve pulsen, met toets |
| `pc_rv.sv`, `rv_brug.sv`, `quartus_rv.py`, `bouw_rv.sh` | een RISC-V op de plaats van de DOS-pc; zie [docs/RISCV.md](../docs/RISCV.md) |
| `quartus.py`, `pc.sdc`, `draai.sh`, `bewaakt.sh` | Quartus-project voor de 1768, het script dat alle stappen draait, en de bewaking tegen vastlopers |

## Proberen

```sh
python3 tools/pc_demo.py ring.gif                        # processor: QEMU, Vérité: vemu
python3 tests/pc_test.py                                 # ook `make pc-test`
```
Met de echte z86 erbij (Verilator 5; [z86](https://github.com/nand2mario/z86), Apache 2.0, is niet meegeleverd):
```sh
make -C ../z86 microcode-rtl
DRADEN=6 pc/bouw.sh ../z86 /tmp/pc
python3 tools/pc_demo.py --rom /tmp/pc/run/demo.hex --stop 3
(cd /tmp/pc/run && ../tb_pc +bus=bus.txt +mem=mem.txt)   # ongeveer 2 minuten
python3 tests/pc_test.py /tmp/pc/run/bus.txt /tmp/pc/run/mem.txt
```
Of de processor netjes op de beeldwissel wacht, toets je in een paar seconden met dezelfde `tb_pc` en een andere ROM; achter "te vroeg verder" moet 0 staan:
```sh
python3 tools/pc_demo.py --rom /tmp/pc/run/demo.hex --wisseltest
(cd /tmp/pc/run && ../tb_pc)
```
Quartus Pro 25.3 weigert soms te starten, met `Cannot identify the client`, ook bij alleen `--version`. Gemeten op 24 dec 2026: of
het lukt, hangt af van het tijdstip en wisselt op hele tientallen seconden. Eerst lukte het een minuut lang alleen in seconde 0 tot 10, een paar minuten
later juist altijd behalve in seconde 0 tot 10. Tot aan de fout leest een mislukte start dezelfde bestanden als een gelukte, en hij zoekt geen contact met een
licentieserver. Het lijkt dus een interne controle van Quartus op de klok; waarom die soms afkeurt, is onbekend. Een stap die eenmaal loopt, heeft er geen last van.
`draai.sh` probeert het bij die melding na 2 seconden opnieuw en stopt bij elke andere fout. Blijft Quartus daar hangen (twee minuten bijna geen rekentijd en geen
nieuwe regels in het logboek), dan stopt het script die stap met zijn hulpprocessen en begint het hem opnieuw.
Dat doet `bewaakt.sh`, en dat werkt om elke stap heen, ook om het maken van de geheugenregelaar en de PLL (`bewaakt.sh ip.log python3 ddr4_ip.py ...`). Na acht keer
hangen geeft het op en komt er `MISLUKT` in `stand.txt`. `tools/bouwwacht.sh <machine> <map>` wacht op afstand op een bouw en stopt met `ALARM` als er iets mislukt of als er
drie minuten geen teken van leven is, ook als de bewaking zelf weg is. Toetsen: `tests/bewaakt_test.sh` (Linux).

Dit is geen gewone pc: er is geen BIOS, schijf of interrupt. Het toetsenbord zit op poort 60 en 64, zonder interrupt.

## De DOS-pc

`pc_dos.sv` is een gewone pc, naar keuze met de Vérité als PCI-kaart: z86 met caches, 16 MB geheugen (met `-GMB=32`, `64` of `128` meer; op het bord 128), interrupts, tijdklok, CMOS, toetsenbord en een schijf. Geheugen en schijf liggen samen
achter één geheugenpoort, op de kaart het DDR4 van de kaart. Hij draait ook op de kaart; plan en uitkomsten staan in `docs/DOS_PLAN.md`.

| Bestand | Wat |
|---|---|
| `pc_dos.sv` | de pc: geheugenbrug, poorten, CMOS vullen, aansluiting van de VGA |
| `vga.sv`, `tb_vga.sv` | VGA met 256 KB; `make vga-test` vergelijkt hem met QEMU |
| `bench.asm`, `plasma.asm` | processorbenchmark en VGA-demo voor DOS; `python3 tools/dos.py programmas <schijf>` zet ze erop |
| `ide_schijf.sv`, `toetsenbord.sv` | schijf en 8042, zelf gemaakt en los te toetsen met `tb_delen.sv` (Icarus, in `make dos-test`) |
| `rom_proef.asm` | ROM die onze eigen ROM aanroept en nakijkt: adressen van Vérité en Voodoo, en leeg geheugen boven 16 MB |
| `test_dos.asm` | ROM die geheugen (ook boven 16 MB), A20, IRQ0, IRQ1, IRQ14, CMOS, beeldstraal, schijf, een herstart en een VGA-beeld toetst; draait ook in QEMU |
| `tb_dos.sv`, `bouw_dos.sh` | de hele pc in Verilator, met een model van het geheugen |

PIC, PIT, RTC en de I/O-brug komen uit [z86_pc](https://github.com/nand2mario/z86_pc) en zijn, net als z86, niet meegeleverd. Geef bestanden met hun volledige pad:
```sh
pc/bouw_dos.sh ../z86 ../z86_pc /tmp/dospc -GSNEL=1
yasm -f bin -o /tmp/dospc/test.rom pc/test_dos.asm
/tmp/dospc/draai +bios=/tmp/dospc/test.rom +stop +herhaal=100000                    # elf keer OK, dan KLAAR; minder dan een minuut
python3 tools/dos.py codes "echo bewaard > proef.txt" "dir proef.txt" > /tmp/dospc/codes.hex
D=$PWD/pc/dos; /tmp/dospc/draai +bios=$D/boot0.rom +vga=$D/VGABIOS-lgpl-latest.bin +schijf=$D/dos.img +codes=/tmp/dospc/codes.hex \
    +scherm=/tmp/dospc/scherm.txt +uit=/tmp/dospc/na.img +max=90000000              # FreeDOS; duurt ongeveer een half uur
python3 tools/dos.py lees /tmp/dospc/na.img PROEF.TXT
```
De tijdklok loopt in de testbank vijf keer zo snel als op de kaart (`HZ` = 10 MHz), anders duurt de opstart een uur. Zonder `-GSNEL=1` heeft het geheugen een eigen klok, zoals op de kaart.

Met de Vérité erbij (`-GVRT=1`, 8 MB kaartgeheugen) komen er twee onderdelen bij in het testprogramma, dertien in totaal. Onze ROM is te toetsen met dezelfde opstartsector als in QEMU:
```sh
pc/bouw_dos.sh ../z86 ../z86_pc /tmp/vrtpc -GSNEL=1 -GVRT=1
/tmp/vrtpc/draai +bios=/tmp/dospc/test.rom +stop +herhaal=100000                    # dertien keer OK, ongeveer 2 minuten
python3 tools/vrtbios.py /tmp/vrtpc/vrt.rom
yasm -f bin -o /tmp/vrtpc/boot.img tests/vrtbios_boot.asm && truncate -s 32M /tmp/vrtpc/boot.img
/tmp/vrtpc/draai +bios=$D/boot0.rom +vga=$D/VGABIOS-lgpl-latest.bin +rom=/tmp/vrtpc/vrt.rom +schijf=/tmp/vrtpc/boot.img +stop    # eindigt met kleur=00445566 en KLAAR
```
Met een Voodoo ernaast (`ZSST=<map> ... -GVDX=1`, met of zonder `-GVRT=1`); `voodoo_test.py` vergelijkt het beeld met het rekenmodel:
```sh
python3 tests/voodoo_test.py --zsst ../zSST                                          # zonder processor, minder dan een minuut
ZSST=../zSST pc/bouw_dos.sh ../z86 ../z86_pc /tmp/vdxpc -GSNEL=1 -GVRT=1 -GVDX=1
python3 tools/voodoo_demo.py --tabel /tmp/vdxpc/voodoo.inc && yasm -f bin -I /tmp/vdxpc/ -o /tmp/vdxpc/voodoo.rom pc/voodoo_demo.asm
/tmp/vdxpc/draai +bios=/tmp/vdxpc/voodoo.rom +stop +dmem=/tmp/vdxpc/mem.txt          # zeven keer OK, dan KLAAR; minder dan een minuut
python3 tests/voodoo_test.py --mem /tmp/vdxpc/mem.txt 0 /tmp/vdxpc/beeld.png
yasm -f bin -o /tmp/vdxpc/rom_proef.rom pc/rom_proef.asm; python3 tools/vrtbios.py /tmp/vdxpc/vrt.rom
/tmp/vdxpc/draai +bios=/tmp/vdxpc/rom_proef.rom +rom=/tmp/vdxpc/vrt.rom +stop        # zeven keer OK en "10 MB (hex)"; met -GMB=32 "20", maar dat duurt tien minuten
# het hele bord, met de beelduitvoer via de JPEG-encoder (paar minuten); q.hex: python3 tests/dos_beeld.py q
ZSST=../zSST DRADEN=6 pc/bouw.sh ../z86 /tmp/vdxbord dos $PWD/../z86_pc voodoo
(cd /tmp/vdxbord/run && ../tb_1768dos +voodoo +rom=/tmp/vdxpc/voodoo.rom +q=/tmp/q.hex +vuit=/tmp/vdxbeeld)
python3 tests/voodoo_test.py --bord /tmp/vdxbeeld /tmp/vdxbeeld.png
```
Met `VOODOO2=1` ervoor maken `pc/bouw_dos.sh` en `pc/bouw.sh` er een Voodoo 2 van; dezelfde proeven horen dan ook te slagen. Zie ronde 57 in `SPEC_NOTES.md`.

| Bestand | Wat |
|---|---|
| `voodoo2_voor.sv` | opdrachtenrij (CMDFIFO), driehoeken opzetten en de extra registers van de Voodoo 2 |
| `voodoo2_tmus.sv` | twee textuureenheden van zSST achter elkaar |
| `voodoo_sim.sv`, `qemu/voodoo_model.cpp`, `qemu/voodoo_pci.c` | de RTL van de Voodoo als PCI-kaart in QEMU |

```sh
python3 tests/voodoo2_test.py                          # voorstuk naast het rekenmodel tools/voodoo2_model.py (Icarus)
python3 tests/voodoo2_test.py --zsst ../zSST           # de hele kaart in Verilator, vlak met twee texturen
sh pc/qemu/bouw.sh                                     # QEMU met onze kaarten
python3 tools/voodoo_qemu.py cc ../zSST /tmp/vd2 && python3 tools/voodoo_qemu.py lib /tmp/vd2
python3 tools/voodoo2_schijf.py pc/dos/qdos.img <QDOS>/voodoo/cvg/glide3x.dxe pc/dos/qdos_v2.img   # schijf voor de kaart: Glide voor de Voodoo 2 en de juiste gamma
GL=fxmesa AANTAL=9 python3 tools/voodoo_qemu.py start /tmp/vd2 /tmp/vd2uit 30     # QDOS met de echte Glide; EEN=1 bij cc en start is een Voodoo 1
```
`+vbeeld=bestand` bewaart het beeld van de Vérité: een regel met breedte, hoogte, formaat en regelafstand, dan de rijen.

Is de z86 goed hersteld? `yasm -f bin -o /tmp/deling.bin pc/deling.asm && /tmp/dospc/draai +bios=/tmp/deling.bin +stop` hoort `0000 0000 0000 KLAAR` te geven (zonder herstel `0006 0000 0000`).
`VRT_DOSSIM=/tmp/dospc/draai make dos-test` neemt die proef mee.

Een busstroom van QEMU (`-device verite,fifo=stroom.txt`) speel je af zonder processor. Het geheugen na afloop hoort gelijk te zijn aan dat van vemu na dezelfde regels:
```sh
verilator --binary --timing -O3 --no-assert -Wno-fatal -Wno-lint -Wno-style --top-module tb_speel --Mdir /tmp/speel \
    rtl/{vrt_delen,risc_core,geheugen,fill_engine,driehoek,kleurpijp,pixel_engine,verite_chip,crtc}.sv pc/vrt_host.sv pc/tb_speel.sv
/tmp/speel/Vtb_speel +stroom=stroom.txt +start=1000 +uit=na.mem
/tmp/speel/Vtb_speel +stroom=stroom.txt +start=1000 +per=3400 +reken=255000 +woord=6 +vanaf=2100000 +tot=2700000   # hoe lang wacht de pc op de FIFO?
```
De ROM schrijft het kleurentabelprogramma met losse instructies, dus dat staat niet in de stroom: zet het er als `MEM40 800 ...` voor (veertien regels). Zonder die regels begint de microcode bij elke kleurentabel opnieuw en loopt de proef vast.
Met `-GRIJ=15` erbij meet je de wachtrij voor de FIFO; het geheugen na afloop hoort gelijk te blijven.

## DOS op de kaart

```sh
python3 pc/quartus.py ../z86 <uitvoermap> ../z86_pc      # Quartus-project met de DOS-pc naast de Vérité
python3 pc/quartus.py ../z86 <uitvoermap> ../z86_pc vrt klok=80   # Vérité als PCI-kaart, en de processor op een eigen klok van 80 MHz
python3 pc/quartus.py ../z86 <uitvoermap> ../z86_pc vrt vol       # met de volledige z86 (drie opdrachten breed) in plaats van de kleine
python3 pc/quartus.py ../z86 <uitvoermap> ../z86_pc vrt vol voodoo=../zSST klok=57   # en een Voodoo 1 ernaast (ronde 43)
python3 pc/quartus.py ../z86 <uitvoermap> ../z86_pc vrt vol voodoo=../zSST voodoo2 geluid klok=57   # Voodoo 2 en geluid (ronde 57)
pc/bouw.sh ../z86 /tmp/dosbord dos $PWD/../z86_pc        # hetzelfde bord in Verilator; met `vrt` erachter hangt de Vérité als PCI-kaart aan de pc, net als bij quartus.py
(cd /tmp/dosbord/run && ../tb_1768dos +rom=/tmp/dospc/test.rom +q=/tmp/q.hex +vuit=/tmp/beeld)   # q.hex: python3 tests/dos_beeld.py q; daarna dos_beeld.py /tmp/beeld
python3 tools/dos1768.py toets --vrtjtag fpga1768/host/linux/op_afstand.sh             # testprogramma op de kaart
python3 tools/dos1768.py voodoo beeld.png --vrtjtag fpga1768/host/linux/op_afstand.sh  # ontwerp met de Voodoo: proefbeeld tekenen en vergelijken
python3 tools/dos1768.py start pc/dos/dos.img --vrtjtag fpga1768/host/linux/op_afstand.sh   # DOS op http://localhost:8769
python3 tools/dos1768.py start pc/dos/dos.img --netwerk mijncode --vrtjtag fpga1768/host/linux/op_afstand.sh   # ook op een iPad in het eigen netwerk
python3 tools/dos1768.py start pc/dos/dos.img --qemu     # dezelfde pagina zonder kaart
```
Een schijf van 32 MB laden duurt ongeveer een minuut. Wat DOS schrijft, komt binnen een seconde in het schijfbestand; stop met Ctrl-C, dan gaat het laatste ook mee. Tekst,
VGA-beeld en het beeld van de Vérité komen vanzelf in beeld; muis en diskette zijn er nog niet.

### Geluid

Met `geluid` achter `pc/quartus.py` (macro `GELUID`) of `-GGELUID=1` bij `pc/bouw_dos.sh` zit er een Sound Blaster 16 met OPL3 in de pc: poort 220, IRQ 5, DMA 1 en 5
(`SET BLASTER=A220 I5 D1 H5 T6`). De kaart zelf en de DMA-regelaar komen uit z86_pc en worden niet meegeleverd; `geluid.sv` is van ons: menger, vaste 44100 Hz, en regels voor
de ring in het DDR4. `dos1768.py` stuurt het geluid naar de browser; daar zet de knop "Geluid aan" het aan (browsers eisen een tik).
`vrtjtag` op de machine met de kaart moet dan opnieuw gebouwd zijn (`fpga1768/host/linux/bouw.sh`).

```sh
make geluid-test                                       # testprogramma in QEMU, en het afspelen in de pagina
python3 tests/geluid_test.py --kaart <map z86_pc>      # geluid.sv in Verilator, elk monster nagekeken bij twaalf beginmomenten
```
Met `--netwerk CODE` is de pagina ook voor andere apparaten op het eigen netwerk te openen, op `http://<adres van de Mac>:8769/CODE/`. Zonder de juiste code antwoordt hij niet. Het is gewoon http: gebruik het alleen op een
netwerk dat je vertrouwt. Op een aanraakscherm staan er knoppen onder het beeld.

## DOS in QEMU

`make dos-test` start FreeDOS met de BIOS die op de kaart komt; zie `docs/DOS_PLAN.md`. De bestanden zijn van derden en staan alleen lokaal in `pc/dos/`:

| Bestand | Herkomst |
|---|---|
| `FD14LITE.img` | `FD14-LiteUSB.zip`, https://www.freedos.org/download/ |
| `boot0.rom` | https://github.com/nand2mario/z86_pc, map `firmware` |
| `VGABIOS-lgpl-latest.bin` | https://github.com/bochs-emu/Bochs, map `bochs/bios/VGABIOS-lgpl` |

```sh
python3 tools/dos.py schijf pc/dos/FD14LITE.img pc/dos/dos.img
python3 tools/dos.py start pc/dos/dos.img --bios pc/dos/boot0.rom --vga pc/dos/VGABIOS-lgpl-latest.bin --typ dir
```

## De Vérité als PCI-kaart in QEMU

`pc/qemu/bouw.sh` bouwt QEMU 11.0.0 met het apparaat `verite` (`pc/qemu/verite_pci.c`, rond `src/verite.c`). De broncode van QEMU (https://download.qemu.org) hoort in `pc/dos/qemu/qemu-11.0.0`.
De ROM voor de kaart is `pc/vrtbios.asm`; `python3 tools/vrtbios.py uit.rom` maakt hem. `make vrtbios-test` toetst ROM en kaart samen met een eigen opstartsector.

```sh
pc/qemu/bouw.sh
make vrtbios-test
python3 tools/vquake.py /tmp/vquake 8 3      # acht beelden van de vQuake-demo, om de 3 seconden
```
Opties van het apparaat: `logboek=` (registers), `fifo=` (FIFO en geheugenvenster, om los na te spelen), `regels=` (hoeveel regels) en `rommel=` (beginwaarde voor willekeurig geheugen en willekeurige registers, zoals op een echte kaart; 0 = alles nul). vQuake en V2DOSFIX zijn van derden en staan alleen lokaal in `pc/dos/`.

## GLQuake voor DOS

`pc/quake/` bouwt GLQuake voor DOS met de tekenlaag uit `riscv/gl_verite.c`. vQuake was de versie van id en Rendition zelf; dit is de gewone GLQuake, met de originele OpenGL-microcode (`V2000GL.UC`).

| Bestand | Wat |
|---|---|
| `vrt_dos.c` | kaart zoeken, vensters openen, microcode laden, beeldstand via de ROM, FIFO vullen |
| `vid_vrt.c` | de aansluiting op de bron van Quake (GPL-2.0-or-later) |
| `bouw.py` | vertaalt alles met [DJGPP](https://github.com/andrewwutw/build-djgpp); toetsenbord en Sound Blaster komen uit Quake zelf |

De chip en de processor werken tegelijk: texturen en beeldwissels gaan ook door de FIFO, en de chip meldt zich na elk beeld. De processor loopt hoogstens een beeld vooruit.

Alle texturen (9 MB) staan in het geheugen van de pc. Op de kaart staat alleen wat nodig is; is die vol, dan gaat de langst ongebruikte textuur eruit. Het programma kijkt zelf of de kaart 4, 8 of 16 MB heeft. Op de FPGA-kaart, `timedemo demo1` met geluid, in beelden per seconde:

| Beeld | 8 MB | beperkt tot 4 MB (`-kaart 4`) |
|---|---|---|
| 320x200 | 29,7 | 29,7 |
| 512x384 | 22,4 | niet gemeten |
| 640x480 | 15,9 | 14,3 |

![GLQuake op de Vérité, van de kaart afgelezen](../docs/schermen/glquake_verite.jpg)

```sh
make glqv-test                                                       # toetsen, zonder Quake, DOS of driver
DJGPP=~/djgpp python3 pc/quake/bouw.py uit                           # uit/GLQVS.EXE
python3 tools/glqv.py schijf quake.img glqv.img uit/GLQVS.EXE V2000GL.UC
python3 tools/glqv.py speel glqv.img proef --opties="-width 320 +timedemo demo1"
```

In DOS: `GLV`, met opties zoals `-width 320` (ook 400, 512, 640 en 800), `-gamma 1` (standaard 0,7: donkere kleuren lichter) en `-nosound`. `-stop +timedemo demo1` zet de meting achter `GLV.TXT`; `-kaart 4` doet alsof er 4 MB op de kaart zit en `-toestand` bewaart bij het afsluiten de registers van de Pixel Engine.

## GLQuake op de Voodoo 2, met een eigen tekenlaag

Dezelfde bron van Quake, met een kleine OpenGL-laag die rechtstreeks de Voodoo 2 aanstuurt, zonder Mesa en Glide ertussen. Met `-verite` rekent de Vérité de hoekpunten van de muren om. De processor haalt die op en brengt ze naar de Voodoo, zoals in een pc van 1998 met beide kaarten had gekund.

| Bestand | Wat |
|---|---|
| `quake/gl_voodoo2.c` | de laag: opdrachtenrij, texturen, knippen, muur en belichting in een doorgang |
| `quake/v2_dos.c` | kaarten zoeken en openen, de microcode voor de Vérité laden |
| `quake/vid_v2.c` | de aansluiting op de bron van Quake (GPL-2.0-or-later) |
| `../microcode/muur.s` | de Vérité: hoekpunten omrekenen en als tekenopdracht voor de Voodoo klaarzetten |

Op de FPGA-kaart, 640x480, `timedemo demo1` met geluid, in beelden per seconde:

| | Mesa en Glide (QDOS) | eigen laag | eigen laag met de Vérité |
|---|---|---|---|
| gewoon | 20,3 | 24,6 | 24,7 |
| zonder wachten op de terugslag | 21,9 | 30,7 | 30,7 |

QDOS is een ander bouwsel van Quake, dus een deel van het verschil kan daarvan komen. De Vérité maakt hier niet uit: de muren kosten de processor maar 3,3 van de 40,7 ms per beeld, en het ophalen van de uitkomst kost evenveel. Zie ronde 61 in [SPEC_NOTES.md](../SPEC_NOTES.md).

![GLQuake met de eigen laag, van de kaart afgelezen](../docs/schermen/glquake_eigen_laag.jpg)

```sh
make v2gl-test                                                       # toetsen, zonder Quake, DOS of driver
DJGPP=~/djgpp python3 pc/quake/bouw.py v2 uit                        # uit/GL2S.EXE
python3 tools/glv2.py schijf quake.img gl2.img uit/GL2S.EXE          # quake.img: een schijf met QUAKE\ID1\PAK0.PAK op D:
python3 tools/glv2.py speel gl2.img proef voodoo.lib --verite        # QEMU, met de RTL van de Voodoo erin
```

In DOS: `GL2`, of `GL2 -verite`. Verder `-width 512`, `-gamma 1` (standaard 0,77), `-mem 16` (standaard 32 MB voor Quake zelf), `-los` (niet op de terugslag wachten, alleen om te meten), `-kaart 4` (doen alsof de Vérité 4 MB heeft) en `-stop +timedemo demo1`, dat de meting achter `GL2.TXT` zet.
