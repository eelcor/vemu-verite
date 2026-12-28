# Logboek: vQuake op de kaart (nacht van 25 december 2026)

Per stap: wat, waarom en uitkomst.

1. **Nieuwe versie geladen** (`verite_1768_dos3.rbf`, Vérité als PCI-kaart). Het testprogramma haalt alle dertien onderdelen op de kaart.
2. **vQuake gestart.** Console in beeld via de Vérité; bij de eerste demo stopt het met een paginafout op eip 1FBE2.
3. **Nog eens gedraaid,** om toeval uit te sluiten. Zelfde registers, dus altijd dezelfde fout.
4. **Geheugen van de pc uitgelezen via JTAG.** De paginatabel noemt de pagina aanwezig en op 24A230 staat een geldig hoekpunt. Het adres klopt dus.
5. **QEMU met 16 MB in plaats van 32 MB:** vQuake loopt door. Te weinig geheugen is dus niet de oorzaak.
6. **CR2 gezocht in het uitgelezen geheugen:** niet bewaard.
7. **Simulatie met tussenstanden gebouwd.** De fout komt pas na honderden miljoenen cycli. Met een tussenstand elke 20 miljoen cycli hoeft alleen het laatste stuk opnieuw, dan met alle signalen erbij.
8. **Andere levels en andere timing geprobeerd.** Steeds dezelfde plek met dezelfde registers, ook als een lus van 7 seconden wordt ingekort. Het is dus geen toevallige samenloop; het hangt af van gegevens en adressen.
9. **Momentopname uit QEMU.** vQuake loopt in QEMU tot het begin van de functie die de vlakken laadt; geheugen en registers worden bewaard. Een kleine ROM hervat die toestand op de kaart. Zelfde crash, in 0,6 seconde en zonder DOS.
10. **Echte foutadres gevonden:** CR2 = 10000000, dus adres 0 van het programma. De processor voerde `flds (%edi)` uit met adres 0 terwijl `edi` 305DE0 is: een fout in de z86-processor, niet in onze geheugenbrug.
11. **De fout nagespeeld in simulatie.** Dezelfde momentopname in Verilator geeft na 1.219.382 klokken precies dezelfde crash (CR2 = 10000000, eip 1FBE2, zelfde registers). Daar zijn alle signalen te zien.
12. **Oorzaak gevonden.** De z86 voert opdrachten vooruit uit. Na een verkeerd voorspelde sprong was al een deling (`fdiv`, volgnummer 2D1) gestart. Die werd geannuleerd, maar de deler rekende door en meldde
    zijn uitslag 70 klokken later alsnog. De wachtrij vergelijkt maar 5 bits van het volgnummer, en `flds` wachtte op nummer 2F1: precies 32 verder, dus dezelfde 5 bits. `flds` nam de uitslag van de dode deling
    over (onderste helft 0) als adres. Daarom hing de fout af van de volgorde van opdrachten en niet van toeval.
13. **Herstel:** `pc/z86_herstel.py`. Als het venster met lopende opdrachten wordt geleegd, worden nu ook de delers en de vermenigvuldiger geleegd. `quartus.py`, `bouw.sh` en `bouw_dos.sh` passen dit toe op een eigen kopie; de bron van z86 verandert niet.
14. **Eigen proef:** `pc/deling.asm` lokt de fout uit zonder bestanden van derden. Op de oorspronkelijke z86 gaan 6 kettingen fout, op de herstelde 0.
15. **Synthese van de herstelde versie gestart** (`dos4`).
16. **640x480 voorbereid in QEMU.** `+vid_mode 5` stopte met "v_malloc: pointer out of range". Met `-nodma` reserveert vQuake 128 KB om beelden in op te bouwen, terwijl 640x480 in een keer 300 KB vraagt. `tools/vquake_groot.py` maakt daar in de
    lokale kopie 1 MB van (vier bytes). Daarna draaien 512x384, 640x480 en 800x600 in QEMU.
17. **Synthese klaar:** timing gehaald, 0,36 ns over op de zwaarste klok, 100.089 ALM's (23%). Bestand: `fpga1768/uit/verite_1768_dos4.rbf`.
18. **Geladen en getoetst op de kaart.** Alle dertien onderdelen goed. De momentopname uit stap 9 komt nu voorbij de plek van de crash en loopt door tot de eerste DOS-aanroep (die zit niet in de momentopname).
19. **vQuake draait op de kaart.** De demo speelt, en ook een nieuw spel start; lopen en schieten werken.
20. **640x480 werkt op de kaart** met de aangepaste kopie `pc/dos/vquake_hoog.img`. Gemeten met `timedemo demo1`, steeds alle 969 beelden:

    | Stand | Tijd | Beelden per seconde |
    |---|---|---|
    | 320x200 | 96,3 s | 10,1 |
    | 512x384 | 150,4 s | 6,4 |
    | 640x480 | 176,3 s | 5,5 |

    Ter vergelijking: gewone Quake op de processor alleen haalde 7,7 op 320x200. 640x480 heeft bijna vijf keer zoveel punten maar kost nog geen twee keer zoveel tijd; bij lage standen is de processor dus vermoedelijk de rem `[A]`.
