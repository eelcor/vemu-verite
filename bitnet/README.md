# bitnet: een ternair taalmodel met alleen gehele getallen

Stap 1 uit [docs/BITNET_ONDERZOEK.md](../docs/BITNET_ONDERZOEK.md): het verhaaltjesmodel [trit](https://github.com/AutumnTrace/trit) (15,4 miljoen gewichten in het bestand, Engels) nagebouwd in C, zoals het later in de FPGA moet rekenen.
Eigen code, geen bron van trit overgenomen; het bestandsformaat en de rekenregels komen uit de beschrijving daar.

| Bestand | Wat |
|---|---|
| `kern.c`, `kern.h` | het model, zonder kommagetallen |
| `trit.c` | bestand lezen, schalen vooraf omzetten naar gehele getallen, tekst naar woorden, woord kiezen, opdrachtregel |
| `ref.c`, `ref.h` | hetzelfde model met kommagetallen, alleen als maatstaf |
| `toets.py` | toets met een zelfgemaakt model; heeft geen download nodig |
| `rtl/rekenrij.sv` | de ternaire rekenrij in SystemVerilog |
| `rtl/tb_rekenrij.sv`, `rtl/ref_maal.c`, `rtl_toets.py` | testbank, de maatstaf in C (`maal()` uit `kern.c`) en de toets |
| `rtl/langlezer.sv` | lezer voor lange stukken uit het DDR4, voor een kanaal of beide naast elkaar |
| `rtl/meting_1768.sv`, `meting.py`, `meting_quartus.py` | meetontwerp voor de snelheid van het DDR4 op de kaart, de bediening en het Quartus-project |
| `rtl/emif_snel.sv`, `rtl/tb_langlezer.sv`, `rtl/tb_keten.sv`, `rtl/tb_meting.sv`, `lezer_toets.py` | geheugenmodel, testbanken en de toets voor de lezer |
| `rtl/trit_kern.sv`, `rtl/trit_schaal.sv`, `rtl/trit_aandacht.sv` | het hele model in SystemVerilog |
| `rtl/pak.c` | zet een `.trit`-bestand om naar de inhoud van de geheugens, en maakt het programma voor de kern |
| `rtl/tb_trit.sv`, `rtl/tb_schaal.sv`, `rtl/ref_schaal.c`, `trit_toets.py` | testbanken, maatstaf en toets voor het hele model |
| `rtl/trit_1768.sv`, `trit1768.py`, `bord_quartus.py` | het bordontwerp voor de 1768, de bediening en het Quartus-project |
| `rtl/tb_bord.sv`, `bord_toets.py` | testbank en toets van het bordontwerp, via de JTAG-kant |
| `pagina.html`, `pagina_toets.py` | de livepagina, en een toets daarvan met een nagemaakte kaart |
| `trit_quartus.py` | proefproject van alleen de kern, om klok en ruimte te meten; niet om te laden |
| `model/`, `uit/` | gedownloade bestanden en gebouwde programma's; staan niet in git |

```sh
python3 bitnet/toets.py                                                   # alleen Python 3 en een C-compiler
cc -std=c99 -O3 -o bitnet/uit/trit bitnet/trit.c bitnet/kern.c bitnet/ref.c -lm
bitnet/uit/trit bitnet/model/tinystories-15m.trit --begin "The dragon was sad because" --seed 2
bitnet/uit/trit bitnet/model/tinystories-15m.trit --vergelijk 60 --meet   # tegen de kommaversie, met de breedtes
python3 bitnet/toets.py bitnet/model/tinystories-15m.trit bitnet/model/logits.bin   # ook tegen het origineel
python3 bitnet/rtl_toets.py                                               # de rekenrij tegen C; Icarus nodig, ongeveer 40 seconden
python3 bitnet/rtl_toets.py --kapot                                       # bouwt 19 fouten in: vindt de toets ze?
python3 bitnet/rtl_toets.py --ruimte                                      # schatting van de ruimte, met Yosys
python3 bitnet/lezer_toets.py                                             # de DDR4-lezer, de keten met de rekenrij en het meetontwerp; ongeveer 50 seconden
python3 bitnet/lezer_toets.py --kapot                                     # bouwt 15 fouten in de lezer: vindt de toets ze?
python3 bitnet/trit_toets.py                                              # het hele model tegen C, met kleine zelfgemaakte modellen; Icarus nodig, ongeveer een minuut
python3 bitnet/trit_toets.py --kapot                                      # bouwt 25 fouten in: vindt de toets ze?
python3 bitnet/trit_toets.py --model bitnet/model/tinystories-15m.trit    # het echte model; Verilator 5 nodig
python3 bitnet/bord_toets.py                                              # het bordontwerp: laden en zelf schrijven; Icarus nodig, ongeveer drie minuten
python3 bitnet/pagina_toets.py                                            # de livepagina, zonder kaart; een paar seconden
```

Het model haal je zelf op uit `models/` van trit (4,5 MB, CDLA-Sharing-1.0), en `logits.bin` uit `crates/trit-model/tests/fixtures/`.

## Zo rekent de kern

- **Schalen los van de getallen.** Een vector bestaat uit gewone gehele getallen en één schaal: 24 bits en een macht van twee.
- **Normaliseren en afronden in één keer.** Na elke RMSNorm volgt afronden op int8 ten opzichte van de grootste waarde: `q = rond(127 x g / max|x g|)`. De wortel valt weg uit de getallen en komt alleen in de schaal. Dat scheelt een deling per getal.
- **ReLU in het kwadraat** gaat rechtstreeks op de som van de ternaire rij; de schaal wordt gewoon mee gekwadrateerd.
- **Softmax** werkt met machten van 2: het hele deel is een schuif, het gebroken deel een tabel van 1.024 regels (één M20K). Er wordt pas aan het eind één keer per kop gedeeld.
- **q, k en v** gaan per kop naar int8, met een eigen schaal per plaats. De uitvoerlaag krijgt 16 bits maal int8.
- Tekst buiten ASCII telt als letters `[A]`; het origineel kijkt naar de Unicode-soort. Voor Engels maakt dat niet uit.

## De ternaire rekenrij

`rekenrij.sv` rekent `y = W x` uit, met W van -1, 0 en +1 en x van int8. De uitkomst is bit voor bit die van `maal()`, zonder afkappen.
`BANEN` rijen tegelijk en `BYTES` bytes per rij per klokslag geven samen `BANEN x BYTES x 5` eenheden. De maten van de matrix staan bij elke start.

**Een matrix rekenen:** schrijf x in een van de twee banken (`x_we`, per woord `5 x BYTES` getallen, laagste kolom onderaan), geef `start` met de maten en de bank, en bied de woorden met gewichten aan.
De uitkomsten komen per `BANEN` rijen, op volgorde. Invoer en uitvoer mogen haperen. De volgende vector mag vast in de andere bank; schrijf niet in een bank waarvan `x_bezig` aan staat. Voor q, k en v kan dezelfde bank drie keer gebruikt worden.

**Gewichten in het geheugen.** De bytes zijn dezelfde als in het `.trit`-bestand: vijf gewichten per byte, `(w0+1) + 3(w1+1) + 9(w2+1) + 27(w3+1) + 81(w4+1)`, en elke rij begint op een nieuwe byte. Alleen de volgorde is anders, omdat er meer rijen tegelijk gaan:

```
bestand:    rij 0 helemaal, rij 1 helemaal, ...              een rij = ceil(kol / 5) bytes
rekenrij:   woord 0 = [rij 0: bytes 0..B-1] [rij 1: bytes 0..B-1] ... [rij N-1: bytes 0..B-1]       N = BANEN, B = BYTES
            woord 1 = dezelfde rijen, bytes B..2B-1, enzovoort; na de laatste kolommen volgen rij N tot 2N-1
            rij 0 en de laagste byte staan in de laagste bits
```

Een rij begint dus altijd op een nieuw woord. Plaatsen voorbij de laatste rij of kolom tellen niet mee, wat er ook staat. Met `BANEN = 1` is het de volgorde van het bestand, met opvulling aan het eind van elke rij.

**Randgevallen**

- Bytes 243 tot 255 bestaan niet. Zo'n byte telt als vijf nullen, en `uit_fout` staat aan bij de groep rijen waar hij in zat. `trit.c` weigert zulke bestanden al bij het laden.
- x = -128 rekent goed, al maakt `kern.c` die waarde nooit.
- Een maat van 0 of groter dan `MAXRIJ` of `MAXKOL` wordt niet gestart en zet `maat_fout`.
- De som is 19 bits bij `MAXKOL` = 1.536.

**Snelheid:** `ceil(rij / BANEN) x ceil(kol / (5 x BYTES)) + K + 4` klokslagen per matrix, met K = ceil(log2(5 x BYTES)). Voor 384 breed passen 13 bytes per baan goed (6 woorden, 98% bezet). In een proefsynthese met Quartus haalt de rij van 4.160 eenheden 216 MHz en kost hij 34,5 ALM's per eenheid; zie hoofdstuk 9 van het onderzoek. Opnieuw doen: `python3 bitnet/proef_quartus.py <map>` maakt het project.

## Het hele model in SystemVerilog

`trit_kern.sv` doet precies wat `stap()` in `kern.c` doet. Vier rekendelen werken op gedeelde geheugens:

| Deel | Wat | Hoeveel tegelijk (P = 32) |
|---|---|---|
| S | schalen: maal, delen, wortel. Een pijplijn, elke klokslag een nieuwe opdracht | 1 |
| V | vectoren: normaliseren, afronden, schaal toepassen, kwadraat, draaien | 32 getallen |
| M | de ternaire rekenrij | 32 rijen van 128 kolommen |
| A | `q . k`, softmax, weging van v, en de uitvoerlaag | 64 vermenigvuldigers |

**Programma.** Er is geen vaste volgorde in de hardware. `pak.c` schrijft een programma zonder sprongen, met alle lagen achter elkaar; de lagen mogen dus verschillen. Een opdracht wacht zelf tot zijn schalen er zijn en tot de delen klaar zijn die hij noemt.
Zo loopt het rekenen met schalen door terwijl V en M bezig zijn. De velden van een opdracht staan boven in `trit_kern.sv`.

**Gebruik**

1. Vul de geheugens via de laadpoort (`l_we`, vak, rij, deel, 40 bits) met de uitvoer van `pak MODEL P BYTES hex CTX`.
2. Zet `token` en `plaats` klaar en geef `start`. Met `wil_uit` = 0 onthoudt de kern het token alleen; dat is sneller, en genoeg voor alle woorden van de vraag behalve het laatste.
3. De uitkomsten komen op volgorde uit `uit_l`; een echte waarde is `uit_l` maal `uit_schaal`. Als `bezig` laag is, staat in `beste` het woord met de grootste uitkomst.
4. `fout` hoort 0 te blijven: reststroom liep vol, schaal buiten bereik, of een ongeldig gewicht.

Een nieuw gesprek begint gewoon weer op plaats 0. De maten zijn parameters; `pak MODEL P BYTES maten CTX` geeft ze. Een kop moet 2P breed zijn, en 4P kolommen moeten in 5 x BYTES passen.

**Verschil met C:** de reststroom is hier 32 bits en loopt vast op de grootste waarde. In C is hij 64 bits. Bij het echte model kwam hij niet boven 25 bits.

**Geheugens.** Elk geheugen is een eigen module (`geh_diep`, `geh_klein`). Staat het rechtstreeks in een generate-lus, dan bouwt Quartus het bit voor bit op en loopt de synthese op tot tientallen GB.

## Op de 1768

`trit_1768.sv` zet de kern op de kaart. Het model en een begin komen over de JTAG-kabel; daarna kiest de kaart zelf steeds het waarschijnlijkste woord, tot het eindtoken of tot de context vol is. De kabel is tijdens het schrijven dus niet de rem.

```sh
pc/bewaakt.sh ip.log python3 bitnet/bord_quartus.py <quartus> <map> 180 256    # het project: 180 MHz, context 256; daarna in die map: pc/draai.sh trit
python3 bitnet/trit1768.py laad                                                # het model naar de kaart, een keer na het laden van het ontwerp
python3 bitnet/trit1768.py schrijf "Once upon a time"
python3 bitnet/trit1768.py toets                                               # elke uitkomst tegen de C-versie
python3 bitnet/trit1768.py pagina --netwerk CODE                               # livepagina op http://<adres>:8769/CODE/
```

Hangt de kaart aan een andere machine, geef dan `--vrtjtag fpga1768/host/linux/op_afstand.sh` mee. `trit1768.py` laadt nooit zelf een ontwerp.
Per token bewaart de kaart het gekozen woord, het aantal klokslagen en een controlegetal over alle uitkomsten. `toets` rekent datzelfde getal uit met `kern.c`. Kiezen met toeval kan op de kaart nog niet.
Met context 256 op 180 MHz is de timing gehaald en schrijft de kaart ruim 3.800 tokens per seconde; op 200 MHz is de timing niet gehaald.

**Livepagina.** Typ een begin en de kaart schrijft het verhaal af. Tik op een woord om het verhaal daar af te breken en er iets anders achter te zetten; zo komen er ook zonder toeval nieuwe verhalen uit.
De knop "Vergelijk met C" rekent het verhaal na met `kern.c`. De genoemde snelheid is die van de kaart zelf, zonder kabel en netwerk. Zonder `--netwerk` is de pagina alleen op de eigen computer te openen.
Valt de verbinding met de kaart weg, dan verbindt het programma bij het volgende verzoek opnieuw en zet het zo nodig het model terug.
