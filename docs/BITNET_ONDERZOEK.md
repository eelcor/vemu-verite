# Een BitNet-taalmodel op de 1768: kan dat?

Verkenning van 29 december 2026: opzoeken en rekenen, nog geen RTL, geen synthese en niets op de kaart. `[M]` = gemeten in dit project, `[B]` = uit een bron, `[A]` = aanname.
Wat uit een formule volgt heet "berekend"; het rekenmodel staat in `tools/bitnet_model.py` (`--toets` voor de zelfcontrole).

**In het kort:** ja, het kan. Een model van 2 miljard gewichten past in het DDR4 en haalt naar schatting 38 tot 51 tokens per seconde. Het geheugen is daar de rem, niet de rekenkracht.
Een laptop haalt met goede software hetzelfde of meer, dus om de snelheid hoeft het niet. Een heel klein model past helemaal op de chip en komt op duizenden tokens per seconde; begin daarmee.

## 1. Welke modellen zijn er?

| Model | Gewichten | Grootte, zoals verspreid | Getalsoorten | Talen | Licentie |
|---|---|---|---|---|---|
| [BitNet b1.58 2B4T](https://huggingface.co/microsoft/bitnet-b1.58-2B-4T) (Microsoft) | 2,41 miljard, waarvan 2,08 ternair (berekend) | 1,18 GB | activaties int8, embedding bf16 (berekend uit de bestandsgrootte), subLN-normalisatie, ReLU² | Engels; andere talen beperkt | MIT |
| [Ternary Bonsai 1,7B](https://huggingface.co/prism-ml/Ternary-Bonsai-1.7B-gguf) (PrismML, uit Qwen3) | 1,72 miljard, ook embedding en uitvoerlaag ternair | 0,46 GB | een schaal van 16 bits per 128 gewichten; activaties niet vermeld; RMSNorm, SwiGLU | niet vermeld; [Qwen3](https://qwenlm.github.io/blog/qwen3/) noemt Nederlands | Apache 2.0 |
| [Bonsai 4B](https://huggingface.co/prism-ml/Ternary-Bonsai-4B-gguf) en [8B](https://huggingface.co/prism-ml/Ternary-Bonsai-8B-gguf) | 4 en 8,19 miljard | 1,07 en 2,18 GB | als 1,7B | als 1,7B | Apache 2.0 |
| [Falcon-E 1B](https://huggingface.co/tiiuae/Falcon-E-1B-Instruct) en [3B](https://huggingface.co/tiiuae/Falcon-E-3B-Instruct) (TII) | 1,8 en 3 miljard | 665 en 999 MB | activaties int8, uitvoerlaag niet ternair | Engels | eigen Falcon-licentie, niet beoordeeld |
| [BitCPM4 0,5B](https://huggingface.co/openbmb/BitCPM4-0.5B) (OpenBMB) | 0,43 miljard (berekend) | niet gevonden; de verwante [CANN-versie](https://huggingface.co/openbmb/BitCPM-CANN-0.5B-gguf/tree/main) 245 MB | activaties niet vermeld | Chinees, Engels | Apache 2.0 |
| [bitnet_b1_58-large](https://huggingface.co/1bitLLM/bitnet_b1_58-large) (nagebouwd) | 0,7 miljard | 2,92 GB, niet ingepakt | activaties int8 | niet vermeld | MIT |
| [MMfreeLM 370M](https://huggingface.co/ridger/MMfreeLM-370M) | 0,4 miljard | niet gevonden | geen attention maar een terugkoppeling (HGRN) | niet vermeld | Apache 2.0 |
| [trit](https://github.com/AutumnTrace/trit) (TinyStories) | 15,7 miljoen, waarvan 14,2 ternair | 4,5 MB | activaties, embedding en uitvoerlaag int8 | Engels, alleen kinderverhaaltjes | code MIT, gewichten CDLA-Sharing-1.0 |
| [ternary15M](https://huggingface.co/brianbellx/ternary15M) (TinyStories) | 15,2 miljoen | 43 MB, niet ingepakt | embedding en normalisatie FP32 | Engels, idem | MIT |

**Nederlands.** Een Nederlandstalig ternair model heb ik niet gevonden. De beste kans is Bonsai: afgeleid van Qwen3, dat Nederlands noemt. Of dat na het omzetten nog goed gaat, staat nergens en moet je proberen `[A]`.
Een bestaand Nederlands model zelf afronden naar -1, 0 en +1 werkt niet zomaar: deze modellen zijn ternair getraind of bijgetraind.
Een heel klein eigen model is wel haalbaar: `trit` is in 51 minuten getraind op een RTX 5070 `[B]`. Een Nederlandse versie van de verhaaltjes heb ik niet gevonden; die tekst zou je eerst moeten maken.

## 2. Wat is er al gebouwd?

| Ontwerp | Kaart | Model | Tokens/s (genereren) | Klok en gebruik | Bron open? |
|---|---|---|---|---|---|
| [bitnet-kv260](https://github.com/MerlijnW70/bitnet-kv260) | Kria KV260, DDR4 | 2B4T | 16,8 bij 6,2 W | 42.271 LUT, 95 BRAM, 40 URAM, 0 DSP; klok 200 of 250 MHz, de bron noemt beide | ja, Verilog, Apache 2.0 |
| [bitnet-accelerator](https://github.com/Rikhil-Nell/bitnet-accelerator) | Zybo Z7-10, DDR3L | 2B4T | 8,25 | 100 MHz; 28% LUT, 33% BRAM, 45% DSP (eerste versie) | leesbaar, geen licentie gevonden: niets overnemen |
| [PENSA](https://arxiv.org/abs/2611.10648) | Alveo U50, HBM | 2B4T | 37,2 (een gesprek), 58,1 (twee) bij context 128; 17,9 en 24,6 bij 2048 | 104 MHz; 509.234 LUT, 931,5 BRAM, 274 URAM, 2.714 DSP | nee |
| [TeLLMe v2](https://arxiv.org/abs/2510.15926) | KV260 | 0,73B | tot 25 bij minder dan 5 W | 250 MHz; 98.303 LUT, 98,5 BRAM, 60 URAM, 610 DSP | niet gevonden |
| [TerEffic](https://arxiv.org/abs/2502.16473) | twee Alveo U280, alles op de chip | 370M zonder attention | 16.300 | 150 MHz; 781.000 LUT, 740 URAM, 3.041 DSP | niet gevonden |
| TerEffic met HBM | een U280 (460 GB/s) | 2,7B zonder attention | 727 | 150 MHz; 760.000 LUT, 1.669,5 BRAM, 3.041 DSP | niet gevonden |
| [MatMul-free LM](https://arxiv.org/abs/2406.02528) | Intel D5005, Stratix 10 | 370M | ongeveer 62, alleen berekend uit een blok | 60 MHz of lager; ongeveer 9% van de ALM's | model wel, FPGA-deel niet gevonden |
| [TENET](https://arxiv.org/abs/2509.13765) | Stratix 10 MX | BitNet 3B | niet gevonden | 400 MHz | niet gevonden |
| [ternfpga](https://github.com/Neumann-Labs/ternfpga) | Arty A7-35T | 2B4T, in losse delen | niet gevonden | 105 LUT per rekenblokje, 0 DSP | ja, Apache 2.0 |

Een deel van de cijfers uit de artikelen komt uit een automatische samenvatting van de webversie; kijk ze na in de PDF voordat je ze elders aanhaalt. Bronnen spreken elkaar soms tegen: PENSA noemt voor TeLLMe v2 14,1 tot 23,3 en voor TerEffic 521.
Een ternair taalmodel op een Arria 10 heb ik niet gevonden. "BitNet op een FPGA" is dus niet nieuw, deze kaart en deze combinatie mogelijk wel.

**Wat we ervan leren**

- Vijf gewichten passen in een byte (3⁵ = 243), dus 1,6 bit per gewicht. Bijna iedereen doet dat zo.
- Kiezen tussen +x, -x en 0 en dan optellen kost geen DSP. [TeLLMe](https://arxiv.org/abs/2504.16266) gebruikt tabellen (drie gewichten per keer); zonder kost hetzelfde blok daar 15% meer LUT's.
- De uitvoerlaag is een verborgen kostenpost: in bf16 is hij met 657 MB groter dan alle ternaire lagen samen (417 MB). De KV260 laat een ternaire kopie eerst 256 woorden kiezen en rekent alleen die precies uit.
  In 2.115 gemeten gevallen stond het goede woord daar altijd bij, op zijn slechtst op plaats 56 `[B]`. Bewezen is het niet.
- Op de KV260 stromen maar 55% van de tijd gewichten door de lagen; de rest gaat naar attention, normalisatie en wachten op de gewone processor `[B]`.

## 3. Wat geeft het DDR4 van onze kaart?

Uit `fpga1768/ddr4_ip.py`: twee kanalen DDR4-2133 met elk 72 datalijnen, en een regelaar die op 266,667 MHz woorden van 576 bits geeft. Wij gebruiken er 512 van; de rest is pariteit.

| | Per kanaal | Twee kanalen |
|---|---|---|
| Piek, 72 lijnen (berekend) | 19,2 GB/s | 38,4 GB/s |
| Piek, 64 lijnen (berekend) | 17,1 GB/s | 34,1 GB/s |
| Haalbaar achter elkaar, 72 lijnen, [door derden gemeten](https://github.com/chdxD1/catapult-v3-smartnic-fpga) op een verwante Catapult v3 `[B]` | 18,3 GB/s | niet gemeten |
| Aangehouden, 64 lijnen, zelfde 95% `[A]` | 16,3 GB/s | **32,5 GB/s** |

- **Zelf gemeten is alleen de juistheid, niet de snelheid** `[M]`: beide kanalen kalibreren, en 256 blokjes van 4 KB per kanaal zijn foutloos (ronde 24). De bandbreedte op onze kaart is de belangrijkste onbekende.
- **`ddr4_mem.sv` is hiervoor niet bruikbaar.** De poort is 64 bits op 100 MHz, dus nooit meer dan 0,8 GB/s, en hij wacht bij elke misser op één regel van 256 bytes. Daarmee zou 2B4T op hooguit 1,6 tokens per seconde komen (berekend).
  Nodig is een lezer die lange, opeenvolgende stukken rechtstreeks bij de regelaar opvraagt. De gewichten liggen op volgorde, dus dat is een eenvoudig patroon.
- **Laden over de kabel** gaat met 1668 KB/s op 15 MHz `[M]`: het kleine model in 3 seconden, Bonsai 1,7B in 4 minuten, 2B4T in 8 minuten, Bonsai 8B in ongeveer 18 (berekend). Dat hoeft één keer per sessie, maar na het laden van een ander FPGA-ontwerp opnieuw,
  want dan vervaagt het geheugen `[M]`. De tekst zelf is een paar bytes per token. De kabel is dus geen bezwaar.
- In een pc met PCIe kan het veel sneller: [derden maten](https://github.com/KiritakeKumi/MS1768-Arria10-BasePackage) op de 1768 ongeveer 3 GB/s `[B]`.

## 4. Rekenmodel

Per token komen alle gewichten één keer langs. Elke stap duurt zo lang als het traagste van geheugen en rekenwerk; de stappen worden opgeteld. Aangenomen `[A]`: 200 MHz, 4.096 ternaire eenheden, 512 vermenigvuldigers van 8x8 bits,
KV-cache in int8, 4.000 klokslagen per laag voor de rest, en 25 ALM's per ternaire eenheid.

**Uit DDR4, één gesprek** (milliseconden per token)

| Model | context | lagen | uitvoer | attention | vast | tokens/s berekend | verwacht `[A]` |
|---|---|---|---|---|---|---|---|
| BitCPM4 0,5B | 128 | 2,2 | 0,5 | 0,1 | 0,5 | 311 | 187 tot 249 |
| Bonsai 1,7B | 128 | 9,3 | 2,1 | 0,2 | 0,6 | 82 | **49 tot 66** |
| Bonsai 1,7B | 2048 | 9,3 | 2,1 | 3,6 | 0,6 | 64 | niet geijkt |
| Falcon-E 1B | 128 | 9,7 | 2,1 | 0,1 | 0,5 | 81 | 48 tot 64 |
| BitNet 2B4T | 128 | 12,8 | 2,0 | 0,2 | 0,6 | 64 | **38 tot 51** |
| BitNet 2B4T | 2048 | 12,8 | 2,0 | 3,1 | 0,6 | 54 | niet geijkt |

"Verwacht" is 60 tot 80% van de berekening. Die marge komt van twee echte ontwerpen: PENSA haalt 79% van wat dit model ervoor berekent, de KV260 65%. Dat zijn maar twee punten, en alleen bij korte context.
Bij context 2048 haalt PENSA nog maar 41%; de getallen voor lange gesprekken zijn dus een bovengrens.

**Geheugen of rekenwerk?** 2B4T bij context 512, tokens/s berekend:

| Ternaire eenheden | ALM's `[A]` | poort van 0,8 GB/s | 1 kanaal | 2 kanalen |
|---|---|---|---|---|
| 128 | 3.200 | 1,6 | 10,4 | 10,5 |
| 512 | 12.800 | 1,6 | 31,7 | 40,1 |
| 1.024 | 25.600 | 1,6 | 31,7 | **61,7** |
| 4.096 | 102.400 | 1,6 | 31,7 | 61,7 |

Vanaf ongeveer 1.000 eenheden (6% van de chip) is het DDR4 de rem, en meer rekenwerk helpt een enkel gesprek niet. De grote chip helpt pas als één keer lezen voor meer tokens telt:

- **De vraag inlezen:** alle woorden zijn dan al bekend, dus kunnen er meer tegelijk door. De KV260 doet dat al (28,8 tegen 16,8 tokens/s `[B]`).
- **Meer gesprekken tegelijk:** met vier gesprekken 197 tokens/s samen, 49 per gesprek (berekend). Ook goed voor een paar antwoorden naast elkaar.
- **Vooruit gokken** op het volgende woord en in dezelfde doorgang controleren; de Zybo doet dat.

**Hoe de uitvoerlaag telt** (2B4T, context 512, berekend): in bf16 29 tokens/s, in int8 41, met een ternaire voorselectie 62.

**KV-cache** in int8 bij 2048 plaatsen: 79 MB voor 2B4T en 117 MB voor Bonsai 1,7B. Dat past ruim, maar moet per token wel helemaal gelezen worden.

**Grotere modellen:** Bonsai 8B (1,77 GB met 1,725 bit per gewicht) past ook, met hooguit 18 tokens per seconde; 4B hooguit 38 (berekend).

**Klein model op de chip.** Al het blok-RAM samen is 6,9 MB. Van `trit` passen de gewichten daarin, maar niet ook de KV-cache van 512 plaatsen:

| Context | Gewichten | Embedding | KV-cache | Samen (van 2.713 M20K's) |
|---|---|---|---|---|
| 128 | 1.106 | 615 | 308 | 2.029 (75%) |
| 256 | 1.106 | 615 | 615 | 2.336 (86%) |
| 512 | 1.106 | 615 | 1.229 | 2.950 (109%), dus KV-cache naar DDR4 |

| Opzet | Eenheden | µs per token | tokens/s berekend | verwacht `[A]` |
|---|---|---|---|---|
| Alles op de chip, context 128 | 1.024 | 132 | 7.567 | 4.500 tot 6.100 |
| Alles op de chip, context 128 | 4.096 | 80 | 12.450 | 7.500 tot 10.000 |
| KV-cache in DDR4, context 512 | 1.024 | 221 | 4.521 | 2.700 tot 3.600 |

Hier tellen juist het rekenwerk en de vaste kosten per laag (1.000 klokslagen `[A]`). De marge van 60 tot 80% is voor zo'n klein model niet geijkt, dus dit is een orde van grootte. Een verhaaltje van 200 tokens staat er dan binnen een tiende seconde.

## 5. Ontwerp dat past

```
 DDR4 1 ──► lange lezer ──┐                      ┌─► normalisatie, ReLU²/SiLU, RoPE ─┐
                          ├─► 5 trits per byte ─►│   ternaire rekenrij (som per rij)  │─► activaties (blok-RAM)
 DDR4 2 ──► lange lezer ──┘                      └─► attention: 512 x 8 bits, softmax ┘        │
     ▲                                                                                         │
     └──────────── KV-cache ◄──────────────────────────────────────────────────────────────────┘
 RISC-V: volgorde van de lagen, kiezen van het woord, tekst          kabel: model laden, vraag en antwoord
```

| Onderdeel | Voorstel | Ruimte `[A]` |
|---|---|---|
| Ternaire rekenrij | 1.024 tot 4.096 keer kiezen uit +x, -x, 0, met optelboom. Een byte wordt via een tabel van 256 regels vijf keuzes. Bij Bonsai daarna één vermenigvuldiging per 128 gewichten | 26.000 tot 102.000 ALM's |
| Attention | int8 maal int8, twee per DSP; dezelfde vermenigvuldigers rekenen de voorgeselecteerde woorden precies uit | 256 DSP's, 5.000 tot 10.000 ALM's |
| Normalisatie | kwadraten optellen, dan 1/wortel uit een tabel met een verbeterstap | 10.000 tot 20.000 ALM's, samen met softmax en activatie |
| Softmax | exp uit een tabel in vaste komma, zoals het KV260-ontwerp; delen kan één keer aan het eind | zie boven |
| Beste woorden kiezen | een lijst van 256 in hardware | klein |
| DDR4-lezers | per kanaal een rij van lange aanvragen op 266 MHz, met `klok_fifo` naar de rekenklok | klein |
| Besturing | de RISC-V van dit project | ontwerp met Vérité en DDR4 nu: 39.761 ALM's `[M]` |

Samen met het bestaande RISC-V-ontwerp blijft dat naar schatting onder de helft van de ALM's. Voor het kleine model op de chip is het blok-RAM krap (75 tot 86%); laat de videokaarten daar weg.
De klok van 200 MHz is niet getoetst; op 150 MHz is de rij van 1.024 net iets te traag voor twee kanalen.

**Vaste komma eerst.** Leg elke afronding eerst vast in C. Dan kunnen C en RTL bit voor bit gelijk zijn, zoals nu met vemu. Ternair maal int8 is exact; normalisatie, softmax en schalen zijn dat niet vanzelf.

**Kan de RISC-V de besturing doen?** Ja. Per token zijn het een paar honderd opdrachten ("doe laag 7, matrix 3"), en de brug heeft al vensters voor registers buiten de caches. Hij kan ook uit de laatste 256 kandidaten een woord kiezen.
Rekenwerk moet hij niet doen. Alleen normalisatie en activatie van 2B4T zijn al ongeveer een miljoen kommagetalbewerkingen per token `[A]`: minstens 8 ms op 120 MHz, bijna evenveel als het lezen van alle gewichten. Hetzelfde geldt voor alle 128.256 uitkomsten nalopen.

**Dragen de Vérité of de Voodoo iets bij?** Niet aan het rekenen.

- De Vérité doet op 100 MHz hooguit één vermenigvuldiging per instructie. Alleen de lagen van 2B4T zouden dan ruim 20 seconden per token kosten. En de lessen van ronde 61 en 63 gelden ook hier: het heen en weer brengen eet de winst op `[M]`.
- De Voodoo vermenigvuldigt bij texturen wel veel kleine getallen, maar kan ze niet over een rij optellen en bewaren. Daar is geen matrix mee te rekenen.
- Wel bruikbaar: de DDR4-aansluiting, de RISC-V, de kabel met brug, de livepagina, en de Vérité als **scherm**: het antwoord en de attention in beeld. Dat voegt geen snelheid toe, wel een mooie demo.

## 6. Hetzelfde op een gewone computer

| Model | Waar | Tokens/s |
|---|---|---|
| 2B4T | [Apple M2, bitnet.cpp](https://github.com/Nantiro/bitnet-b1.58-2b-engine) | 30 tot 37 `[B]` |
| 2B4T | Apple M2, eigen engine van dezelfde maker (gesloten, zelf gemeld) | 82 `[B]` |
| 2B4T | [Apple M5 Max](https://arxiv.org/abs/2605.06485), Litespark | 38 tot 40 `[B]` |
| 2B4T | [laptopprocessor](https://arxiv.org/abs/2504.12285) (Intel i7-13800H), opgave Microsoft | 34 (29 ms per token) `[B]` |
| 2B4T | **onze kaart** | 38 tot 51 `[A]` |
| Bonsai 1,7B | [Apple M4 Pro](https://huggingface.co/prism-ml/Ternary-Bonsai-1.7B-gguf), GPU en processor | 229 en 123 `[B]` |
| Bonsai 1,7B | **onze kaart** | 49 tot 66 `[A]` |
| Bonsai 8B | Apple M4 Pro, GPU | 76 `[B]` |
| Bonsai 8B | **onze kaart** | hooguit 18 (berekend) |
| trit 15,7M | [AMD Ryzen 7 9800X3D](https://github.com/AutumnTrace/trit), één kern | 2.350 `[B]` |
| trit 15,7M | **onze kaart**, alles op de chip | 4.500 tot 10.000 `[A]` |

Voor een groot model wint de kaart dus niet: ongeveer gelijk aan gewone software op een laptop, en 2 tot 5 keer trager dan een Mac met goede software voor Bonsai 1,7B. De oorzaak is eenvoudig: de snelheid volgt de geheugenbandbreedte, en een M2 heeft ongeveer 64 GB/s `[B]` tegen onze 32,5.
Over stroomverbruik valt nog niets te zeggen; dat van onze kaart is niet gemeten.

De FPGA voegt wel iets anders toe: een ontwerp dat je helemaal zelf begrijpt en in handen hebt, vaste en voorspelbare rekentijd, en bij kleine modellen een heel korte wachttijd per token. Alleen daar is de kaart naar verwachting sneller: 2 tot 4 keer zo snel als één kern van een snelle processor, mits alles op de chip staat. Op een Mac kan stap 1 dat meten.

## 7. Advies

**Doen, als bouwproject. Niet doen als het om de snelste of zuinigste taalmodelmachine gaat.** Het past ruim, het risico is klein en het meeste bestaat al: geheugen, RISC-V, kabel en de werkwijze van C naar RTL.

**Eerste model: `trit` (15,7 miljoen gewichten).** Alles is int8 of ternair, de C-versie is klein, simuleren van een heel token is te doen, en laden duurt 3 seconden. Het vertelt alleen Engelse kinderverhaaltjes.
Let op: de maker heeft neuronen zonder werk weggesneden, dus de FFN is niet in elke laag even breed. Het ontwerp moet de maten per laag kunnen instellen.
**Daarna: Bonsai 1,7B of 2B4T.** Bonsai heeft de voorkeur: kleiner, helemaal ternair, en met kans op Nederlands. Voorwaarde is dat hij met activaties in int8 goed blijft werken; daar is hij misschien niet voor getraind. Lukt dat niet, dan 2B4T.

| Stap | Wat | Toetsbaar resultaat |
|---|---|---|
| 1 | `trit` in C met alleen gehele getallen, op de computer. Eerst akkoord nodig voor het ophalen van de gewichten | dezelfde tekst als het origineel zonder toeval, verlies op de testverhalen hooguit 1% hoger |
| 2 | Bonsai 1,7B op de computer proberen: Nederlands, en activaties afgerond naar int8. Kan naast stap 1, ook met akkoord voor het ophalen (0,46 GB) | oordeel over een vaste lijst Nederlandse vragen, met en zonder afronding |
| 3 | Ternaire rekenrij in SystemVerilog | bit voor bit gelijk aan C op willekeurige matrices en op echte lagen |
| 4 | Lange lezer voor beide DDR4-kanalen, met een klein meetontwerp | eerst simulatie, dan synthese; op de kaart (met akkoord) minstens 30 GB/s samen en 0 fouten |
| 5 | Heel `trit` in RTL: attention, normalisatie, softmax, besturing | de eerste 50 tokens in simulatie gelijk aan C |
| 6 | `trit` op de kaart, met akkoord | zelfde tekst als C, en sneller dan die ene processorkern (2.350 tokens/s) |
| 7 | Eventueel een eigen Nederlands verhaaltjesmodel met dezelfde maten | zelfde ontwerp, andere gewichten |
| 8 | Groot model uit DDR4, bestuurd door de RISC-V | zelfde tokens als C, minstens 35 tokens/s bij een korte vraag |

Stap 4 beslist over het grote model: haalt het DDR4 maar de helft, dan halveert de snelheid bijna. Hij hangt niet van stap 1 af en kan dus ook als eerste.

**Licenties.** Neem alleen ideeën over uit artikelen. Het KV260-ontwerp is Apache 2.0 en mag met naamsvermelding dienen als voorbeeld; het is wel op AMD-blokken gebouwd. Zet geen gewichten in deze repo, laat iedereen ze zelf ophalen.

## Wat nog onzeker is

- De bandbreedte van beide kanalen tegelijk op onze eigen kaart: niet gemeten.
- De klok van de rekenrij (200 MHz) en de ruimte per eenheid (25 ALM's): afgeleid van een Xilinx-ontwerp, niet gesynthetiseerd.
- Lange gesprekken: het rekenmodel is daar te gunstig.
- Of Bonsai goed Nederlands spreekt, en of hij activaties in int8 verdraagt.
- Eigenschappen van de Arria 10 (M20K van 20.480 bits en 40 bits breed, twee vermenigvuldigers van 18x19 per DSP) komen uit zoekresultaten van het [handboek](https://docs.altera.com/r/docs/683461/current/arria-10-core-fabric-and-general-purpose-i/os-handbook); de pagina's zelf waren niet te openen.

## Samenvatting

- **Haalbaar?** Ja, zowel een klein model in de chip als een model van 2 miljard gewichten uit het DDR4.
- **Verwachte snelheid:** 38 tot 51 tokens per seconde voor BitNet 2B4T en 49 tot 66 voor Bonsai 1,7B, bij een kort gesprek. Voor het kleine verhaaltjesmodel duizenden per seconde. Alles is berekend; er is niets op onze kaart gemeten.
- **Wat het oplevert:** bij de grote modellen geen snelheidswinst op een moderne Mac, wel een eigen taalmodelmachine die je tot op de bit kunt volgen.
- **Eerste stap:** het kleine model `trit` in C met gehele getallen nabouwen. Daarvoor is akkoord nodig om de gewichten op te halen: `tinystories-15m.trit`, 4,5 MB, van [github.com/AutumnTrace/trit](https://github.com/AutumnTrace/trit) (CDLA-Sharing-1.0).
