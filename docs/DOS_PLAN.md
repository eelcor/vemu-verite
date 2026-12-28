# DOS op de 1768

Uitwerking van de eerste helft van fase 2 uit `PC_PLAN.md`: een pc die FreeDOS en daarna MS-DOS opstart, zonder de Vérité. Onderzoek van 24 dec 2026.
`[B]` gezien in de bron van z86 en z86_pc, `[M]` gemeten, `[A]` schatting.

**Uitkomst:** haalbaar, en de processor hoeft niet te veranderen. z86_pc levert bijna de hele chipset en een vrije BIOS. Volgens de maker draaien er MS-DOS 6.22,
FreeDOS en Windows 95 op `[B]` (README; zelf niet nagedaan).

## Onderdelen

| Onderdeel | Herkomst | Licentie | Wat we doen |
|---|---|---|---|
| PIC, PIT, RTC | `z86_pc/rtl/pc/soc/` (uit ao486_MiSTer) | BSD | hergebruikt |
| 8042 met A20, toetsenbord | eigen `pc/toetsenbord.sv` | – | zelf gemaakt: de host geeft codes van set 1, dan is er geen PS/2-kabel om na te bootsen |
| IDE-schijf | eigen `pc/ide_schijf.sv` | – | zelf gemaakt: registers en opdrachten in één module, rechtstreeks op het DDR4 |
| Systeem-BIOS | `boot0.rom`, Bochs-BIOS aangepast voor z86 | LGPL-2.1+ | gebruiken, niet meeleveren |
| Video-BIOS | `boot1.rom` is van Tseng en niet vrij | – | vervangen door de LGPL-VGABIOS van Plex86/Bochs |
| Geheugen op DDR4 | eigen `pc/pc_dos.sv` | – | zelf gemaakt: z86 vraagt 128 bits, onze regelaar geeft 64 |
| Beeld | eigen `pc/vga.sv` | – | zelf gemaakt en punt voor punt vergeleken met QEMU |
| Floppy, DMA, geluid, PCI | – | – | niet nodig voor een prompt |

- Werkgeheugen (16 MB) en schijf komen in kanaal 2 van het DDR4. Dat gebruikt nu alleen de host, en de Vérité houdt kanaal 1 voor zichzelf. `PC_PLAN.md` ging nog uit van kanaal 1.
- De schijf wordt vooraf via JTAG geladen: 32 MB duurt bij de gemeten 0,55 MB/s ongeveer een minuut, 500 MB een kwartier `[M]`. Gewijzigde blokken gaan terug naar de host.
- In `pc_klein.sv` liggen interrupts nog op 0 en staat A20 vast open. `PROTECT_UMA_ROM` moet aan. De toetsenbordpoort daar maakt plaats voor de echte 8042, die
  waarschijnlijk codes van set 2 verwacht `[A]`.
- MS-DOS levert de gebruiker zelf. Microsoft gaf 1.25, 2.0 en 4.00 vrij onder MIT; 6.22 valt daar niet onder. FreeDOS is vrij (GPL).

## Stappen

| Stap | Toets |
|---|---|
| 1. BIOS, video-BIOS en een FreeDOS-schijf van 32 MB in QEMU (**klaar, 24 dec 2026**) | prompt in het tekstgeheugen |
| 2. z86_pc ongewijzigd in Verilator met dezelfde bestanden (**klaar, 24 dec 2026**) | dezelfde prompt; dan ligt een latere fout aan ons deel |
| 3. Onze eigen pc zonder Vérité (**klaar in simulatie, 24 dec 2026**): eerst een test-ROM (timer, toets, sector lezen en schrijven), dan DOS | dezelfde prompt in simulatie |
| 4. Synthese en kaart | prompt in de browser, `DIR` typen, een bestand bewaren en na herstart teruglezen |
| 5. VGA in hardware (**klaar, op de kaart, 24 dec 2026**) en een processorbenchmark | beelden gelijk aan QEMU, `PLASMA` in de browser |
| 6. PC Player Benchmark en gewone Quake in VGA (**klaar, op de kaart, 24 dec 2026**) | speelbaar beeld en een meting |
| 7. De Vérité ernaast, vQuake; los daarvan MS-DOS 6.22 en EMM386 | vQuake op de Vérité |

