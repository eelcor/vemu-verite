# Hoe werkt het? Het hele ontwerp in gewone taal

Dit document legt uit wat er gebouwd is en waarom het zo in elkaar zit. De precieze feiten, metingen en aannames staan in [SPEC_NOTES.md](../SPEC_NOTES.md); verwijzingen
als *ronde 20* gaan daarheen.

1. [Wat is een Vérité?](#1-wat-is-een-vérité)
2. [De aanpak: eerst nadoen, dan nabouwen](#2-de-aanpak-eerst-nadoen-dan-nabouwen)
3. [De chip van binnen](#3-de-chip-van-binnen)
4. [Eigen microcode](#4-eigen-microcode)
5. [De kaart: een Catapult 1768](#5-de-kaart-een-catapult-1768)
6. [Beeld en geluid door een dunne kabel](#6-beeld-en-geluid-door-een-dunne-kabel)
7. [De pc eromheen](#7-de-pc-eromheen)
8. [De Voodoo 1 ernaast](#8-de-voodoo-1-ernaast)
9. [Waar bleef de tijd?](#9-waar-bleef-de-tijd)
10. [Hoe weten we dat het klopt?](#10-hoe-weten-we-dat-het-klopt)
11. [De versies voor de kaart](#11-de-versies-voor-de-kaart)
12. [Woordenlijst](#12-woordenlijst)

## 1. Wat is een Vérité?

De Vérité V2100 en V2200 van Rendition zijn grafische chips uit 1997. De meeste 3D-kaarten uit die tijd hadden vaste rekenblokken: je geeft een driehoek op en
de chip vult hem. De Vérité heeft die blokken ook, maar er zit een kleine RISC-processor voor. Die leest opdrachten van de pc en stuurt de tekenblokken aan. Het
programma dat erop draait heet *microcode* en komt uit de driver. Een 2D-driver en een OpenGL-driver laden dus elk een ander programma in dezelfde chip.

Dat maakt de chip interessant om na te bouwen. Klopt de processor en kloppen de tekenblokken, dan draait de originele microcode vanzelf, met alle functies die Rendition daarin stopte.

## 2. De aanpak: eerst nadoen, dan nabouwen

```mermaid
flowchart LR
  SPEC["specificatie<br/>van Rendition"] --> VEMU["vemu<br/>emulator in C"]
  UC["originele microcode<br/>(eigen exemplaar)"] --> VEMU
  VEMU -- "vergelijken per<br/>instructie en byte" --> RTL["RTL in<br/>SystemVerilog"]
  RTL --> SIM["hele pc<br/>in simulatie"]
  SIM --> KAART["FPGA-kaart"]
  VEMU -- "dezelfde beelden?" --> KAART
```

- **De emulator [`vemu`](EMULATOR.md)** legt vast wat elke instructie doet. In C is dat snel te schrijven en te veranderen. De beide microcodebestanden uit de NT-driver
  worden volledig gedecodeerd en tekenen er 2D- en 3D-beelden mee.
- **De RTL** in `rtl/` doet hetzelfde in hardware. Elke instructie, elk register en elke geheugenbyte wordt vergeleken met de emulator.
- **De simulatie** draait het complete bord, met processor, geheugen en kabel.
- **Pas dan de kaart.** Een synthese duurt meer dan drie uur, dus fouten zoek je liever eerder.

![Beeld van de originele OpenGL-microcode](demogl.png)

*Getekend door de originele OpenGL-microcode in de emulator: gouraud, textuur met perspectief, Z-buffer, mist en doorzichtigheid.*

## 3. De chip van binnen

```mermaid
flowchart TB
  PC["pc: PCI-bus"] --> FIFO["invoer-FIFO<br/>32 woorden"]
  FIFO --> RISC["RISC-kern<br/>microcode"]
  RISC --> FILL["Fill Engine<br/>vlakken vullen"]
  RISC --> TRI["driehoeksengine<br/>welke punten?"]
  RISC --> PIX["Pixel Engine<br/>blokken kopiëren"]
  TRI --> KLEUR["kleurpijplijn<br/>textuur, Z, mist, mengen"]
  RISC --> CACHE["caches"]
  FILL --> VERD["verdeler"]
  PIX --> VERD
  KLEUR --> VERD
  CACHE --> VERD
  VERD --> MEM[("beeldgeheugen")]
  MEM --> CRTC["CRTC<br/>beelduitvoer"]
```

Zo komt een driehoek op het scherm:

1. Het spel schrijft een opdracht met drie hoekpunten naar de **FIFO**, een korte wachtrij.
2. De **RISC-kern** haalt ze op en rekent uit hoeveel kleur, diepte en textuurplaats per beeldpunt veranderen. Deze kern heeft bijzondere trekken: een opdracht na een sprong wordt
   altijd nog uitgevoerd, en registers kunnen indirect worden aangewezen, zodat een lus over hoekpunten kort blijft.
3. De instructie `tri` start de **driehoeksengine** (`rtl/driehoek.sv`). Die loopt de regels af en geeft per klok één beeldpunt door.
4. De **kleurpijplijn** (`rtl/kleurpijp.sv`) deelt door de diepte voor een goed perspectief, haalt de textuur op, vergelijkt de Z-waarde, rekent mist en
   doorzichtigheid uit en schrijft het punt weg.
5. Is het beeld klaar, dan wisselt de **CRTC** (`rtl/crtc.sv`) op de terugslag naar het nieuwe beeld.

Alle blokken willen steeds geheugen. Een verdeler in `rtl/geheugen.sv` regelt wie er mag, en caches vangen herhaald lezen op. Het lastigste zit in de volgorde: soms leest de
chip een textuur uit een plek waar net naar geschreven is. Hoe dat klopt zonder steeds te wachten, staat in ronde 20 en ronde 39.

## 4. Eigen microcode

Omdat de chip programmeerbaar is, kan hij dingen waar destijds geen driver voor was. In `microcode/` staan drie demo's die los van Rendition-code draaien, vertaald met onze eigen assembler (`tools/vasm.py`):

| Demo | Wat de kern van de Vérité doet |
|---|---|
| `water.s` | een berekening per beeldpunt: golven, spiegeling en breking, zoals een pixelshader |
| `tnl.s` | draaien, projecteren en belichten van een heel model; de pc stuurt maar 23 woorden per beeld |
| `landschap.s` | een vlucht over bergen met textuur, mist, een spiegelend meer, slagschaduwen en dag en nacht |

`snelblt.s` en `snellijn.s` zijn snellere versies van routines voor de bestaande microcode. Je zet ze met `tools/uc_patch.py` in een eigen kopie.

## 5. De kaart: een Catapult 1768

De Microsoft Catapult 1768 is een serverkaart met een Intel Arria 10, een FPGA met 427.200 rekencellen (ALM's), en twee losse kanalen DDR4. Hier worden die zo gebruikt:

| Geheugen | Inhoud |
|---|---|
| kanaal 1, 2 GB | beeldgeheugen van de Vérité (8 MB), de Voodoo (8 MB) en de beelden van de VGA |
| kanaal 2, 2 GB | de 128 MB van de pc, het schijfbeeld, een logboek van geschreven sectoren en een ring met geluid |

De JPEG-encoder en de JTAG-brug kunnen bij beide. De ledjes op de print knipperen zolang het onderdeel erachter werk heeft. Zie [fpga1768/README.md](../fpga1768/README.md).

## 6. Beeld en geluid door een dunne kabel

De kaart heeft geen beelduitgang. De enige weg naar buiten is de JTAG-aansluiting via USB, die bedoeld is om ontwerpen te laden en te onderzoeken. Daar past ongeveer
1,7 MB per seconde doorheen, terwijl één ruw beeld van 640x480 al 600 KB is.

- **Beeld.** Een eigen JPEG-encoder (`fpga1768/jpeg_enc.sv`) maakt er ongeveer 29 KB van, in 5,6 ms. Voor de browser is het dan een gewone MJPEG-stroom, zonder speciale speler.
- **Geluid.** De Sound Blaster schrijft vaste 44,1 kHz stereo in een ring van 1,5 seconde. Nieuwe stukken reizen achter het beeld aan mee; stilte wordt niet verstuurd.
- **Toetsen.** Een toets in de browser komt als toetscode in de toetsenbordchip van de pc terecht. Op een tablet staan er knoppen onder het beeld.
- **Schijf.** De schijf staat in het DDR4. Wat DOS schrijft, komt binnen een seconde ook in het schijfbestand op de computer.

`tools/dos1768.py` regelt dit alles en biedt de pagina aan. Hangt de kaart aan een andere computer, dan start hij daar `vrtjtag` via ssh.

## 7. De pc eromheen

De pc (`pc/pc_dos.sv`) is van ons, met onderdelen van anderen:

| Onderdeel | Herkomst |
|---|---|
| processor, i686-klasse met kommagetallen | [z86](https://github.com/nand2mario/z86) |
| interrupts, tijdklok, CMOS, DMA, SB16, OPL3 | [z86_pc](https://github.com/nand2mario/z86_pc) |
| VGA, schijf, toetsenbord, PCI-kant van beide videokaarten | eigen werk in `pc/` |
| ROM voor de videokaarten: PCI-BIOS en VESA | eigen werk, `pc/vrtbios.asm` |
| menger, vaste geluidssnelheid en ring | eigen werk, `pc/geluid.sv` |

![FreeDOS](schermen/freedos.jpg)

**Een fout in de processor.** vQuake stopte op de kaart telkens op dezelfde plek. De oorzaak zat diep: de z86 voert opdrachten alvast uit op een voorspelde weg. Klopte de voorspelling niet,
dan rekende een deling toch door, en haar uitslag kwam soms terecht bij een heel andere opdracht, precies 32 nummers later. `pc/z86_herstel.py` herstelt dat, `pc/deling.asm` toont het aan (ronde 31).

## 8. De Voodoo 1 ernaast

GLQuake wil een 3dfx-kaart. [zSST](https://github.com/nand2mario/zSST) is een open namaak van de Voodoo 1; die zit als tweede PCI-kaart in de pc en krijgt een eigen beelduitvoer.
Met de echte Glide-bibliotheek kwamen er vier fouten boven, die `pc/zsst_herstel.py` in een kopie herstelt:

1. Voorste en achterste beeld waren via het geheugenvenster verwisseld na een oneven aantal wissels. Glide mat daardoor een onzinnige hoeveelheid textuurgeheugen en bleef hangen (ronde 45).
2. Texturen waren ongeveer een niveau te grof (ronde 48).
3. Vloeren dichtbij bleven vaag, omdat het textuurniveau de afstand niet meerekende (ronde 49).
4. De chip tekende na een beeldwissel meteen door in het beeld dat nog te zien was, dus het beeld scheurde (ronde 50).

![Vloer voor en na het herstel](schermen/vloer_voor_na.png)

*Links voor, rechts na het herstel van het textuurniveau (ronde 49). Let op de vloer onderin.*

## 9. Waar bleef de tijd?

vQuake begon op de kaart met 10 beelden per seconde. Elke stap daarna begon met meten: status uitlezen terwijl het spel loopt, of een momentopname van het spel naspelen in simulatie.

| Versie | Verandering | 320x200 | 640x480 |
|---|---|---|---|
| dos4 | eerste werkende versie, processor op 50 MHz | 10,1 | 5,5 |
| dos4 | twee snellere routines in een eigen kopie van vQuake | 11,2 | 6,1 |
| dos5 | processor op 80 MHz, texturen sneller laden | 18,1 | 9,9 |
| dos7 | de volledige z86, drie opdrachten breed, op 57 MHz | 21,8 | 11,7 |
| dos8 | wachtrij van 32.768 woorden voor de FIFO | 24,6 | 15,1 |
| dos9 | snellere brug | 24,8 | 15,2 |
| dos9 | overgeklokt naar 76 MHz | 32,2 | 19,1 |

*Beelden per seconde, `timedemo demo1`, 969 beelden.*

Die lange wachtrij had de echte kaart niet. De pc hoeft daardoor niet te wachten als de Vérité even achterloopt. Bij de Voodoo hielp dezelfde ingreep GLQuake van 12,2 naar 17,1 beelden per seconde.

Ook leerzaam is wat niet hielp: grotere caches en meer wachtplaatsen in de processor maakten in simulatie vrijwel niets uit (ronde 38). Ze zijn dus niet gebouwd.

## 10. Hoe weten we dat het klopt?

| Opdracht | Wat er getoetst wordt | Nodig |
|---|---|---|
| `make test` | de emulator: instructies, tekenen, host-kant | C-compiler, Python |
| `make rtl-test` | RTL tegen emulator, met honderden willekeurige programma's en trage geheugens | Icarus Verilog |
| `make bord-test` | JPEG-encoder, DDR4-kant en het hele bord via nagebootste JTAG | Icarus, Pillow |
| `make pc-test` | de PCI-kant, wachtrijen en klokwissels | yasm, QEMU, Icarus |
| `make dos-test` | VGA tegen QEMU, schijf, toetsenbord, ROM, Voodoo, geluid en de webpagina | yasm, QEMU, Icarus |
| `tools/dos1768.py toets`, `voodoo`, `geluid` | hetzelfde op de echte kaart | de kaart |

Het proefbeeld van de Voodoo komt op de kaart tot op het punt overeen met het rekenmodel: 0 van de 288.746 punten verschil. Bij het geluid wordt elk monster nagekeken.

![Proefbeeld van de Voodoo](schermen/voodoo_proef.png)

Wat zo **niet** aan te tonen is: of een echte V2200 op elk punt hetzelfde doet. Emulator en RTL komen uit dezelfde lezing van de specificatie. Daarvoor zijn metingen aan een echte kaart nodig. Aannames staan overal met `[A]` gemerkt.

## 11. De versies voor de kaart

De documenten noemen bestanden als `verite_1768_dos17.rbf`. Die zijn niet meegeleverd (zie [DERDEN.md](DERDEN.md)); dit is wat ze bevatten:

| Versie | Nieuw |
|---|---|
| `pc3` | Vérité met een kleine z86 en eigen demo |
| `dos1`, `dos2` | FreeDOS; daarna ook VGA |
| `dos3`, `dos4` | Vérité als PCI-kaart; met de herstelde z86 draait vQuake |
| `dos5`, `dos6` | processor op 80 MHz en snellere texturen; snellere JPEG-encoder |
| `dos7`, `dos8` | volledige z86; lange wachtrij |
| `dos9`, `dos10` | instelbare klok; ook onder water snel |
| `dos11`, `dos13`, `dos14` | Voodoo 1; GLQuake draait; lange wachtrij voor de Voodoo |
| `dos15`, `dos16`, `dos17` | scherpe texturen, scherpe vloeren, geen scheurend beeld |
| `dos18` | Sound Blaster 16 met OPL3; 73% van de chip |

`dos18` mist de tijdseis met 0,025 ns op één pad in de processor, alleen in het langzaamste geval bij 100 °C. Op de gekoelde kaart ging het in alle proeven goed, maar een garantie is dat niet.

## 12. Woordenlijst

| Woord | Betekenis |
|---|---|
| ALM | rekencel van een Intel-FPGA; de maat voor hoe vol de chip is |
| FIFO | wachtrij: wat er het eerst in gaat, komt er het eerst uit |
| JTAG | aansluiting om chips te laden en te onderzoeken; hier ook de weg voor beeld en geluid |
| microcode | het programma dat op de processor van de videokaart draait |
| RTL | beschrijving van hardware in een taal als SystemVerilog |
| synthese | die beschrijving vertalen naar een ingedeelde FPGA |
| timing | of alle signalen binnen een kloktik op hun plek zijn |
| timedemo | een opname in Quake zo snel mogelijk afspelen, om te meten |
| Z-buffer | geheugen met de diepte per beeldpunt, zodat dichtbij voor ver weg komt |
