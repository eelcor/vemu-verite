# De Vérité rekent, de Voodoo tekent

Een idee van de eigenaar van dit project: gebruik de Rendition Vérité als coprocessor voor transform en lighting, en laat de 3dfx Voodoo 1 de driehoeken tekenen. Een programmeerbare rekenaar voor een vaste
pixelpijplijn, in een pc van 1997, twee jaar voor de GeForce 256. Dit draait nu, onder DOS, op onze nagebouwde pc met beide kaarten op dezelfde PCI-bus.

![De Vérité rekent, de Voodoo tekent](schermen/koppeling.jpg)

*Van de kaart: de Vérité haalt de vormen uit zijn eigen geheugen, rekent ze om en belicht ze; de processor doet de hellingen en de Voodoo tekent elk beeldpunt.*

## Wat de Vérité doet

`microcode/koppel.s` is eigen microcode (geen code van Rendition). Per hoekpunt: omrekenen met een matrix, belichten, afknippen tegen het beeld en het voorste vlak, en projecteren. Per driehoek: achterkanten weglaten, de hoeken
van boven naar onder zetten, en van 1/w, S/w, T/w en de kleur de beginwaarde en de hellingen uitrekenen. Dat laatste is nodig omdat de Voodoo 1 alleen kant-en-klare driehoeken aanneemt. De uitvoer bestaat uit kopwoorden
(registeradres en aantal) met waarden voor de registers van de Voodoo: 20 woorden voor een driehoek met textuur, 32 als er ook kleur bij zit. Toestanden en texturen gaan door dezelfde stroom en blijven dus op volgorde.

## Kon dit in 1997?

Ja, maar alleen met de processor als doorgeefluik:

- De Vérité kan zelf de bus op, maar zijn DMA leest alleen: van het geheugen naar zijn invoer-FIFO. Hij kan niet naar een andere kaart schrijven `[S]` (hoofdstuk 6 van de specificatie).
- De Voodoo 1 haalt zelf niets op.
- De invoer-FIFO is 32 woorden lang en de uitvoer-FIFO 8 `[S]`. Een programma moet daarom om en om schrijven en lezen, anders wachten beide kanten op elkaar.

Er zijn drie manieren. In de eerste komen er kant-en-klare driehoeken terug (stand 1). Bij de tweede komen alleen de omgerekende, belichte en geknipte hoekpunten terug, elk een keer en alleen als er een zichtbare driehoek aan vastzit;
de processor rekent dan nog de hellingen uit (stand 4). Dat scheelt driekwart van het lezen: 7.804 in plaats van 31.146 woorden per beeld.
Bij de derde staan de vormen bovendien in het geheugen van de Vérité (stand 6). Ze gaan er een keer heen; daarna zijn per beeld alleen de matrices, het licht en de textuurkeuze nodig: 71 woorden in plaats van 18.065.

`pc/koppel/koppel.c` (KOP.EXE) doet het zo. Een echte Voodoo wil daarnaast zijn klok en DAC ingesteld hebben, zoals Glide doet; dat doet dit programma niet `[A]`.

## Wat het oplevert

Gemeten op onze kaart `[M]` (28 december 2026; z86 op 76 MHz, Vérité op 100 MHz, Voodoo op 50 MHz). De proefscène heeft 2.304 hoekpunten en ongeveer 1.000 zichtbare driehoeken per beeld.

| | de processor rekent zelf | Vérité, hele driehoeken terug | Vérité, alleen hoekpunten terug | hetzelfde, vormen in de Vérité |
|---|---|---|---|---|
| 640x480, alles getekend | 19,7 beelden per seconde | 19,7 | 19,7 | 19,7 |
| de Voodoo tekent niets | 77,5 beelden per seconde | 42,3 | 71,4 tot 72,8 | **82,7** |
| klokslagen van de processor per beeld, zonder tekenen | 979.000 tot 983.000 | 1.798.000 | 1.043.000 tot 1.050.000 | **921.000** |
| woorden naar de Vérité, per beeld | - | 18.065 | 18.065 | 71 |
| woorden terug over PCI, per beeld | - | 31.146 | 7.804 | 7.804 |
| klokslagen van de Vérité per beeld (RTL) | - | 371.000 | 307.000 | 348.000 |

**Met de vormen in de Vérité is de combinatie voor het eerst sneller dan de processor alleen: 6% minder klokslagen per beeld.** Met beeld maakt het niets uit: de Voodoo is dan de rem.

Waar de tijd van de processor dan blijft (ongeveer; het meten zelf kost ook tijd): bijna niets aan schrijven, 43% aan kijken, wachten en lezen, en 56% aan de hellingen en het schrijven naar de Voodoo. Dat laatste moet de processor ook als hij alles zelf doet,
dus meer dan ongeveer 40% winst zit er met een Voodoo 1 niet in. Bijna de helft van de keren dat de processor kijkt, staat er nog niets klaar (1.340 van de 2.710 per beeld); in die tijd zou een spel iets anders kunnen doen.

Op een echte pc uit 1997 is lezen over PCI ook traag en is een Pentium sneller dan onze processor; daar valt het waarschijnlijk nadeliger uit `[A]`.

*Verbeterd: eerst stond hier dat hele driehoeken terugsturen even snel was als zelf rekenen (49 en 48 beelden per seconde). In die meting knipte de Voodoo het beeld weg, maar liep hij de driehoeken nog wel af, en was hij stiekem toch de rem.*