Een opstart in simulatie duurt zonder Vérité een half uur tot ruim een uur, met Vérité 4 tot 13 uur `[A]`; vandaar zonder.

## Stap 1: wat eruit kwam

`tools/dos.py` start FreeDOS 1.4 als ISA-pc; `make dos-test` toetst de prompt, een bestand schrijven en het teruglezen na een herstart. Gemeten in QEMU:

- `boot0.rom` van z86_pc met `VGABIOS-lgpl-latest.bin` van Bochs komt in ongeveer 2 seconden tot de prompt. De LiteUSB-schijf van FreeDOS is precies 32 MB en start direct.
- De video-BIOS van QEMU (SeaVGABIOS) past niet bij deze BIOS: hij zet zelf geen tekstmodus aan, dus het scherm blijft leeg.
- De video-BIOS moet vooraf op C0000 staan; de BIOS zoekt hem daar zelf.
- De BIOS stelt geen APIC in. QEMU draait daarom met `pentium,-apic`; anders komt de tijdklok niet door en wacht FreeDOS eindeloos op F5 of F8. Onze pc krijgt een gewone PIC,
  dus daar speelt dit niet. Wel een nuttig kenmerk: blijft hij daar hangen, dan ontbreekt IRQ0.

## Stap 2: wat eruit kwam

De complete z86_pc (kleine z86, L2, model van DDR-geheugen: `MEMORY=kv260 CPU_PROFILE=-DZ86_PROFILE_LITE FAST_SIM=1`) komt met dezelfde bestanden tot dezelfde prompt, na 43,6 miljoen
klokslagen. Daarbij stond `CLOCK_RATE_HZ` op 10 MHz; dat maakt alleen de tijdklok sneller ten opzichte van de processor. Het duurde 15 minuten op een machine met 40 kernen, dus ongeveer 50.000 slagen per
seconde `[M]`. Onze eigen pc testen we om die reden ook eerst met een snelle tijdklok.

- De RTL is ongewijzigd. Verilator 5.055 vraagt `-Wno-USEBEFOREDECL`, en de tabel voor tussenstanden (`gen_state_table.py`) past niet bij die versie; die is leeg gelaten.
- De video-BIOS had genoeg aan de VGA van z86_pc.
- Op de echte klok van 50 MHz komt hij er ook: de prompt staat er na 121 miljoen slagen, dus na 2,4 seconden op een kaart van 50 MHz `[M]`.
- `dir` via het toetsenbord werkt en laat de bestanden van de schijf zien.

## Stap 3: wat eruit kwam

Onze eigen pc (`pc/pc_dos.sv`) komt in Verilator met dezelfde bestanden tot dezelfde prompt, na 42,5 miljoen slagen met een tijdklok van 10 MHz `[M]`; z86_pc deed er 43,6 miljoen over.

- Het testprogramma `pc/test_dos.asm` slaagt op alle tien onderdelen, net als in QEMU: geheugen, B8000, A20, IRQ0, toetsenbord met IRQ1, CMOS, beeldstraal, schijf met IRQ14 (twee) en
  een herstart van alleen de processor. Dat klopt ook als het geheugen een eigen klok heeft, zoals op de kaart (die proef had de herstart nog niet).
- De vrije video-BIOS heeft genoeg aan registers die alleen bewaren wat erin gezet is. Het scherm komt rechtstreeks uit B8000.
- De BIOS noemde eerst een onbekende tweede schijf; die geeft nu overal 0 terug.
- Bij de prompt typt de testbank `echo bewaard > proef.txt` en `dir proef.txt`: het bestand staat er, met 10 bytes. Er veranderen vier sectoren (twee keer de FAT, de map en het bestand),
  verder is de schijf gelijk. QEMU start daarna van die schijf en leest het bestand terug.
- Hierbij liepen pc en geheugen gelijk (`SNEL=1`). In stap 4 draaide FreeDOS met losse klokken.

## Stap 4: op de kaart

