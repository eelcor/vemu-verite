# Een beslismodel op de 1768: Needle 3 en Strands Decider

Onderzoek van 31 december 2026. `[M]` = gemeten in dit project, `[B]` = uit een bron, `[A]` = eigen schatting. Er is geen nieuw FPGA-ontwerp gebouwd; het eigen Nederlandse model draait op het ontwerp van `trit`.

**In het kort:**

- **Needle 3** werkt in C met alleen gehele getallen, maar kiest te slecht bij vragen aan een loket.
- **Strands Decider** en **tiny-decision** kiezen beter, maar op deze kaart win je er geen tijd mee ten opzichte van een gewone videokaart.
- **Een eigen Nederlands model** met drie waarden per gewicht draait zonder nieuw ontwerp op de kaart, in ruim 1 ms per vraag, en kiest 70 van 72 vragen goed. Nadat het eerst gewoon Nederlands leerde, kiest het ook uit onbekende lijsten: 52% goed, tegen 24% daarvoor. Ook die versie draait op de kaart.
- **Het beste kiest `bge-m3` met een paar voorbeelden per keuze.** Dat is een bestaand zoekmodel dat al op een kleine videokaart draait.

## 1. Needle 3 in C

- **Klopt het?** `[M]` Met het echte model lijkt elke uitkomst voor minstens 99,92% (cosinus) op de maatstaf met kommagetallen. Bij 12 vergeleken beslissingen koos hij 12 keer hetzelfde. De toets vindt alle 20 expres ingebouwde fouten.
- De maatstaf is zelf geschreven naar de broncode van Cactus. Er is niet vergeleken met hun eigen programma.
- **Snelheid in C:** 5,7 ms per woorddeel op een kern van een Apple M1 Max, zonder aandacht voor snelheid `[M]`.

## 2. Hoe goed kiest hij?

Een kleine eigen proef `[M]`: 40 opdrachten in huis (10 keuzes) en 32 berichten aan een gemeenteloket (8 keuzes), elk in het Engels en het Nederlands. Vragen en antwoorden zijn zelf bedacht, dus dit is een indruk.

| Manier | huis, Engels | huis, Nederlands | loket, Engels | loket, Nederlands |
|---|---|---|---|---|
| meteen kiezen, 20 lagen | 27/40 | 27/40 | 8/32 | 7/32 |
| **voorkeur eraf getrokken, 20 lagen** | 32/40 | 33/40 | 16/32 | 8/32 |
| eerst een regel uitleg, 20 lagen | 33/40 | 35/40 | 11/32 | 7/32 |
| voorkeur eraf getrokken, 8 lagen | 30/40 | 19/40 | 8/32 | 6/32 |
| beslislaagje, 3 vragen per keuze in twee talen, 20 lagen | 22/40 | 13/40 | 14/32 | 7/32 |

- "Voorkeur eraf getrokken": zonder echte vraag heeft het model al een favoriet antwoord. Die wordt gemeten met drie neutrale zinnen. Deze manier is gekozen na de eerste meting op dezelfde vragen, dus de winst kan iets te gunstig zijn.
- **De kans die hij geeft is dan bruikbaar:** van de 67 keuzes met 80% of meer zekerheid waren er 60 goed.
- **Minder lagen kost veel**, vooral in het Nederlands. De kleine versie die helemaal op de chip past, valt daarmee af.
- Het beslislaagje kreeg maar heel weinig voorbeelden. Met veel meer voorbeelden kan het beter; dat is niet gemeten.

## 3. Strands Decider v2

