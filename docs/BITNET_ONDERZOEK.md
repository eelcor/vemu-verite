# Een BitNet-taalmodel op de 1768: kan dat?

Verkenning van 29 en 30 december 2026, en wat ervan gebouwd is. Het kleine model `trit` draait helemaal op de kaart (hoofdstuk 11). Hoofdstuk 8 beschrijft de versie in C met alleen gehele getallen, hoofdstuk 9 de ternaire rekenrij en hoofdstuk 10 de lezer voor het DDR4, met de op de kaart gemeten bandbreedte. De grote modellen zijn alleen doorgerekend. `[M]` = gemeten in dit project, `[B]` = uit een bron, `[A]` = aanname.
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
| **Zelf gemeten, 64 lijnen, achter elkaar lezen `[M]`** (hoofdstuk 10) | 16,4 GB/s | **32,7 GB/s** |
| Haalbaar achter elkaar, 72 lijnen, [door derden gemeten](https://github.com/chdxD1/catapult-v3-smartnic-fpga) op een verwante Catapult v3 `[B]` | 18,3 GB/s | niet gemeten |
| Aangehouden in het rekenmodel, 64 lijnen, zelfde 95% | 16,3 GB/s | 32,5 GB/s |

- **De aanname klopt** `[M]`: gemeten is 32,7 GB/s, een half procent meer dan het rekenmodel aanhoudt.
- **`ddr4_mem.sv` is hiervoor niet bruikbaar.** De poort is 64 bits op 100 MHz, dus nooit meer dan 0,8 GB/s, en hij wacht bij elke misser op één regel van 256 bytes. Daarmee zou 2B4T op hooguit 1,6 tokens per seconde komen (berekend).
  Nodig is een lezer die lange, opeenvolgende stukken rechtstreeks bij de regelaar opvraagt. De gewichten liggen op volgorde, dus dat is een eenvoudig patroon.
- **Laden over de kabel** gaat met 1668 KB/s op 15 MHz `[M]`: het kleine model in 3 seconden, Bonsai 1,7B in 4 minuten, 2B4T in 8 minuten, Bonsai 8B in ongeveer 18 (berekend). Dat hoeft één keer per sessie, maar na het laden van een ander FPGA-ontwerp opnieuw,
  want dan vervaagt het geheugen `[M]`. De tekst zelf is een paar bytes per token. De kabel is dus geen bezwaar.
- In een pc met PCIe kan het veel sneller: [derden maten](https://github.com/KiritakeKumi/MS1768-Arria10-BasePackage) op de 1768 ongeveer 3 GB/s `[B]`.

## 4. Rekenmodel

Per token komen alle gewichten één keer langs. Elke stap duurt zo lang als het traagste van geheugen en rekenwerk; de stappen worden opgeteld. De ternaire matrices tellen met het aantal klokslagen dat de rekenrij in simulatie nodig heeft (hoofdstuk 9). Aangenomen `[A]`: 200 MHz, 4.096 ternaire eenheden, 512 vermenigvuldigers van 8x8 bits,
KV-cache in int8, 4.000 klokslagen per laag voor de rest, en 34,5 ALM's per ternaire eenheid `[M]` (hoofdstuk 9).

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

| Ternaire eenheden | ALM's | poort van 0,8 GB/s | 1 kanaal | 2 kanalen |
|---|---|---|---|---|
| 128 | 4.416 | 1,6 | 10,2 | 10,2 |
| 512 | 17.664 | 1,6 | 31,7 | 39,7 |
| 1.024 | 35.328 | 1,6 | 31,7 | **61,7** |
| 4.096 | 141.312 | 1,6 | 31,7 | 61,7 |

Vanaf ongeveer 1.000 eenheden (8% van de chip) is het DDR4 de rem, en meer rekenwerk helpt een enkel gesprek niet. De grote chip helpt pas als één keer lezen voor meer tokens telt:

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
| Alles op de chip, context 128 | 1.040 | 135 | 7.418 | 4.500 tot 5.900 |
| Alles op de chip, context 128 | 4.160 | 83 | 12.054 | 7.200 tot 9.600 |
| KV-cache in DDR4, context 512 | 1.040 | 224 | 4.468 | 2.700 tot 3.600 |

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
| Ternaire rekenrij | 1.024 tot 4.096 keer kiezen uit +x, -x, 0, met optelboom. Een byte wordt via een tabel van 256 regels vijf keuzes. Bij Bonsai daarna één vermenigvuldiging per 128 gewichten | 35.000 tot 141.000 ALM's `[M]` |
| Attention | int8 maal int8, twee per DSP; dezelfde vermenigvuldigers rekenen de voorgeselecteerde woorden precies uit | 256 DSP's, 5.000 tot 10.000 ALM's |
| Normalisatie | kwadraten optellen, dan 1/wortel uit een tabel met een verbeterstap | 10.000 tot 20.000 ALM's, samen met softmax en activatie |
| Softmax | exp uit een tabel in vaste komma, zoals het KV260-ontwerp; delen kan één keer aan het eind | zie boven |
| Beste woorden kiezen | een lijst van 256 in hardware | klein |
| DDR4-lezers | per kanaal een rij van lange aanvragen op 266 MHz, met `klok_fifo` naar de rekenklok | klein |
| Besturing | de RISC-V van dit project | ontwerp met Vérité en DDR4 nu: 39.761 ALM's `[M]` |

Samen met het bestaande RISC-V-ontwerp blijft dat met 1.024 eenheden naar schatting onder een kwart van de ALM's, en met 4.096 rond de helft. Voor het kleine model op de chip is het blok-RAM krap (75 tot 86%); laat de videokaarten daar weg.
De rekenrij alleen haalt 200 MHz (hoofdstuk 9); het hele ontwerp is nog niet getoetst. Op 150 MHz is de rij van 1.024 net iets te traag voor twee kanalen.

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
| trit 15,7M | **onze kaart**, alles op de chip | 4.500 tot 9.600 `[A]` |

Voor een groot model wint de kaart dus niet: ongeveer gelijk aan gewone software op een laptop, en 2 tot 5 keer trager dan een Mac met goede software voor Bonsai 1,7B. De oorzaak is eenvoudig: de snelheid volgt de geheugenbandbreedte, en een M2 heeft ongeveer 64 GB/s `[B]` tegen onze 32,5.
Over stroomverbruik valt nog niets te zeggen; dat van onze kaart is niet gemeten.

De FPGA voegt wel iets anders toe: een ontwerp dat je helemaal zelf begrijpt en in handen hebt, vaste en voorspelbare rekentijd, en bij kleine modellen een heel korte wachttijd per token. Alleen daar is de kaart naar verwachting sneller: 2 tot 4 keer zo snel als één kern van een snelle processor, mits alles op de chip staat. Onze eigen C-versie haalt 713 tokens/s op één kern van een Apple M1 Max `[M]`, maar die is niet op snelheid geschreven.

## 7. Advies

**Doen, als bouwproject. Niet doen als het om de snelste of zuinigste taalmodelmachine gaat.** Het past ruim, het risico is klein en het meeste bestaat al: geheugen, RISC-V, kabel en de werkwijze van C naar RTL.

**Eerste model: `trit` (15,7 miljoen gewichten).** Alles is int8 of ternair, de C-versie is klein, simuleren van een heel token is te doen, en laden duurt 3 seconden. Het vertelt alleen Engelse kinderverhaaltjes.
Let op: de maker heeft neuronen zonder werk weggesneden, dus de FFN is niet in elke laag even breed. Het ontwerp moet de maten per laag kunnen instellen.
**Daarna: Bonsai 1,7B of 2B4T.** Bonsai heeft de voorkeur: kleiner, helemaal ternair, en met kans op Nederlands. Voorwaarde is dat hij met activaties in int8 goed blijft werken; daar is hij misschien niet voor getraind. Lukt dat niet, dan 2B4T.

| Stap | Wat | Toetsbaar resultaat |
|---|---|---|
| 1 | `trit` in C met alleen gehele getallen, op de computer | **klaar**, zie hoofdstuk 8 (verlies gemeten op zelf geschreven verhalen, niet op de testverhalen) |
| 2 | Bonsai 1,7B op de computer proberen: Nederlands, en activaties afgerond naar int8. Kan naast stap 1, ook met akkoord voor het ophalen (0,46 GB) | oordeel over een vaste lijst Nederlandse vragen, met en zonder afronding |
| 3 | Ternaire rekenrij in SystemVerilog | **klaar in simulatie**, zie hoofdstuk 9: bit voor bit gelijk aan C op willekeurige matrices en op echte lagen. De klok is nog niet getoetst |
| 4 | Lange lezer voor beide DDR4-kanalen, met een klein meetontwerp | eerst simulatie, dan synthese; op de kaart (met akkoord) minstens 30 GB/s samen en 0 fouten |
| 5 | Heel `trit` in RTL: attention, normalisatie, softmax, besturing | **klaar in simulatie**, zie hoofdstuk 11: een heel verhaaltje van 137 tokens gelijk aan C. Nog niet door Quartus |
| 6 | `trit` op de kaart, met akkoord | zelfde tekst als C, en sneller dan die ene processorkern (2.350 tokens/s) |
| 7 | Eventueel een eigen Nederlands verhaaltjesmodel met dezelfde maten | zelfde ontwerp, andere gewichten |
| 8 | Groot model uit DDR4, bestuurd door de RISC-V | zelfde tokens als C, minstens 35 tokens/s bij een korte vraag |

Stap 4 beslist over het grote model: haalt het DDR4 maar de helft, dan halveert de snelheid bijna. Hij hangt niet van stap 1 af en kan dus ook als eerste.

**Licenties.** Neem alleen ideeën over uit artikelen. Het KV260-ontwerp is Apache 2.0 en mag met naamsvermelding dienen als voorbeeld; het is wel op AMD-blokken gebouwd. Zet geen gewichten in deze repo, laat iedereen ze zelf ophalen.

## Wat nog onzeker is

- De klok van het hele ontwerp. De rekenrij alleen haalt 200 MHz in Quartus, maar met attention, geheugen en besturing eromheen kan het lager uitvallen.
- Lange gesprekken: het rekenmodel is daar te gunstig.
- Of Bonsai goed Nederlands spreekt, en of hij activaties in int8 verdraagt.
- Eigenschappen van de Arria 10 (M20K van 20.480 bits en 40 bits breed, twee vermenigvuldigers van 18x19 per DSP) komen uit zoekresultaten van het [handboek](https://docs.altera.com/r/docs/683461/current/arria-10-core-fabric-and-general-purpose-i/os-handbook); de pagina's zelf waren niet te openen.

## 8. Uitkomst van stap 1: `trit` met alleen gehele getallen

De code staat in [`bitnet/`](../bitnet/README.md). `kern.c` bevat geen kommagetallen; de toets vertaalt het bestand ook met kommaregisters verboden. Alles hieronder is `[M]`, op de computer.

```
The dragon was sad because he was lonely. He had no friends and was very lonely. He sat in the corner of the room and watched the stars.
Suddenly, he heard a voice. He looked around and saw a little girl. She had a very sweet smile on her face.
```

**Klopt het met het origineel?**

| Vergelijking | Uitkomst |
|---|---|
| Onze kommaversie met de meegeleverde uitkomsten van trit (10 tokens x 4.096 woorden) | grootste verschil 0,00003% van het bereik |
| Onze gehele versie met diezelfde uitkomsten | grootste verschil 0,44% van het bereik, 10 van 10 keer dezelfde eerste keus |
| Onze kommaversie, tekst zonder toeval | gelijk aan de [gepubliceerde tekst](https://github.com/AutumnTrace/trit/blob/main/train/results/samples.md) |
| Onze gehele versie, tekst zonder toeval | gelijk tot in de derde alinea; daar kiest hij één keer een ander woord en loopt het einde anders. Met 12 bits voor q, k en v eindigt de tekst wel hetzelfde |
| Gehele tegen kommaversie, 60 verhalen, 10.018 tokens | verlies 0,68949 tegen 0,68953; 99,4% dezelfde eerste keus |

**Niet vergeleken:** het verlies op de echte testverhalen (het origineel meldt 1,3411), want die dataset is niet opgehaald. Het verlies hierboven is van verhalen die het model zelf schreef, en dus lager. Teksten met toeval zijn ook niet woord voor woord naast het origineel gelegd.

**Hoeveel bits zijn er nodig?** Dezelfde 60 verhalen. KL is de afstand tussen de kansen van beide versies; 0 is gelijk.

| q, k en v | invoer uitvoerlaag | reststroom achter de komma | zelfde eerste keus | KL | verlies (komma: 0,68953) |
|---|---|---|---|---|---|
| 12 | 16 | 16 | 99,5% | 0,00015 | 0,68953 |
| **8** | **16** | **16** | 99,4% | 0,00018 | 0,68949 |
| 8 | 8 | 16 | 99,3% | 0,00029 | 0,68935 |
| 6 | 16 | 16 | 99,0% | 0,00049 | 0,68976 |
| 5 | 16 | 16 | 98,3% | 0,00151 | 0,69107 |
| 4 | 16 | 16 | 96,4% | 0,00642 | 0,69569 |
| 8 | 16 | 10 | 99,3% | 0,00019 | 0,68960 |
| 8 | 16 | 8 | 99,3% | 0,00023 | 0,68937 |
| 8 | 16 | 6 | 98,8% | 0,00067 | 0,69045 |

De KV-cache mag dus in int8, zoals het rekenmodel aannam, en ook 6 bits werkt nog redelijk. De reststroom kan met 10 bits achter de komma toe. Dit geldt voor dit model; een groter model moet opnieuw gemeten worden.

**Breedtes voor de RTL** (met teken; gemeten over 10.321 tokens; het maximum volgt uit de maten van het model)

| Stap | Gemeten | Maximum |
|---|---|---|
| Som over een ternaire rij, attention en w_up (384 breed) | 15 bits | 17 |
| Som over een ternaire rij, w_down (1.536 breed) | 14 | 19 |
| q en k na de draaiing | 15 | 18 |
| ReLU in het kwadraat | 28 | 33 |
| Getal naar de normalisatie, teruggebracht op grootte | 16 | 16 |
| Som van kwadraten | 38 | 42 |
| x maal g in de normalisatie | 31 | 31 |
| q maal k, opgeteld over een kop | 19 | 21 |
| Score voor de softmax, 10 bits achter de komma | 17 | begrensd op 26 |
| Som van de kansen | 24 | 27 |
| Weging van v | 17 | 18 |
| Som van weging maal v | 28 | 35 |
| Reststroom x, 16 bits achter de komma | 25, grootste waarde 130 | geen vaste grens |
| Reststroom x met 10 bits achter de komma (berekend) | 19 | geen vaste grens |
| h maal embedding | 28 | 32 |
| Uitkomst per woord | 41 | 47 |

Bouw de RTL op het maximum, behalve de reststroom: geef die een paar bits extra en laat hem vastlopen op de grootste waarde in plaats van om te slaan.

**Geheugen** (uit het bestand, 2.713 M20K's op de chip)

| Onderdeel | Bytes | M20K's |
|---|---|---|
| Ternaire lagen, vijf gewichten per byte | 2.776.548 | 1.085 |
| Embedding, ook uitvoerlaag, int8 | 1.572.864 | 615 |
| Schalen van normalisatie en embedding, 16 bits | 51.176 | 20 |
| Tabel voor de draaiing, 512 plaatsen | 65.536 | 26 |
| Tabel voor de softmax | 2.304 | 1 |
| KV-cache, int8, context 128 / 256 / 512 | 786.432 / 1.572.864 / 3.145.728 | 308 / 615 / 1.229 |
| **Samen bij context 128 / 256 / 512** | | **2.055 / 2.362 / 2.976** (76% / 87% / 110%) |

Dit is alleen de inhoud. Voor genoeg gewichten per klokslag moet alles over veel blokken naast elkaar, en dat kost nog wat ruimte: 1.134 tot 1.169 M20K's voor de lagen in plaats van 1.085 (hoofdstuk 9).

**Wat we leerden voor het ontwerp**

- **Delen telt mee.** Zoals de C-code nu rekent zijn er ruim 500 delingen per token en 33 wortels (geteld uit de code). Een deler van 25 klokslagen die ze een voor een doet, kost dan ruim 60 µs, bijna evenveel als de hele berekende tijd per token.
  Een deler in pijplijn, die elke klokslag kan beginnen, lost dat op. Een deel is ook te vermijden: delen door vaste getallen kan vooraf.
- **De FFN is per laag anders:** 1.536, 1.502, 1.438, 1.374, 1.456, 1.515, 1.535 en 1.536 breed. Het gemiddelde in de normalisatie blijft over 1.536 lopen.
- **Een fout die we maakten:** de uitkomsten per woord zijn 41 bits, maar de schaalfunctie kon er 38 aan. De tekst zonder toeval bleef goed, met toeval kwamen er onzinwoorden in. Er is nu een aparte toets voor de schaalfuncties, en het echte model draait foutloos met bewaking op overloop.

## 9. Uitkomst van stap 3: de ternaire rekenrij

`bitnet/rtl/rekenrij.sv` rekent een ternaire matrix maal een int8-vector uit. Het is alleen simulatie; de uitleg en de volgorde in het geheugen staan in [`bitnet/README.md`](../bitnet/README.md).

**Opbouw.** Meer rijen van de matrix tegelijk ("banen"), en per baan een aantal bytes van vijf gewichten per klokslag. Alle banen krijgen dezelfde kolommen van de vector. Beide aantallen zijn parameters; de maten van de matrix staan bij elke start.
Alleen één lange rij tegelijk zou niet werken: met 4.096 eenheden en 384 kolommen staat dan 90% stil.

**Klopt het met C?** `[M]` Ja, bit voor bit, met `maal()` uit `kern.c` zelf als maatstaf. Getoetst op vijf maten van 5 tot 4.160 eenheden, met haperende invoer en uitvoer, op de uiterste sommen (alles +1 of -1 met x = 127 en -128), op rijen en groepen die niet vol zijn, en op alle 48 matrices van een token van `trit` met de echte vectoren.
Van 19 expres ingebouwde fouten vindt de toets ze alle 19.

**Klokslagen** `[M]`, van start tot de laatste uitkomst, zonder haperen: `ceil(rij / banen) x ceil(kol / kolommen per woord) + K + 4`, met K het aantal lagen van de optelboom (7 bij 13 bytes, 8 bij 26).

| Alle ternaire lagen van `trit`, een matrix tegelijk | Eenheden | Klokslagen | Als elke eenheid altijd werk had | Bezet |
|---|---|---|---|---|
| 16 banen van 13 bytes (formule) | 1.040 | 14.112 | 13.319 | 94% |
| 64 banen van 13 bytes (formule) | 4.160 | 3.936 | 3.330 | 85% |
| 32 banen van 26 bytes (gemeten in simulatie) | 4.160 | 3.987 | 3.330 | 84% |

Het rekenmodel ging uit van altijd bezet, en dat was te gunstig. `tools/bitnet_model.py` rekent nu met de formule. Voor `trit` scheelt dat 3 tot 4% per token bij deze maten; voor de grote modellen verandert er bijna niets, want daar is het geheugen de rem.
Het model rekent elke laag nog met een volle FFN van 1.536. Het laden van de vector telt niet mee: dat kan in een tweede bank terwijl de vorige matrix loopt `[A]`.

**Ruimte** `[A]`, met Yosys voor Cyclone V, dat hetzelfde soort ALM heeft. Het eerste getal veronderstelt dat kleine LUT's altijd met twee in een ALM passen, het tweede dat dat nooit lukt.

| Rekenrij | Eenheden | ALM's | Per eenheid | Deel van de chip |
|---|---|---|---|---|
| 16 banen van 13 bytes | 1.040 | 20.000 tot 31.000 | 19 tot 30 | 5 tot 7% |
| 64 banen van 13 bytes | 4.160 | 79.000 tot 123.000 | 19 tot 30 | 19 tot 29% |

- Ruim de helft van de LUT's zit in het uitpakken van de bytes. Gewichten als twee bits bewaren maakt dat bijna gratis, maar kost een kwart meer blok-RAM. Voor `trit` op de chip is het blok-RAM juist krap, dus blijft het vijf per byte.
- Zet de tabel voor het uitpakken niet als kaal geheugen in de RTL. Yosys maakte er dan een blok-RAM per byte van: 832 stuks bij de grote maat.
- De gewichten voor 4.160 eenheden komen als woord van 6.656 bits uit het blok-RAM. Dat vraagt 167 M20K's naast elkaar en 7 diep.

**Met Quartus** `[M]` (Pro 25.3, Arria 10 10AXF40AA, elk één keer; klok in het slechtste geval, 100 graden). Project: `bitnet/proef_quartus.py`. Alle aansluitingen lopen er via registers; die tellen niet mee in de ruimte.

| Rekenrij | Eenheden | Eis | Gehaald | ALM's | Per eenheid | Deel van de chip |
|---|---|---|---|---|---|---|
| 8 banen van 26 bytes | 1.040 | 200 MHz | 227,9 MHz | 35.853 | 34,5 | 8% |
| 32 banen van 26 bytes | 4.160 | 200 MHz | **216,2 MHz** | 143.563 | 34,5 | 34% |
| 32 banen van 26 bytes | 4.160 | 267 MHz | 227,8 MHz, eis niet gehaald | 143.650 | 34,5 | 34% |

- De 200 MHz is dus haalbaar, ook met de vector naar alle 32 banen. De klok van de DDR4-regelaar (267 MHz) haalt hij zo niet; daar zit een `klok_fifo` tussen.
- De rij is groter dan Yosys schatte: 34,5 in plaats van 19 tot 30 ALM's per eenheid. Het rekenmodel gebruikt nu het gemeten getal. Er zijn geen DSP's nodig.
- Het is de rij alleen. In een compleet ontwerp kan de klok lager uitvallen.

## 10. Uitkomst van stap 4, eerste deel: de lange DDR4-lezer

`bitnet/rtl/langlezer.sv` leest lange, opeenvolgende stukken uit een DDR4-kanaal. Getoetst in simulatie en gemeten op de kaart.

**Opbouw.** Een opdracht is een beginadres en een aantal woorden van 64 bytes. De lezer knipt hem in aanvragen van 2 tot 64 woorden en vraagt ver vooruit, zolang er plaats is in een rij van 64 KB. Hapert de afnemer, dan gaat er niets verloren.
De uitvoer is 128 bytes per klokslag van 200 MHz. Met 64 bytes zou de rekenklok zelf de rem zijn (12,8 GB/s per kanaal).

**Past op de rekenrij.** Beide kanalen samen geven woorden van 256 bytes: precies 8 banen van 32 bytes, 1.280 eenheden. De gewichten liggen dan om en om, 128 bytes per kanaal. Bij 2.560 kolommen (2B4T) zijn alle woorden vol; bij 2.048 (Bonsai) is 98% bezet.

**Uitkomsten in simulatie.** De snelheid hangt af van het geheugenmodel `emif_snel.sv`: DDR4-2133, 64 van de 72 lijnen voor gegevens, en 4,3% van de tijd stil voor het verversen `[A]`. Dat model geeft hooguit 16,3 GB/s per kanaal.
Deze getallen zeggen dus dat de lezer het geheugen bijhoudt, niet hoe snel het echte geheugen is.

| Proef | Uitkomst |
|---|---|
| Een kanaal, aanvragen van 4 tot 64 woorden | 16,3 GB/s |
| Een kanaal, aanvragen van 2 woorden | 11,2 GB/s; de lezer heeft drie klokslagen per aanvraag nodig |
| Beide kanalen, meetontwerp via JTAG | 32,4 GB/s, 0 fout |
| Geheugen, lezer en rekenrij samen, alle 48 matrices van een token van `trit` | sommen gelijk aan C, 32,7 GB/s; de rekenrij wacht op het geheugen, zoals verwacht |

- Getoetst met willekeurige opdrachten, haperend geheugen, een trage afnemer, drie rekenklokken en omgevallen bits. De toets vindt alle 15 expres ingebouwde fouten.
- Het meetontwerp `meting_1768.sv` schrijft een patroon, leest het terug en telt klokslagen, fouten, de tijd tot het eerste antwoord en het langste gat. `bitnet/meting.py` bedient het; `bitnet/meting_quartus.py` zet het project klaar.

**Synthese** `[M]`: timing gehaald met 0,297 ns over. De lezer haalt 227 MHz (nodig: 200), de kant van de regelaar 333 (nodig: 267). Het hele meetontwerp kost 5.374 ALM's (1%) en 62 M20K's.

**Op de kaart** `[M]`, 30 december 2026. Per meting 1 GB per kanaal, elk woord vergeleken met het patroon. Herhaald met 2 GB (min 1 MB) per kanaal.

| | Kanaal 1 | Kanaal 2 | Beide tegelijk |
|---|---|---|---|
| Schrijven, woord voor woord | 16,25 GB/s | 16,25 GB/s | 32,5 GB/s |
| Lezen, aanvragen van 2 woorden | 10,99 GB/s | 10,99 GB/s | 21,99 GB/s |
| Lezen, aanvragen van 4 tot 64 woorden | 16,4 GB/s | 16,4 GB/s | **32,7 GB/s** |

- 0 fouten en 0 pariteitsfouten in alle metingen. Dat is 96% van de piek; de eis in het plan was 30 GB/s.
- Vanaf 4 woorden maakt de lengte van de aanvraag niets uit. De kanalen hinderen elkaar niet.
- Het eerste antwoord komt meestal na 120 ns (tijdens het verversen tot 305), het langste gat is 360 ns (het verversen). Een rij van 64 KB vangt dat ruim op.
- Dit is achter elkaar lezen. Verspreid lezen is niet gemeten; voor gewichten is dat niet nodig.

**Nog niet gedaan:** er kan nog geen ander deel van het ontwerp bij hetzelfde kanaal; daar is later een verdeler voor nodig.

## 11. Uitkomst van stap 5: heel `trit` in SystemVerilog

`bitnet/rtl/trit_kern.sv` krijgt een token en geeft de uitkomst voor alle 4.096 woorden, plus het woord met de grootste uitkomst. De eerste tabel is simulatie, daarna volgt de kaart. Uitleg en aansluitingen staan in [`bitnet/README.md`](../bitnet/README.md).

**Klopt het met C?** `[M]` Ja, bit voor bit, met `kern.c` zelf als maatstaf.

| Proef | Uitkomst |
|---|---|
| Het echte model, 66 tokens, alle 4.096 uitkomsten per token (Verilator) | 0 verschillen |
| Het echte model schrijft zelf verder na "The dragon was sad because", altijd het waarschijnlijkste woord | 137 tokens, tot en met het eindteken dezelfde tekst als C |
| Zes kleine modellen met willekeurige gewichten: 1 tot 8 koppen, 1 tot 2 lagen, FFN van 9 tot 128, alleen nullen, context helemaal vol (Icarus) | 0 verschillen |
| De schalenrekenaar los, 3.758 opgaven met veel randgevallen | 0 verschillen |
| 25 expres ingebouwde fouten | alle 25 gevonden, nadat de toets op vier plekken was aangescherpt |

**Snelheid.** `[M]` 39.487 klokslagen voor het eerste token, en 96 erbij voor elke plaats verder. Over het verhaaltje gemiddeld 46.300. Op 200 MHz zou dat ruim **4.300 tokens per seconde** zijn `[A]`. Gemeten op de kaart, bij 175 en 180 MHz: ruim 3.800, zie onder. Ter vergelijking: 2.350 op één kern van een snelle processor `[B]`, en 713 voor onze eigen C-versie.

| Waar blijft de tijd (eerste token) | Klokslagen |
|---|---|
| Uitvoerlaag: h maal de hele embedding, 64 getallen per klokslag | 24.600 (62%) |
| Alle lagen samen | 14.900 |
| Erbij per plaats verder, voor attention | 96 |

- De uitvoerlaag is dus de rem. Twee keer zoveel vermenigvuldigers daar haalt er 12.300 klokslagen af. Tijdens het lezen van de vraag is hij niet nodig: die tokens kosten 14.900 klokslagen.
- Het rekenmodel schatte 7.200 tot 9.600 tokens per seconde in de praktijk bij context 128. Dat was te gunstig: het rekende met meer vermenigvuldigers dan dit ontwerp heeft.

**Ruimte en klok** `[M]`, proefsynthese met Quartus van alleen de kern (eis 200 MHz, traagste geval: 100 graden):

| | Context 128 | Context 256 |
|---|---|---|
| Logica (ALM's) | 208.305 (49%) | 213.326 (50%) |
| Blok-RAM (M20K) | 2.309 (85%) | 2.669 (98%) |
| DSP's | 184 (12%) | 184 (12%) |
| Klok, eerste ronde | 166,8 MHz | 154,1 MHz |
| Klok, tweede ronde | 177,7 MHz | 195,8 MHz |

- De rem was eerst het omhulsel van de proef en daarna signalen die naar honderden geheugens over de hele chip moeten. In de tweede ronde staan de adressen een klokslag eerder klaar.
- Bijna alle paden die daarna nog te traag waren voor 200 MHz begonnen bij het programmageheugen. Daar zit nu een registertrap achter; dat kost 41 klokslagen per token (0,1%).

**Op de kaart** `[M]`, met `bitnet/rtl/trit_1768.sv`. Nu met context 256 op 180 MHz; Quartus geeft 185,5 MHz, dus de timing is gehaald:

| Begin | Geschreven | Tokens per seconde | Tegen C |
|---|---|---|---|
| "Once upon a time" | 147 tokens in 38,7 ms | 3.837 | alle uitkomsten gelijk |
| "The dragon was sad because" | 132 tokens in 34,4 ms | 3.888 | alle uitkomsten gelijk |
| "Tom and Lily went to the park. They saw a big" | 142 tokens in 38,5 ms | 3.794 | alle uitkomsten gelijk |

- Drie keer gedraaid, elke keer hetzelfde. Alle drie de verhaaltjes lopen door tot het eindteken; bij context 128 werden ze afgekapt.
- Het ontwerp neemt 50% van de logica in, 99% van het blok-RAM en 12% van de DSP's.

De eerste versie op de kaart had context 128 en liep op 175 MHz (Quartus: 177,3 MHz):

| Begin | Geschreven | Tokens per seconde | Tegen C |
|---|---|---|---|
| "Once upon a time" | 124 tokens in 32,8 ms | 3.823 | alle uitkomsten gelijk |
| "The dragon was sad because" | 123 tokens in 32,6 ms | 3.819 | alle uitkomsten gelijk |
| "Tom and Lily went to the park. They saw a big" | 116 tokens in 31,7 ms | 3.791 | alle uitkomsten gelijk |

- Vergeleken via een controlegetal over alle 4.096 uitkomsten van elk geschreven token. Vijf keer gedraaid, elke keer hetzelfde.
- Het model laden over de kabel duurt 5 seconden. Tijdens het schrijven doet de kabel niets: de kaart kiest zelf steeds het waarschijnlijkste woord.
- Die eerste versie nam 55% van de logica in, doordat het geheugen voor de uitslagen in losse registers stond. In de versie met context 256 is dat hersteld.

**200 MHz is met de hele kaart eromheen niet gehaald** `[M]`; deze versies zijn niet geladen:

| Bordversie, eis 200 MHz | Klok |
|---|---|
| Context 128 | 180,3 MHz |
| Context 256 | 173,3 MHz |
| Context 256, uitslaggeheugen hersteld | 176,0 MHz |

- In de laatste versie begint het traagste pad bij het resetsein. De andere trage paden lopen vooral van de opdrachtregisters naar de rekendelen, en van de adressen van attention naar het geheugen voor k en v.

**Nog niet gedaan**

- Kiezen met toeval (temperatuur, top-p) zit niet in de kern. Die geeft alle uitkomsten naar buiten; zelf kiest hij alleen het waarschijnlijkste woord.

## Samenvatting

- **Haalbaar?** Ja, zowel een klein model in de chip als een model van 2 miljard gewichten uit het DDR4.
- **Verwachte snelheid:** 38 tot 51 tokens per seconde voor BitNet 2B4T en 49 tot 66 voor Bonsai 1,7B, bij een kort gesprek. Voor het kleine verhaaltjesmodel duizenden per seconde. Voor de grote modellen zijn de tokens per seconde berekend; daarvan is op de kaart alleen het geheugen gemeten.
- **Wat het oplevert:** bij de grote modellen geen snelheidswinst op een moderne Mac, wel een eigen taalmodelmachine die je tot op de bit kunt volgen.
- **Eerste stap, klaar:** het kleine model `trit` schrijft verhaaltjes in C met alleen gehele getallen, vrijwel zonder verlies ten opzichte van het origineel.
- **Ook klaar, in simulatie:** de ternaire rekenrij in SystemVerilog, bit voor bit gelijk aan `bitnet/kern.c`.
- **Ook klaar, gemeten op de kaart:** de lange DDR4-lezer haalt 32,7 GB/s zonder fouten. De rekenrij haalt in een proefsynthese 216 MHz. De schatting voor het grote model blijft dus staan.
- **Ook klaar, gemeten op de kaart:** heel `trit` in SystemVerilog schrijft op de 1768 ruim 3.800 tokens per seconde bij 180 MHz, met dezelfde uitkomsten als de C-versie. Met context 256 passen hele verhaaltjes.
- **Volgende stap:** een snellere uitvoerlaag; die kost nu 62% van de tijd bij het eerste token.