De DOS-pc staat naast de Vérité in hetzelfde ontwerp (macro `DOS` in `fpga1768/verite_1768.sv`) en gebruikt alleen kanaal 2 van het DDR4. De Vérité zelf werkt nog als voorheen, via JTAG.

| Adres voor de host | Inhoud |
|---|---|
| 80000000 | geheugen van de pc, 16 MB (128 MB sinds ronde 44); het scherm staat op 800B8000 |
| 8FF80000 | logboek: per geschreven sector het nummer (8 bytes), een ring van 65536 plaatsen; status 9 telt ze |
| 90000000 | schijf, hooguit 1790 MB |

`tools/dos1768.py` zet BIOS en schijf klaar, toont het scherm in de browser en schrijft gewijzigde sectoren terug naar het schijfbestand.

- Het hele bord in Verilator (`fpga1768/tb_1768dos.sv`, alles via JTAG) slaagt op het testprogramma, en de host vindt de twee geschreven sectoren terug.
- FreeDOS start er ook, met losse klokken en het tussengeheugen van het DDR4 (24 dec 2026): prompt na hooguit 0,85 s kaarttijd, met de tijdklok nog op 10 MHz. `echo hoi > b.txt` en `dir b.txt`
  gaan goed, het logboek noemt vijf keer een sector (map, FAT, kopie van de FAT, gegevens) en er zijn geen pariteitsfouten. De simulatie duurde 34 minuten.
- Synthese `[M]`: 148 timingcontroles, geen enkele negatief. Kleinste speling 0,46 ns (DDR4-regelaar), de Vérité 0,69 ns op 10 ns en de pc 3,6 ns op 20 ns. Hij gebruikt 97.988 ALM's (23%),
  702 M20K en 58 DSP's; `fpga1768/uit/verite_1768_dos1.rbf`.
- **Op de kaart (24 dec 2026) `[M]`:** het testprogramma slaagt op alle tien onderdelen, en FreeDOS start tot de prompt. Een bestand uit `echo` staat er na uit en aan nog, en ook in het schijfbestand op de Mac
  (sectoren 64, 128, 192 en 224).
- De eerste keer telde kanaal 2 5668 pariteitsfouten. Dat was geheugen dat nog nooit beschreven was: vooraf gevuld zijn het er 0, twee keer gemeten.
  Ook het laden van de schijf telt mee, en de regel na het einde, die vooruit gelezen wordt. `dos1768.py` beschrijft daarom eerst alles en wist dan pas de teller. De hele schijf (32 MB) komt gelijk terug, met 0 fouten.

## Stap 5: VGA en benchmark

`pc/vga.sv` is een VGA met 256 KB eigen geheugen op de FPGA: tekst, CGA, EGA, 640x480 met 16 kleuren, 320x200 met 256 kleuren en de losse vlakken (mode X). Schuiven, gesplitst scherm en
eigen letters werken ook. Knipperen doet hij niet.

- De VGA tekent steeds een heel beeld (RGB565) in kanaal 1, om en om op 01000000 en 01100000. De JPEG-encoder die er al zat maakt het klein; opdracht 10 met 0 neemt vanzelf het laatste
  beeld op de goede maat. Status 11 geeft {beeldnummer, tekst of niet, breed, hoog}.
- Tekst van 80x25 gaat nog als tekst naar de browser: schrijven naar B8000 komt ook in het DDR4. In elke andere stand krijgt de browser JPEG-beelden. `vrtjtag` kiest zelf (opdracht `v`).
- `make vga-test` vergelijkt met QEMU: 21 standen, elk punt gelijk, plus de registers en ongeveer 3500 gelezen geheugenwaarden. Bij horizontaal schuiven in 256 kleuren volgen we de IBM VGA;
  QEMU schuift daar groepjes van vier.
- `pc/test_dos.asm` heeft een elfde onderdeel: een beeld van 320x200 met 256 kleuren, dat op het bord via de encoder wordt opgehaald en vergeleken.
- `BENCH.COM` (`pc/bench.asm`) meet klok, gewone instructies, vermenigvuldigen, delen, sprongen, zeef, kopieren, VGA en kommagetallen, met de tijdklok van de pc. `BENCH K` is de korte versie.
  `PLASMA.COM` is een demo in 320x200 die na een toets het aantal beelden per seconde noemt. `python3 tools/dos.py programmas schijf.img` zet beide op een schijf.