Van AWS, 23 november 2026, [Apache 2.0](https://huggingface.co/StrandsAgents/strands-decider-E2B-gemma4-v2-2611). Het leest de tekst een keer en geeft een kans per keuze, zonder tekst te schrijven.

| | Grootte | Score, onafhankelijk | Plaats van 442 |
|---|---|---|---|
| 31B | 62,5 GB | 72,1 | 17 |
| 26B-A4B | 51,6 GB | 66,5 | 76 |
| 12B | 23,9 GB | 62,0 | 108 |
| E4B | 16,0 GB | 55,9 | 171 |
| **E2B, de kleinste** | 10,3 GB | 41,7 | 274 |
| ter vergelijking: [tiny-decision-1.1b](https://huggingface.co/AdelZakirov/tiny-decision-1.1b) (29 december) | 2,2 GB | 46,2 | 245 |

De score is de Decision Index, stand 31 december, [deels op geheime vragen](https://huggingface.co/spaces/multimodalart/jev-decision-index) `[B]`. Needle staat er niet in.

- **De kleinste valt tegen op nieuwe onderwerpen:** 57,1 op de openbare vragen, 41,7 over alles.
- **Nederlands is onbekend.** De training was voor bijna 96% Engels `[B]`.
- **Geheugen:** past pas in 4 GB als de tabellen op 4 bits staan. De maker noemt Q8_0 zelf de laagste nauwkeurigheid die de antwoorden gelijk houdt `[B]`.
- **Rekenwerk:** ongeveer 1,9 miljard gewichten per woorddeel, tegen ruim 40 miljoen bij Needle. De laatste 20 van de 35 lagen hoeven alleen voor het laatste woorddeel; [dat geeft op een Mac 1,8 tot 2,9 keer zoveel snelheid](https://github.com/strands-labs/strands-decider/issues/206) `[B]`.
- Gewichten en code zijn open, de trainingsverzameling van v2 niet. Je kunt het wel als leraar gebruiken voor een kleiner eigen model.

## 4. Op de 1768 en op andere kaarten

De tijden voor de FPGA zijn schattingen; ze gaan uit van 180 MHz.

| | Needle 3, 20 lagen | Strands E2B, 200 woorddelen |
|---|---|---|
| Onze C-versie, een kern | ongeveer 380 ms `[M]` | |
| 1768 | 10 tot 30 ms `[A]` | 260 tot 350 ms in int8, met overslaan van lagen `[A]` |
| Laptop met Apple M3 Pro (GPU) | niet gemeten | ongeveer 150 ms bij 256 woorddelen, met overslaan `[B]` |
| H100 | niet gemeten | 62 ms `[B]` |
| RTX A400, 4 GB | **319 ms `[M]`**, zie hoofdstuk 6 | past niet zonder verkleinen; op 4 bits 0,2 tot 1 s `[A]` |

- Needle: een beslissing kost ongeveer 66 stappen als de lijst met keuzes al verwerkt is `[M]`. Per stap 43 miljoen gewichten van 2 en 4 bits en 4 miljoen vermenigvuldigingen van 16 bits; met 4.096 en 1.000 rekeneenheden is dat minstens 0,06 ms. Bij `trit` bleek de werkelijkheid een paar keer trager dan zo'n berekening.
- De RTX A400 haalt volgens [NVIDIA](https://www.nvidia.com/en-us/products/workstations/rtx-a400/) 2,7 biljoen bewerkingen per seconde met 96 GB/s geheugen `[B]`, drie keer de bandbreedte van onze kaart.

## 5. tiny-decision-1.1b op de FPGA

[tiny-decision-1.1b](https://huggingface.co/AdelZakirov/tiny-decision-1.1b) (29 december 2026, Apache 2.0) staat op plaats 245 van 442 en is het beste model tot 1,5 miljard gewichten. Het nummer twee in die groep haalt 36,9 punten, dit model 46,2 `[B]`.

**Hoe zit het in elkaar?** `[B]`, uit `config.json`, `decide.py` en de kop van het gewichtenbestand:

- 17 lagen, breedte 2.048, een woordtabel van 65.536 rijen. Per woorddeel 968 miljoen gewichten; twee derde zit in de brede lagen.
- 12 lagen met *lineaire aandacht*: een geheugen van 16 x 128 x 128 getallen dat per woorddeel wordt bijgewerkt. 5 lagen met gewone aandacht, die **de hele vraag in twee richtingen** leest.
- Het antwoord is een letter per keuze. Van de uitvoertabel zijn dus maar een paar rijen nodig.

**Wat betekent dat voor de FPGA?**

- Door het lezen in twee richtingen kan het niet woord voor woord, zoals `trit`. Alles moet laag voor laag, voor alle woorddelen tegelijk.
- Dat is juist gunstig: de gewichten gaan dan een keer per beslissing langs in plaats van een keer per woorddeel. In 4 bits is dat 484 MB, 15 ms uit het DDR4. Woord voor woord zou bij 200 woorddelen minstens 3 seconden kosten.
- De tussenstand van 200 woorddelen past in 320 van de 2.713 M20K-blokken. Tot ongeveer 1.000 woorddelen blijft het op de chip.
- **De rekenkracht is de grens.** De keuzes kunnen niet vooraf verwerkt worden, omdat ze de vraag ook terug lezen.

Berekend met `needle/tiny_rekenmodel.py`, bij 200 MHz en 60% nuttig gebruik `[A]`:

| Gewichten | Geheugen | 100 woorddelen | 200 | 500 | 1.000 |
|---|---|---|---|---|---|
| 8 bits | 1,1 GB | 137 ms | 274 ms | 685 ms | 1.370 ms |
| **4 bits** | 0,55 GB | 67 ms | 133 ms | 333 ms | 665 ms |
| 2 bits, zoals Needle | 0,28 GB | 39 ms | 77 ms | 193 ms | 387 ms |

De maker meet 20 ms op een H100, bij 1.024 woorddelen `[B]`.

**Wat moet er gebouwd worden?**

1. Een rekenrij voor 4 x 8 bits van ongeveer 12.000 vermenigvuldigingen per klokslag. De ternaire rij van `trit` telt alleen op en is hiervoor niet bruikbaar; de DDR4-lezer en het normaliseren wel.
2. De lineaire aandacht. Dat is weinig rekenwerk (2 ms bij 200 woorddelen), maar elk woorddeel hangt af van het vorige en het vraagt meer dan 8 bits. Dit is het onzekerste deel.
3. Gewone aandacht in twee richtingen, met 8 koppen van 256 breed.

**Volgorde om het risico klein te houden:** eerst het model op de computer in 8 en 4 bits afronden en kijken wat er van de kwaliteit overblijft, ook in het Nederlands; dan een versie in C met gehele getallen; dan pas RTL. Alleen de eerste stap vraagt een download van 2,2 GB.

**Onbekend:** Nederlands (de maker noemt het model alleen Engels, en niet getest in andere talen) en hoe goed het tegen 4 bits kan. Bij gewone taalmodellen van deze soort gaat 4 bits meestal goed; 2 bits niet zonder opnieuw trainen `[A]`.

## 6. Needle gemeten op de RTX A400

Gemeten met `needle/gpu.py` (torch, 16 bits, met KV-geheugen) `[M]`. Andere programma's gebruikten de kaart intussen ook, gemiddeld voor ruim 60%.

| | 20 lagen | 8 lagen |
|---|---|---|
| Een beslissing, lijst met keuzes al verwerkt | 319 ms | 134 ms |
| Met de lijst keuzes erbij | 529 ms | 216 ms |
| Goed, voorkeur eraf getrokken | 91 van 144 | 63 van 144 |

- De schatting vooraf (10 tot 50 ms) was veel te gunstig. Een beslissing kost twee gangen van elk ongeveer 155 ms. Daarvan rekent de kaart maar 38 ms; de rest gaat op aan 7.400 losse opdrachtjes. De grote matrices samen kosten 3,6 ms.
- Needle past dus slecht bij een videokaart: heel veel kleine stapjes. Met opdrachten samenvoegen is naar schatting 80 tot 100 ms haalbaar `[A]`.
- De eerste versie, met het mengen in logaritmen, deed er 465 ms over.
- De torch-versie koos bij 138 van de 144 vragen hetzelfde als de C-versie.

## 7. Een eigen Nederlands beslismodel

Code in `needle/nl/`. Het model heeft precies de maten van `trit`: 8 lagen, breedte 384, 4.096 woorden, gewichten van -1, 0 en 1. Het ontwerp dat al op de kaart draaide, voert het zonder verandering uit.

- **Hoe kiest het?** Het model leest de omschrijving van een keuze en maakt daar een rij getallen van. Die komt op een vrije plaats in de woordtabel. Daarna leest het de vraag, en het "volgende woord" is de keuze. Nieuwe keuzes vragen dus geen nieuwe training, alleen nieuwe rijen.
- **Geleerd van** 3.999 korte teksten in 18 lijsten; voor huis en loket ongeveer 110 per keuze. Ze zijn door taalmodellen geschreven. De schrijvers kenden de toetsvragen niet, en 33 zinnen die er te veel op leken zijn weggehaald. `bge-m3` gaf per tekst een vector als voorbeeld van de betekenis. Trainen duurde 36 minuten op een Apple M1 Max.

| `[M]` | huis, Nederlands | loket, Nederlands | huis, Engels | loket, Engels |
|---|---|---|---|---|
| Needle 3, 20 lagen, voorkeur eraf | 33/40 | 8/32 | 32/40 | 16/32 |
| **Eigen model, gehele getallen** | 39/40 | 31/32 | 30/40 | 24/32 |
| Tellen zonder taalmodel, zelfde voorbeelden | 38/40 | 32/32 | 32/40 | 27/32 |
| `bge-m3`, zonder voorbeelden | 34/40 | 27/32 | 30/40 | 26/32 |
| `bge-m3`, met de voorbeelden | 40/40 | 30/32 | 40/40 | 31/32 |

Die vragen zijn vrij makkelijk. Op voorbeelden die buiten de training bleven, vaak indirecter geschreven, zie je meer verschil:

| `[M]` | huis | loket | lijsten die het model nooit zag |
|---|---|---|---|
| Eigen model | 55/73 | 49/64 | 102/240 |
| Tellen zonder taalmodel | 59/73 | 55/64 | kan niet |
| `bge-m3`, zonder voorbeelden | 54/73 | 51/64 | 165/240 |
| `bge-m3`, met voorbeelden | **69/73** | **56/64** | |

- **Het eigen model wint dus niet van tellen.** Het heeft te weinig tekst gezien: het onthoudt de voorbeelden, maar kent te weinig andere woorden. Bij de eerste nieuwe lijsten zat het op 43%, waar gokken ongeveer 13% geeft; op meer lijsten bleek het 24% (zie hieronder).

### Tweede ronde: meer onderwerpen

Taalmodellen schreven 10.374 zinnen erbij, over 87 andere onderwerpen (15 per keuze). Twaalf daarvan, samen met twee oude lijsten, bleven helemaal buiten de training. `[M]`

| | huis + loket, 72 Nederlandse vragen | huis + loket, 137 apart gehouden | 14 onbekende lijsten |
|---|---|---|---|
| Eerste model | **70** | **104** | 408/1707 (24%) |
| Met de nieuwe zinnen en 10% ruis, 4.000 stappen | 60 | 76 | 487/1707 (29%) |
| Daarna 1.500 stappen zonder ruis, huis en loket in elke stap | 60 | 90 | 490/1707 (29%) |
| `bge-m3`, zonder voorbeelden | 61 | 105 | **1020/1707 (60%)** |

- **Meer verzonnen zinnen helpt nauwelijks.** Onbekende lijsten gaan van 24% naar 29%; huis en loket worden slechter. Het eerste model bleef daarna het model voor de kaart.
- Op onbekende lijsten verbeterde het model na 1.000 stappen niet meer. Langer trainen op dezelfde zinnen heeft dus geen zin.
- Het doortrainen is gekozen nadat de uitkomst van de eerste poging bekend was, met dezelfde toetsvragen.
- Een betere route is waarschijnlijk gewone Nederlandse tekst, waarbij het model alleen de vectoren van `bge-m3` leert nadoen. Daar hoeft niemand zinnen met keuzes voor te schrijven `[A]`.

### Derde ronde: eerst gewoon Nederlands

Nu leerde het model eerst bij 213.354 korte teksten de vector van `bge-m3` nadoen (`gewoon.py`, `nadoen.py`): bijna 200.000 losse zinnen van [Tatoeba](https://tatoeba.org) (CC BY 2.0 FR) en de eigen voorbeelden. Daarna 1.500 stappen leren kiezen, met de voorbeelden van de tweede ronde. De onbekende lijsten en de apart gehouden berichten deden nergens mee; 92 zinnen die op een toetsvraag leken zijn weggelaten. `[M]`

| | huis + loket, 72 Nederlandse vragen | huis + loket, 72 Engelse vragen | huis + loket, 137 apart gehouden | 14 onbekende lijsten |
|---|---|---|---|---|
| Eerste model | 70 | **54** | 104 | 408/1707 (24%) |
| Tweede ronde, beste versie | 60 | 38 | 90 | 490/1707 (29%) |
| Alleen gewoon Nederlands, nog niet leren kiezen | | | 85 | 714/1707 (42%) |
| **Gewoon Nederlands, daarna leren kiezen** | **70** | 51 | 113 | **896/1707 (52%)** |
| Tellen zonder taalmodel | 70 | 59 | 114 | kan niet |
| `bge-m3`, zonder voorbeelden | 61 | 56 | 105 | 1020/1707 (60%) |
| `bge-m3`, met voorbeelden | 70 | 71 | 125 | |

- **Gewone tekst maakt het verschil.** Op onbekende lijsten gaat het van 24% naar 52%. `bge-m3`, dat 37 keer zoveel gewichten heeft (567 tegen 15,5 miljoen), haalt 60%.
- **Op huis en loket is het nu ongeveer even goed als tellen** (113 en 114 van 137). Het voordeel boven tellen is dat het ook nieuwe keuzes aankan zonder voorbeelden.
- Tijd op een Apple M1 Max: 43 minuten voor de vectoren, 83 minuten nadoen, 21 minuten leren kiezen.
- Bij het nadoen kwam er na 5.000 van de 8.000 stappen weinig meer bij, en bij het leren kiezen na 200 stappen op onbekende lijsten niets (53%, 52%, 52%). Meer verschillende tekst zal dus eerder helpen dan langer trainen `[A]`.
- Dit is een enkele training, dus zonder spreiding. Het aantal stappen lag vooraf vast; er is niet op de onbekende lijsten gekozen.
- Met gehele getallen in C nagerekend en op de kaart gemeten, zie hieronder.

### Op de kaart

Gemeten met het eerste model en `needle/nl/bord.py`, met het ongewijzigde ontwerp `trit_1768` op 180 MHz `[M]`:

- **144 van de 144 antwoorden gelijk aan de C-versie**, voor alle 4.096 uitkomsten. Dus ook dezelfde score: 39 van 40 en 31 van 32 in het Nederlands.
- **1,08 ms per vraag** (mediaan; 0,56 tot 1,99 ms), bij gemiddeld 11 woorddelen. Dat is sneller dan de 3.800 woorddelen per seconde bij schrijven, omdat de uitvoerlaag alleen na het laatste woorddeel nodig is.
- **Het model van de derde ronde ook:** 144 van de 144 gelijk aan C, met 1,26 ms per vraag (mediaan; 0,56 tot 2,37 ms). Dat is iets langer, omdat zijn woordenlijst dezelfde vragen in gemiddeld 13,4 woorddelen knipt.
- Over de JTAG-kabel duurt een vraag in totaal 24 tot 26 ms; de kabel is daar de rem. Een ander lijstje keuzes laden duurt 5 seconden, omdat nu het hele model opnieuw gaat.
- De rijen van de keuzes staan vier keer zo groot in de tabel. Zo kan een gewoon woord niet winnen; de volgorde tussen de keuzes blijft gelijk.

## 8. Advies

- **Voor gebruik nu:** `bge-m3` met ongeveer 100 voorbeelden per keuze. Voor vaste keuzes kan tellen zonder taalmodel ook; dat kost bijna niets.
- **Voor de FPGA, als project:** het eigen kleine model. Het ontwerp is er al, en een antwoord in 1 tot 1,3 ms is snel. Sinds het eerst gewoon Nederlands leerde, kiest het ook redelijk uit onbekende lijsten. Voor echt gebruik is 52% nog te weinig.
- **tiny-decision** pas bouwen als een proef op de computer laat zien dat het in 4 bits en in het Nederlands goed genoeg blijft.
- **Needle 3 en Strands E2B** niet op de FPGA bouwen.
