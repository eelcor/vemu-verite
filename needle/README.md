# needle: een klein beslismodel met alleen gehele getallen

[Needle 3](https://huggingface.co/Cactus-Compute/needle3) van Cactus Compute (121 miljoen gewichten, Apache 2.0) nagebouwd in C, zoals het in een FPGA zou rekenen. Eigen code; de rekenregels en het bestandsformaat komen uit de openbare beschrijving en broncode van Cactus.
Uitkomsten en de vraag of dit op de 1768 zin heeft: [docs/NEEDLE_ONDERZOEK.md](../docs/NEEDLE_ONDERZOEK.md).

| Bestand | Wat |
|---|---|
| `kern.c`, `kern.h` | het model, zonder kommagetallen |
| `needle.c` | bestand lezen, getallen vooraf omzetten, opdrachten van de standaardinvoer |
| `ref.py` | hetzelfde model met kommagetallen en zonder KV-cache, als maatstaf; ook de tokenizer |
| `kies.py` | kiezen uit een lijst, met een kans per keuze |
| `proef.py`, `laagje.py` | kleine eigen proef in het Engels en Nederlands; een beslislaagje dat van een paar voorbeelden leert |
| `gpu.py`, `gpu_vragen.py` | Needle op een videokaart, om de snelheid te meten |
| `tiny_rekenmodel.py` | rekenmodel voor tiny-decision-1.1b op de FPGA |
| `nl/` | een eigen Nederlands beslismodel in de vorm van `trit` |
| `toets.py` | toets met zelfgemaakte modellen; heeft geen download nodig |
| `model/`, `uit/` | gedownload bestand en gebouwd programma; staan niet in git |

```sh
cc -std=c99 -O3 -o needle/uit/needle needle/needle.c needle/kern.c bitnet/kern.c -lm
python3 needle/toets.py             # C tegen de maatstaf; Python 3 met numpy en een C-compiler
python3 needle/toets.py --kapot     # bouwt 20 fouten in: vindt de toets ze?
python3 needle/toets.py --echt      # ook met het echte model
python3 needle/kies.py --ijk "doe de lamp uit" set_lights="Turn the lights on or off." play_music="Play a song."
python3 needle/proef.py --ijk       # 144 vragen, ongeveer een minuut
```

`needle3.cact` (35 MB) haal je zelf op bij Hugging Face en zet je in `needle/model/`.

## Zo rekent de kern

- **Gewichten van 2 bits** zijn -10, -3, 3 of 10 maal een schaal per 128 gewichten. Dat ligt binnen 0,4% van de tabel in het bestand.
- **De invoer wordt eerst gedraaid** met een Walsh-Hadamard-matrix per 128 getallen: alleen optellen en aftrekken.
- **Het n-gramgeheugen** is al gedraaid opgeslagen en gaat zo de volgende matrix in; twee keer draaien valt weg. De afronding op int8 daar slaat de C-versie over.
- **De brede laag** bestaat uit drie Kronecker-producten van 32 x 32, met 16 bits.
- **Het mengen van de vier banen** normaliseert een matrix van 4 x 4 twintig keer. De getallen lopen van e^-23 tot e^14, dus elk heeft een eigen exponent. Met 10 ronden of minder klopt de uitkomst niet meer.

## Het Nederlandse model (`nl/`)

| Bestand | Wat |
|---|---|
| `voorbeelden.py`, `verdeel.py`, `voegtoe.py`, `vast.py` | voorbeelden laten schrijven door een taalmodel, en toetsvragen eruit houden |
| `leraar.py` | vectoren van `bge-m3` via ollama, als leraar en als vergelijking |
| `woorden.py`, `model.py`, `leer.py` | woordenlijst, model en training in torch |
| `beslis.py` | kiezen met de C-versie van `bitnet/` |
| `gewoon.py`, `nadoen.py` | eerst gewoon Nederlands leren: bij losse zinnen van [Tatoeba](https://tatoeba.org) de vectoren van `bge-m3` nadoen |
| `letters.py`, `apart.py` | vergelijking met tellen zonder taalmodel en met `bge-m3` |
| `bord.py` | kiezen en meten op de kaart, met `trit_1768` erop; `--nep` zonder kaart |
| `toets_nl.py` | toets zonder gegevens; torch nodig, een tot drie minuten |

```sh
python3 needle/nl/toets_nl.py
cd needle/nl
python3 leer.py data/voorbeelden.jsonl data/nl.pt --met-vast --leraar data/leraar.npz --stappen 2500
# of eerst gewoon Nederlands leren (Tatoeba: nummer, taal, zin; gescheiden door tabs), en dan leer.py met --start data/basis.pt
python3 gewoon.py data/zinnen.tsv data/voorbeelden.jsonl data/gewoon
python3 nadoen.py data/gewoon data/voorbeelden.jsonl data/basis.pt
python3 beslis.py data/nl.pt "er zit een gat in de weg" straat="Kapotte wegen en stoepen melden." afval="Vragen over afval."
```

De voorbeelden en het getrainde model staan niet in git (`nl/data/`).