- In simulatie `[M]`: het hele bord slaagt op alle elf onderdelen en het opgehaalde VGA-beeld wijkt weinig af (38,7 dB). `BENCH K` en `PLASMA` draaien in FreeDOS op onze eigen pc.
  De tijdklok liep daar vijf keer te snel; maal vijf geeft dat voor de kaart ongeveer 21 miljoen gewone instructies en 17 miljoen vermenigvuldigingen per seconde, 47 MB/s kopieren in de cache,
  12 MB/s naar de VGA en 11 miljoen kommagetalbewerkingen per seconde `[A]`.
- Synthese `[M]`: 148 timingcontroles, geen enkele negatief; de pc heeft 3,3 ns over op 20 ns. 98.761 ALM's (23%), 829 M20K (31%) en 58 DSP's (4%): 773 ALM's en 127 M20K meer dan zonder VGA.
  `fpga1768/uit/verite_1768_dos2.rbf`.
- **Op de kaart (24 dec 2026) `[M]`:** elf onderdelen goed, en het VGA-beeld van de encoder is net zo groot (6709 bytes) als in de simulatie. `PLASMA` haalt 36,9 beelden per seconde; de browser krijgt er
  ongeveer 50 (de VGA tekent ook halve stappen, want de demo wacht niet op de beeldstraal). `BENCH`:

| Onderdeel | Op de kaart |
|---|---|
| Kloksnelheid | 49,9 MHz |
| Gewone instructies | 21,4 miljoen/s |
| Vermenigvuldigen | 17,9 miljoen/s |
| Delen | 2,6 miljoen/s |
| Sprongen (toeval) | 3,8 miljoen/s |
| Zeef (Byte, 8190) | 175 keer/s |
| Kopieren in de cache | 47,5 MB/s |
| Kopieren in geheugen | 37,8 MB/s |
| Schrijven naar VGA | 14,9 MB/s |
| Kommagetallen | 11,2 miljoen/s |

  Met de processor op 80 MHz (dos5) is elk onderdeel 1,6 keer zo snel: 34,3 miljoen gewone instructies en 18,0 miljoen kommagetallen per seconde, zeef 280 keer per seconde.
  Met de volledige z86 op 57 MHz (dos7): 53,0 miljoen gewone instructies en 13,7 miljoen kommagetallen per seconde, zeef 502 keer per seconde. De kommagetallen zijn hier een keten; bewerkingen naast elkaar gaan op de volledige z86 juist veel sneller (ronde 35 in `SPEC_NOTES.md`).

- Na het laden van een ontwerp is het DDR4 deels vervaagd: het wordt dan 37 s niet ververst. In 4 MB oude schijfgegevens waren 382 bits omgevallen (435 pariteitsfouten, elke keer dezelfde); opnieuw
  beschreven waren het er 0. Gebruik `--geladen` dus nooit direct na het laden van een ontwerp.

## Stap 6: benchmark en Quake

De gebruiker heeft de bestanden zelf (dosbench 1.6); niet meeleveren. Gemeten op de kaart, 24 dec 2026 `[M]`:

| Programma | Uitkomst |
|---|---|
| PC Player Benchmark, `PCPBENCH /VGAMODE /ONCE` | 12,3 beelden per seconde, drie keer gelijk |
| Quake 1.06, `quake +timedemo demo1 -nosound -nocdaudio -nojoy -nonet` | 7,7 beelden per seconde (969 beelden in 126,7 s, een keer gemeten) |

Beide in 320x200 met 256 kleuren. Beschermde modus werkt dus, met DOS/4GW en met CWSDPMI. Andere standen van de PC Player Benchmark vragen VESA; die hebben we niet.
Quake staat op D:, een tweede partitie: `tools/dos.py erbij` maakt hem, `tools/dos.py zet dos.img bestand D:QUAKE/NAAM.EXT` zet er bestanden op. De muis is er nog niet; geluid komt met de macro `GELUID` (ronde 52 in `SPEC_NOTES.md`).

## vQuake

