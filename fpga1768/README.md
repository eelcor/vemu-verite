# De chip op een Microsoft Catapult 1768

`verite_1768.sv` zet de RTL-chip uit `rtl/` op de Arria 10 van de 1768, met 4 MB blok-RAM of het DDR4 van de kaart, een JTAG-brug en een JPEG-encoder.
De kaart heeft geen beelduitgang: de host leest het beeld via de USB-JTAG-aansluiting (FT232H).

| Bestand | Inhoud |
|---|---|
| `verite_1768.sv/.qsf/.sdc/.qpf` | bordontwerp en Quartus Pro-project (`10AXF40AA`, zo heet de `10AXF40GAA` in Quartus) |
| `jtag_brug.sv` | geheugen lezen en schrijven, opdrachten en status via USER0 en USER1; ook het blok-RAM |
| `jpeg_enc.sv`, `jpeg_tab.sv` | JPEG-encoder, 4:2:0, als pijplijn: ongeveer 440 cycli per blok van 16x16 (ronde 34 in `SPEC_NOTES.md`); de tabel komt uit `tools/mjpeg.py tabel` |
| `ddr4_mem.sv` | tussengeheugen van 512 KB en klokovergang voor het DDR4 |
| `ddr4_ip.py`, `ddr4.qsf`, `ddr4.sdc` | DDR4-regelaar laten maken door Quartus, pennen, tijdseisen |
| `emif_model.sv`, `tb_ddr4.sv` | gedragsmodel van de DDR4-regelaar en losse testbank |
| `tb_1768.sv`, `tb_jpeg.sv` | testbanken voor `make bord-test` |
| `host/` | `vrtjtag`, het Mac-programma voor de kabel; `host/bouw.sh` gebruikt een JTAG-bibliotheek (FPGAProgrammerKit) die hier niet bij zit; onder Linux is die niet nodig |
| `host/linux/` | hetzelfde voor Linux, plus `vrtlaad` om een ontwerp te laden; alleen een C-compiler nodig |

Synthese: zet de bestanden uit deze map en `rtl/{vrt_delen,risc_core,geheugen,fill_engine,driehoek,kleurpijp,pixel_engine,verite_chip}.sv`
(in een submap `rtl/`) bij elkaar. Het ontwerp loopt rechtstreeks op de 100 MHz van de kaart. Draai `quartus_syn`, `quartus_fit`, `quartus_asm` en `quartus_sta` met `verite_1768`.

### Met DDR4

```sh
python3 ddr4_ip.py /pad/naar/quartus ip     # maakt ip/emif (van Altera: niet meeleveren)
echo 'source ddr4.qsf' >> verite_1768.qsf   # in een kopie van het project
```

Twee kanalen van 2 GB, DDR4-2133. Kanaal 1 (boven, adres 0) is het geheugen van de chip, die er 4 MB van ziet, zoals een echte kaart.
Kanaal 2 (onder, vanaf 0x80000000) is alleen van de host en heeft een eigen tussengeheugen van 128 KB. In de 64 datalijnen die
overblijven staat een pariteitsbit per byte. Na het laden kalibreert de regelaar eerst; schrijf pas als bit 0 van statuswoord 5 (kanaal 1) of 7 (kanaal 2) aan is.

```sh
python3 tools/kaart1768.py stand                # leeft het ontwerp?
python3 tools/kaart1768.py geheugen             # DDR4 beproeven, verspreid over 2 GB
python3 tools/kaart1768.py toets --demo tnl     # één beeld tekenen, ruw teruglezen en met vemu vergelijken
python3 tools/kaart1768.py live --demo tnl      # MJPEG-stroom op http://localhost:8768
python3 tools/kaart1768.py live --demo landschap   # zelf vliegen met de pijltjestoetsen
```

Deze programma's laden zelf nooit een ontwerp op de kaart. **De kaart wordt zonder ventilator snel te heet.**

### Kaart aan een Linux-machine, beeld op de Mac

De Quartus Programmer ziet de kaart niet: de USB-chip (FT232H) is geen USB-Blaster. `host/linux/` praat er rechtstreeks mee. Eenmalig, met sudo, voor toegang tot de chip:

```sh
echo 'SUBSYSTEM=="usb", ATTR{idVendor}=="0403", ATTR{idProduct}=="6014", MODE="0660", GROUP="plugdev"' | sudo tee /etc/udev/rules.d/60-ft232h.rules
sudo udevadm control --reload && sudo udevadm trigger --subsystem-match=usb --attr-match=idVendor=0403
```

Op de Linux-machine: `sh bouw.sh`, `./vrtjtag keten` (leest alleen het nummer van de FPGA) en `./vrtlaad ontwerp.rbf` (37 s voor 44 MB). Op de Mac blijft alles
hetzelfde, met `--vrtjtag fpga1768/host/linux/op_afstand.sh` erachter; dat start `vrtjtag` via ssh (plek: `KAART_HOST` en `KAART_PAD`).
Bij `live --demo pc` haalt `vrtjtag` de beelden zelf op en stuurt ze als één stroom; zo telt de vertraging van het netwerk niet per beeld mee (60 beelden per seconde).
De seriële poort `/dev/ttyUSB0` van de kaart is na gebruik weg tot de kabel er opnieuw in gaat; dat is de bedoeling.

### Met een processor