Wat in 1997 nog meer had kunnen helpen, en hier nog niet is gebouwd:

1. **Niet hoeven kijken.** De Vérité zet de uitkomst in zijn eigen geheugen, en de processor haalt hem in een keer op, als hij er toch aan toe is.
2. **Een Voodoo 2** (1998). Die rekent de hellingen zelf uit en wil alleen hoekpunten hebben: de helft van het overgebleven werk.
   *Intussen gebouwd, voor GLQuake:* de Vérité rekent de muren om en zet de opdrachten voor de Voodoo 2 kant-en-klaar neer. Het scheelt niets: 3,6 ms per beeld via de Vérité, 3,3 ms door de processor zelf. Zie ronde 61 in [SPEC_NOTES.md](../SPEC_NOTES.md).

## Met de korte wachtrij van een echte kaart, en met een rechtstreekse verbinding

Op onze kaart staat voor de Vérité een extra wachtrij van 32.768 woorden, die een echte kaart niet had. In simulatie is dezelfde pc ook gedraaid zonder die rij, met de FIFO's van de echte chip. Daar is ook de rechtstreekse verbinding
gemeten: de uitvoer van de Vérité gaat dan zonder tussenkomst van de processor de wachtrij van de Voodoo in (stand 2, een bit in een eigen PCI-register). Geen echte kaart had dat; het laat zien wat er zonder de bus te halen valt.

| simulatie, zonder tekenwerk, klokslagen van de processor per beeld `[M]` | tot het beeld klaar is | waarvan de processor bezig is |
|---|---|---|
| de processor rekent zelf | 951.000 | 951.000 |
| de Vérité rekent, hele driehoeken terug (1997) | 1.947.000 | 1.947.000 |
| de Vérité rekent, alleen hoekpunten terug (1997) | 1.168.000 | 1.168.000 |
| hetzelfde, met de vormen in de Vérité (1997) | 903.000 | 903.000 |
| de Vérité rekent, rechtstreeks naar de Voodoo | 909.000 | 456.000 |

Twee beelden per meting, processor op 50 MHz, Vérité op 98 MHz. De getallen zijn niet naast die van de kaart te leggen: het geheugen antwoordt hier anders. Naast elkaar wel:

- Met de korte FIFO's is de versie met hele driehoeken **twee keer zo traag** als zelf rekenen. De processor staat vooral te kijken of er weer plaats is (8.145 van de 10.763 keer was de invoer vol).
- Met alleen hoekpunten is dat bijna weg (354 van de 2.820 keer vol), en scheelt het nog **23%** met zelf rekenen.
- Met de vormen in de Vérité is de combinatie ook met de korte FIFO's **5% sneller** dan zelf rekenen.
- Rechtstreeks houdt de processor **ruim de helft van zijn tijd over**, bijvoorbeeld voor het spel zelf. Het beeld is nauwelijks eerder klaar, waarschijnlijk doordat de Voodoo
  bij deze ene meting het beeld wel wegknipte maar de driehoeken nog afliep `[A]`.

De rechtstreekse verbinding zit in het bordontwerp, maar staat nog niet op de kaart.

## Tegen een GeForce 256

| | deze combinatie | GeForce 256 (1999) |
|---|---|---|
| driehoeken met licht, afknippen en hellingen | ongeveer 270.000 per seconde als de Vérité niets in de weg staat (371 klokslagen per getekende driehoek, 100 MHz) `[M]` | 10 tot 15 miljoen per seconde volgens de fabrikant `[B]` |
| beeldpunten | hoogstens 50 miljoen per seconde (een per klokslag op 50 MHz) `[A]`; in deze scène veel minder | 480 miljoen per seconde, theoretisch (4 op 120 MHz) `[B]` |
| wat het rekenwerk is | een programma: zelf te veranderen | vaste schakeling |

In snelheid scheelt het dus een factor 40 tot 55 in driehoeken en ongeveer 10 in beeldpunten. In mogelijkheden is het andersom: eigen vervorming of een eigen soort licht per hoekpunt kon de GeForce 256 niet in hardware;
dat werd pas gewoon met de vertexshaders van de GeForce 3 (2001).

Bronnen: [AnandTech](https://www.anandtech.com/show/391) (480 miljoen beeldpunten, uitgerekend uit de kloksnelheid), [Tom's Hardware](https://www.tomshardware.com/reviews/full-review-nvidia,134.html) (opgave van NVIDIA).

## Zelf proberen

```sh
make koppel-test                                                # microcode naast een eigen berekening; geen bestanden van derden nodig
python3 tools/koppel_demo.py uit.png --stand 0.1                # het beeld uit de emulator
python3 tools/koppel_demo.py --meet                             # RTL naast de emulator, en klokslagen per driehoek (Icarus)
DJGPP=~/djgpp python3 tools/koppel_dos.py bouw uit              # uit/KOP.EXE
python3 tools/koppel_dos.py schijf dos.img koppel.img CWSDPMI.EXE uit
python3 tools/koppel_dos.py qemu koppel.img                     # onder DOS in QEMU, zonder Voodoo: vergelijkt elk woord dat terugkomt
```

In DOS: `KOP stand beelden [begin] [opties]`. Stand 0 is de processor alleen, 1 de Vérité met de processor als doorgeefluik, 2 de directe verbinding, 3 de proef zonder Voodoo. Met 0 beelden loopt hij door tot een toets.
Optie `v` wisselt op de beeldstraal, `k` laat het tekenwerk weg.