Draait sinds 24 dec 2026 in QEMU met vemu als PCI-kaart en onze eigen ROM: `python3 tools/vquake.py uitmap` bewaart beelden van de demo. Zie ronde 29 in SPEC_NOTES.md.
De aansluiting zit sinds 24 dec 2026 ook in de RTL en is getoetst in simulatie (ronde 30). Sinds 25 dec 2026 staat hij op de kaart (`verite_1768_dos3.rbf`): het testprogramma haalt daar alle dertien onderdelen. De eerste keer stopte
vQuake daar bij de demo met een paginafout. Dat bleek een fout in de z86 te zijn, die `pc/z86_herstel.py` herstelt (ronde 31). Met `verite_1768_dos4.rbf` draait vQuake op de kaart: 10,1 beelden per seconde op 320x200, 6,4 op 512x384 en 5,5 op 640x480 (`timedemo demo1`).
Met `python3 tools/vquake_snel.py <schijf.img>` op die kopie wordt dat 11,2, 7,2 en 6,1 (ronde 32).
Boven 400x300 is eerst `python3 tools/vquake_groot.py <schijf.img>` nodig, op een eigen kopie. Alle stappen staan in `docs/LOGBOEK_VQUAKE.md`.

vQuake is Quake op Speedy3D, de DOS-API van Rendition. Volgens berichten op VOGONS (alleen de samenvatting van een zoekmachine gezien) `[A]`: Speedy3D-spellen zoeken bij het starten een
V1000 en stoppen anders; het hulpje V2DOSFIX past die herkenning aan, en daarmee zou vQuake op een V2200 werken. De spellen hebben een microcodebestand (`SPD3D.UC`) bij zich.

Nodig, in deze volgorde:

1. De Vérité als PCI-kaart aan de DOS-pc: `vrt_host.sv` op poort CF8/CFC en in het geheugenbereik, naast de VGA. Beide zitten al in hetzelfde ontwerp.
2. Een PCI-BIOS (INT 1Ah, functie B1h). `boot0.rom` lijkt er geen te hebben (geen `_32_`-kop gevonden). Een kleine eigen ROM op C8000 kan dat doen `[A]`.
3. Een eigen testprogramma onder DOS dat de kaart zoekt, microcode laadt en een driehoek tekent; eerst in simulatie.
4. Wat vQuake zelf gebruikt: in elk geval de FIFO, misschien DMA, StateData en VESA. Dat blijkt uit het programma. DMA ontbreekt nog in `vrt_host.sv`.
5. Het beeld van de Vérité naar de browser, met een wissel tussen VGA en Vérité, zoals een echte kaart doet.

Uit de leesmij van vQuake 1.06 (gelezen 24 dec 2026): het heeft Quake 1.06 nodig, gebruikt busmaster-DMA maar kan met `-nodma` zonder, vergrendelt minstens 512 KB geheugen, en rekent op
een BIOS van de kaart met VESA VBE 2.0. Beginnen met `-nodma` spaart dus de DMA uit; een klein VBE in onze eigen ROM is waarschijnlijk wel nodig `[A]`.

Beide bestanden zijn binnen (24 dec 2026, in `pc/dos/`, niet meeleveren) en ontleed; zie ronde 28 in SPEC_NOTES.md. Gevolgen voor het ontwerp:

| Onderdeel | Wat vQuake vraagt | Staat |
|---|---|---|
| `vrt_host.sv` | StateData schrijven op index 0x80 en StepRISC | klaar in vemu en RTL |
| `vrt_host.sv` | CRTC 0x80-0x9C, ook voor de RISC op 0xFFE00400 en verder, met FrameSwitched; kleurentabel op 0xFFE00580 | klaar in vemu en RTL (`rtl/crtc.sv`) |
| geheugenbrug | geheugen (16 MB), I/O (256 bytes) en CF8/CFC naar de Vérité | klaar in `pc/pc_dos.sv` met `PCI = 1`, getoetst in simulatie |
| bordontwerp | 8 MB voor de chip, beeldkeuze tussen VGA en Vérité, encoder op de goede maat | klaar met de macro `VRTPCI`; de synthese haalt de timing (`fpga1768/uit/verite_1768_dos3.rbf`), draait op de kaart |
| eigen ROM | PCI-BIOS B101h, B102h, B108h; VBE 4F00h-4F03h, 4F06h, 4F07h; 158Dh en 1580h-1584h | klaar: `pc/vrtbios.asm`, `make vrtbios-test` |
| V2DOSFIX | verandert alleen apparaat 0001h in 2000h | klaar in QEMU |
| DMA | alleen zonder `-nodma` | later |