Met de macro `PC` zit er een z86 naast de Vérité, op 50 MHz. `python3 pc/quartus.py <map z86> <uitvoermap>` zet het project klaar. Het programma
(`pc/demo.asm`) zit in het ontwerp en start met opdracht 3. Statuswoord 6 geeft het beeld dat te zien is en waar de processor bezig is; opdracht 8 met
0xFFFFFFFF laat de encoder steeds dat beeld nemen. Toetsen en kijken: `tools/kaart1768.py toets|live --demo pc`. De andere demo's werken met dit ontwerp niet.
Opdracht 12 zet een toetscode (set 1) in het toetsenbord van de pc; in het livebeeld werken de pijltjes, S en W.
Met de macro `DOS` staat er een losse DOS-pc op kanaal 2 (`pc/pc_dos.sv`): opdracht 13 zet hem aan, 14 en 15 geven de grootte van de schijf, en status 8 tot 11 vertellen hoe hij ervoor staat.
Zijn VGA zet beelden in kanaal 1 vanaf 16 MB; opdracht 10 met 0 comprimeert het laatste.
Met `DOS` en `VRTPCI` samen (`python3 pc/quartus.py <map z86> <uitvoermap> <map z86_pc> vrt`) hangt de Vérité als PCI-kaart aan die pc. De chip heeft dan 8 MB in kanaal 1, opdracht 3 en 5 doen niets, en status 6
en 11 en opdracht 10 volgen het beeld dat aanstaat, van de VGA of van de Vérité. Onze ROM (`tools/vrtbios.py`) moet dan op C8000 staan. Getoetst in simulatie;
de synthese haalt de timing (0,36 ns over, 100.089 ALM's, 23%), en op de kaart slaagt `tools/dos1768.py toets` en draait vQuake (`verite_1768_dos4.rbf`, met het herstel van de z86).
Bediening met `tools/dos1768.py`; zie `docs/DOS_PLAN.md`, stap 4.

Met `VOODOO` er ook bij hangt er een Voodoo 1 naast de Vérité (zSST, niet meegeleverd), met 8 MB in kanaal 1 vanaf 24 MB. Zet een programma hem aan, dan volgen encoder, status 6 en status 11 zijn beeld (bit 49 hoog). Project maken met `voodoo=<map zSST>` achter `pc/quartus.py`; de klokregels staan in `pc/voodoo.sdc`.
De synthese haalt de timing (303.283 ALM's, 71%, `verite_1768_dos11.rbf`) en op de kaart slaagt `tools/dos1768.py voodoo`. Zie ronde 42 en 43 in `SPEC_NOTES.md`.
De versie met 128 MB, de gammatabel van de Voodoo in de encoder en GLQuake is `verite_1768_dos17.rbf`; zie ronde 47 tot en met 51 (daarvoor `verite_1768_dos16.rbf`, zonder het wachten op de beeldwissel, `verite_1768_dos15.rbf`, met vage vloeren, `verite_1768_dos14.rbf`, met te vage texturen, en `verite_1768_dos13.rbf`, ronde 45). Status 13 en 14 meten de Voodoo en zijn lange wachtrij (ronde 47).

Met `GELUID` erbij (`geluid` achter `pc/quartus.py`) komt er een Sound Blaster 16 met OPL3 in de pc: `verite_1768_dos18.rbf`, 312.486 ALM's (73%). Die versie mist de timing met 0,025 ns
op de processorklok bij 100 graden, maar werkt op de gekoelde kaart. Status 15 en 10 geven het geluid door; toetsen met `tools/dos1768.py geluid`. Zie ronde 52.

Met `RISCV` naast `DOS` en `VRTPCI` staat er een RISC-V op 120 MHz op de plaats van de DOS-pc (`python3 pc/quartus_rv.py VexiiRiscv.v <uitvoermap>`): 39.761 ALM's (9%), +0,360 ns. `tools/rv1768.py` bedient hem; zie [docs/RISCV.md](../docs/RISCV.md).

## Leds

Een led knippert zolang het onderdeel werk heeft: 0,04 s aan, 0,04 s uit bij 100 MHz, en tweemaal zo lang bij 50 MHz. Hoog is aan.

| led | betekenis |
|---|---|
| 0 | hartslag: de klok loopt |
| 1, 2 | gegevens van de host, gegevens naar de host |
| 3 | opdrachten naar de chip |
| 4 | RISC-kern voert instructies uit |
| 5, 6 | Fill Engine, Pixel Engine |
| 7 | JPEG-encoder |
| 8 | brandt vast: de chip is gestopt of zag een ongeldige instructie |

## JTAG

USER1 (IR `0x00E`), 64 bits, bit 0 eerst: erin `{24'b0, op[7:0], arg[31:0]}`, eruit het gekozen statuswoord.

| op | werking |
|---|---|
| 1, 2 | leesadres, schrijfadres voor USER0 |
| 3 | bit 0: chip loopt (anders reset; dat leegt ook de opdrachtrij) |
| 4 | USER0 gaat naar de opdrachtrij (4096 plaatsen, daarna de invoer-FIFO) |
| 5 | één opdrachtwoord |
| 11 | tellers van statuswoord 5 op nul |
| 6 | statuswoord: 5 en 7 (DDR4-kanaal 1 en 2) {pariteitsfouten, missers, 0, kalibratie mislukt, gelukt}, 0 naam, 1 {cycli, tijd}, 2 {instructies, halt-oorzaak}, 3 {rij, fifo, fout, stil, halt, loopt}, 4 {lengte, vol, bezig} van de encoder |
| 7 | kwantisatie: bit 24 kleur, bits 22:17 plaats, bits 16:0 = 65536/q |
| 8, 9 | encoder: bronadres, doeladres |
| 10 | encoder start: {bytes per regel, hoogte/16, breedte/16} |

USER0 (IR `0x00C`): een reeks van 64-bits woorden vanaf het lees- of schrijfadres; het laagste adres komt eerst. De brug haalt één woord vooruit,
dus zet voor elke nieuwe reeks eerst het leesadres.