21. **Pagina voor de iPad.** `tools/dos1768.py ... --netwerk CODE`, met knoppen voor aanraken. Vanaf een ander apparaat bereikbaar met de code, zonder de code een 404. Op een iPad zelf is hij niet geprobeerd, wel in een venster van die maat met aanraking.
    In DOS start `vq` op 320x200, `vq512` op 512x384 en `vq640` op 640x480.

## Wat remt vQuake af?

22. **Gemeten waar de tijd blijft.** Via JTAG 2.700 keer per seconde gelezen welke opdracht de processor uitvoert en hoe vol de FIFO van de Vérité staat. De Vérité staat 60 tot 69% van de tijd stil; de processor is de rem.
23. **Grootste losse oorzaak:** elk woord voor de Vérité gaat met een `out`-opdracht, en die kost op de z86 36,7 klokken. Via het geheugen kost hetzelfde woord er 5,2 (`pc/kosten.asm`).
24. **Proef:** `tools/vquake_snel.py` zet in een eigen kopie een routine die via het geheugen schrijft. 320x200 gaat van 10,1 naar 11,2 beelden per seconde, 512x384 van 6,4 naar 7,2 en 640x480 van 5,5 naar 6,1.
25. **Geheugen nagemeten** met de tellers van de z86 (`pc/tel.asm`): missers kosten samen ongeveer 8% van de tijd. Dat is dus niet de rem.
26. **Wat daarna overblijft:** op 640x480 wacht de processor op de Vérité terwijl die texturen inlaadt; verder is het gewoon rekenwerk van Quake. De snelle kopie staat in `pc/dos/vquake_snel.img`.
27. **Processor op 80 MHz en texturen sneller** (`verite_1768_dos5.rbf`). 320x200 gaat van 11,2 naar 18,1 beelden per seconde, 512x384 van 7,2 naar 11,6 en 640x480 van 6,1 naar 9,9. De processor blijft de rem: de Vérité is maar 25 tot 30% van de tijd bezig. Zie ronde 33 en 34 in `SPEC_NOTES.md`.
28. **Snellere video-encoder** (`verite_1768_dos6.rbf`). Een beeld van 640x480 inpakken kost 5,6 in plaats van 33 ms. vQuake zelf wordt daar niet sneller van en er komen ook niet meer beelden aan; elk beeld is er wel 27 ms eerder.
29. **Volledige z86 op 57 MHz** (`verite_1768_dos7.rbf`). 320x200 gaat van 18,1 naar 21,8 beelden per seconde, 512x384 van 11,6 naar 13,7 en 640x480 van 9,9 naar 11,7. 80, 60 en 58 MHz haalden de timing niet. Zie ronde 35 in `SPEC_NOTES.md`.
30. **Opnieuw gezocht naar de rem.** Een kortere routine voor het reserveren van ruimte in de opdrachtbuffer (`pc/vquake_ruimte.asm`) scheelt maar 1%. De echte rem naast het rekenwerk: 13% (320x200) tot 25% (640x480) van de tijd wacht de processor tot er plaats is in de FIFO van 32 woorden, terwijl de Vérité tijdens het rekenen meestal stilstaat. Zie ronde 36 in `SPEC_NOTES.md`.
31. **Lange wachtrij voor de FIFO gebouwd** (`verite_1768_dos8.rbf`, 32768 woorden). In simulatie verdwijnt het wachten vrijwel en blijft het kaartgeheugen byte voor byte gelijk. De timing klopt (0,125 ns over op de processorklok). Op de kaart gaat 320x200 van 21,8 naar 24,6 beelden per seconde, 512x384 van 13,7 naar 17,2 en 640x480 van 11,7 naar 15,1. Zie ronde 37 in `SPEC_NOTES.md`.
32. **Snellere brug en instelbare klok** (`verite_1768_dos9.rbf`). Timing gehaald, 0,465 ns over op de processorklok. De brug scheelt op de kaart maar 1%: 24,8 beelden per seconde op 320x200, 17,3 op 512x384 en 15,2 op 640x480. Overgeklokt naar 76 MHz (`--stand 3`) wordt het 32,2 op 320x200 en 19,1 op 640x480. Alle DOS-toetsen waren daar goed, maar een lange duurproef is niet gedaan. Zie ronde 38 in `SPEC_NOTES.md`.
33. **Traag onder water: oorzaak gevonden.** vQuake rekt het beeld onder water op dezelfde plaats in het geheugen uit, en de Vérité wachtte daarbij na elk punt. In simulatie is het uitrekken met de nieuwe `rtl/kleurpijp.sv` 5,6 keer zo snel, met hetzelfde beeld. Op de kaart (`verite_1768_dos10.rbf`) gaat 640x480 met een steeds golvend beeld van 5,5 naar 15,4 beelden per seconde en 320x200 van 17,9 naar 23,0; boven water blijft de snelheid gelijk. Overgeklokt naar 76 MHz is het onder water 29,8 op 320x200 en 17,3 op 640x480. Zie ronde 39 in `SPEC_NOTES.md`.