Volgorde: eerst vemu als PCI-kaart in QEMU (klaar); daarna dezelfde aansluiting in de RTL, in simulatie (klaar) en dan op de kaart (klaar).
Daarvoor is de broncode van QEMU 11.0.0 nodig (141 MB, download.qemu.org); het gereedschap om hem te bouwen staat grotendeels al op de Mac.

## Quake op de Voodoo

Uitgezocht op 26 dec 2026. QDOS is binnen en staat met `pak0.pak` op `pc/dos/qdos.img`; hij draait op de kaart sinds 27 dec 2026: 10,8 tot 12,2 beelden per seconde in 640x480 (ronde 45), met de lange wachtrij 17,1 (ronde 47) en met scherpe texturen 16,9 (ronde 48), ook met scherpe vloeren (ronde 49) en met wachten op de beeldwissel (ronde 50). Op de schijf hoort CWSDPMI r7 (zit bij QDOS); met r1 uit 1995 raakt het geheugen op en loopt `map e1m1` vast (ronde 49). De officiële GLQuake is voor Windows 95. Voor DOS is er **QDOS** (github.com/maraakate/qdos, GPL, uitgave van 14 sep 2026):
`QDOS_EXE_LATEST.7Z` (2,7 MB) bevat `qdosfx.exe`, met voor elke Voodoo een eigen Glide (`voodoo/sst1/glide3x.dxe` voor de Voodoo 1) en drie tekenlagen (`gl.dxe`: fxMesa, Mesa of Sage).
Een tweede, FitzQuake voor DOS, zou volgens een samenvatting van een zoekmachine op een Voodoo 1 gewerkt hebben; VOGONS weigert automatisch lezen, dus dat is niet nagegaan `[A]`.

| Eis | Bij ons | Te doen |
|---|---|---|
| Pentium met kommagetallen (gebouwd met `-mtune=pentium`, geen `-march`) | z86 | werkt `[M]` |
| meer dan 64 MB geheugen volgens `readme.fx` (32 MB plus ongeveer 24 MB vast) | 128 MB (parameter `MB` van `pc/pc_dos.sv`) | werkt op de kaart `[M]` |
| Glide zoekt de kaart zelf via CF8/CFC en leest het adres uit BAR 0 | `pc/vrtbios.asm` geeft hem E2000000 | werkt op de kaart `[M]` |
| Glide kijkt welke beeldchip (DAC) erop zit | zSST doet een ICS5342 na, met een eigen toets | werkt met de echte Glide `[M]` |
| MTRR's instellen | de DOS-versie van Glide slaat dat over | niets |
| `pak0.pak` | staat op de schijf van vQuake | niets |

Op de schijf, in `D:\QUAKE`: `GLQ` start QDOS zonder geluid en netwerk (opties erachter, zoals `-width 640`), `GLKIES FX`, `GLKIES MESA` of `GLKIES SAGE` kiest de tekenlaag, en `GLTEST` start hem met de meldingen van Glide in `GLUIT.TXT` en `GLIDE.TXT`. In QEMU (zonder Voodoo) stopt QDOS met alle drie na het laden van `gl.dxe`. vQuake start vanaf `C:` met `vq`.

Alleen fxMesa is op de kaart gebruikt; Mesa en Sage nog niet. Volgende stap: uitzoeken waar de snelheid blijft, want een snellere processor helpt maar weinig.

## Onzekerheden

1. V86 op de Arria 10: interrupts, A20 en beschermde modus werken op de kaart, V86 (EMM386) is daar nog niet geprobeerd.
2. Grote hoeveelheden schijfverkeer: op de kaart zijn tot nu toe maar enkele sectoren geschreven.
