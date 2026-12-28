# RTL: de RISC-kern, de engines, de caches en de geheugenregeling in SystemVerilog

De chip zelf. De PCI-kant staat in `../pc/vrt_host.sv`, het bord eromheen in `../fpga1768/`.

| Bestand | Inhoud |
|---|---|
| `risc_core.sv` | de kern: vijf trappen (F, D, X1, X2, W), vertragingsslot, bypass, wachten |
| `fill_engine.sv` | alle negen vulopdrachten, 64 bits per cyclus, met wachtrij |
| `pixel_engine.sv` | toestand (`spr`, `step`), parallelle draws (8 bytes tegelijk) en de registerparen van `draw1`-`draw5` |
| `driehoek.sv` | `tri`: driehoek, lijn, span en dot; geeft één fragment per cyclus aan de kleurpijplijn |
| `kleurpijp.sv` | kleurpijplijn per pixel: deling door Q, textuur, Z, specular, YUV, mist, blending, dithering, ROP, PMask |
| `geheugen.sv` | instructiecache, datacache met storerij, textuurcache (`vrt_texcache` `[A]`), verdeler van de geheugenpoort, blok-RAM van 4 MB |
| `sdram.sv` | regeling voor 4 MB SDRAM, 64 bits breed, met twee banken en open rijen |
| `sdram_model.sv` | alleen voor de testbank: SDRAM-chips die te vroege of verboden opdrachten melden |
| `verite_chip.sv` | kern, FIFO's, engines, caches en verdeler samen |
| `crtc.sv` | beeldregisters, kleurentabel en beeldstraal, voor host en RISC; zit in `pc/vrt_host.sv`, buiten de chip |
| `vrt_delen.sv` | registerbestand, seed-ROM, f2i, ALU, FIFO |
| `tb_risc.sv` | testbank: schrijft per instructie hetzelfde logboek als `vemu --commit` |

## Testen

Nodig: Icarus Verilog (`iverilog`).

```sh
make rtl-test                                    # alle testprogramma's, 48 willekeurige programma's, 32 met vullingen, 32 met parallelle draws en 64 met `draw1`-`draw5`, 32 met `tri`, 64 voor de caches en 2 waarin een engine en de kern elkaar in het geheugen kruisen, 6 waarin textuur het doel of Z net wel of niet raakt, 6 met verticale spans, 3 met de waterdemo en 2 met transform en lighting, zonder driverbestanden
python3 tests/rtl_tests.py 5000 100              # nog 100 willekeurige programma's vanaf zaad 5000
python3 tests/rtl_tests.py vul 5000 25           # nog 25 programma's met vullingen
python3 tests/rtl_tests.py draw 5000 12          # nog 12 programma's met parallelle draws
python3 tests/rtl_tests.py kleur 5000 16         # nog 16 programma's met draw1-draw5
python3 tests/rtl_tests.py tri 5000 8            # nog 8 programma's met willekeurige driehoeken
python3 tests/rtl_tests.py cache 5000 12         # nog 12 programma's voor de caches en de storerij
python3 tools/rtl_cmp.py --elf drv/V2000GL.UC --fifo stroom.hex --traag 30    # echte microcode, 30% kans op wachten
```

Vergeleken worden, elk in volgorde: uitgevoerde instructies, registers, geheugenbytes van de kern, de Fill Engine en
de Pixel Engine (kleur en Z apart), uitvoer-FIFO en opdrachten voor de engines. Aan het eind ook de speciale registers en elke geschreven
geheugenbyte. De testbank houdt daarnaast een schaduwgeheugen bij volgens het logboek; het echte geheugen moet daar aan het eind gelijk aan zijn.

De emulator vult in één keer, dus daar is PixelBusy altijd 0. Standaard wacht de RTL daarom bij het lezen van Flag tot de engines stil
zijn (`flag_wacht` = 1). Met `--eerlijk` meldt Flag PixelBusy zoals op de chip en vervalt de vergelijking van instructies en
registers, omdat wachtlussen dan vaker rondgaan. De vul- en drawprogramma's draaien in beide standen. Op de chip hoort `flag_wacht` op 0.

Met `--geheugen 0|1|2` kiest `rtl_cmp.py` het geheugen: 0 = antwoord na één cyclus of met `--traag` later, 1 = blok-RAM, 2 = SDRAM.
`--icache` zet de instructiecache aan, ook als Flag bit 3 (ICacheOff) nog 1 is. `make rtl-test` wisselt deze standen af.

## Aansluitingen

- **Geheugenpoort (`mem_`):** 64 bits met byte-enables. `mem_req` met `mem_gnt` is aangenomen; leesgegevens komen later met `mem_rv`, in
  dezelfde volgorde, hoogstens acht tegelijk onderweg. Schrijven heeft geen antwoord. `vrt_blokram` en `vrt_sdram` passen er allebei op.
- **Verdeler (`vrt_verdeler`):** load, storerij, instructies, vooruit ophalen, engines (Pixel Engine vóór Fill Engine) [A]. Per engine-kant
  staat één aanvraag tegelijk open.
- **Kleurpijplijn:** houdt voor Z en voor het doel elk acht woorden van 8 bytes vast (`vrt_woorden`), haalt vooruit op en voegt schrijfacties
  samen. Met `m_veel` hoog mogen er meer leesacties tegelijk onderweg zijn en geeft schrijven geen antwoord. PixelBusy zakt pas als alles in het
  geheugen staat.
- **ROM (`rom_`):** alles vanaf 0xFFFE0000, apart van het geheugen.
- **`icache_toch`:** 1 = instructiecache aan, ook met ICacheOff. Na reset staat de cache uit; de Rendition-microcode zet hem zelf niet aan.
- **`mem_rust`:** er is geen geheugenactie meer onderweg.
- **Wachten op elkaar [S] 2.9-2.11:** een draw wacht in D tot de Fill Engine klaar is, een vulling tot de Pixel Engine klaar is.
- **Toestand van de Pixel Engine** staat ook op 0xFFE00800-0xFFE00FFF. Lezen wacht tot hij stil is [A].
- **Fill Engine:** kijkt zelf mee op `gw_` en `eng_`. Schrijfacties naar a0-a3 en a8-a15 gaan met de opdrachten in één wachtrij, dus de
  kern kan de volgende regel klaarzetten terwijl deze nog loopt.
- **Engines (`eng_`):** `tri`, draws, Fill Engine, `step` en `spr` komen in volgorde uit W, met hun operanden. `draw3`-`draw5` sturen
  hun paren na elkaar (`eng_beat`).
- **Schaduwregisters (`gw_`):** een engine kijkt mee met elke schrijfactie in %128-%255. In dezelfde cyclus gaat `gw_` vóór `eng_`.
- **`tri`:** schrijfacties in %128-%175 met drawctl[3:0] = 0xB gaan met de opdrachten mee in de wachtrij van de Pixel Engine. Bij de start
  neemt `driehoek.sv` een kopie, dus de kern kan de volgende driehoek al klaarzetten. Die begint meteen na de laatste pixel van de vorige.
  Alleen als de textuur volgens maskers en scissor het doel of de Z-buffer kan raken, wacht hij tot de kleurpijplijn leeg is. Voor `draw1`-`draw5`
  geldt hetzelfde.
- **`eng_ready` laag** houdt nieuwe opdrachten tegen in D; er kunnen er dan nog drie onderweg zijn, dus een engine heeft een kleine
  wachtrij nodig.
- **Van de engine terug:** `eng_cnt` (Cnt; alleen nodig na `drawp`, verder houdt de kern hem zelf bij), `eng_fifo_done` en de Pick-bits van Flag.

## Nog niet

- Textuur vooruit ophalen: `kleurpijp.sv` wacht nog per ontbrekend textuurwoord.
- `vreemd` van `verite_chip` moet hoog zijn als iemand buiten de chip in zijn geheugen schrijft; dan vervallen de vastgehouden textuurwoorden. Zie ronde 33 in `SPEC_NOTES.md`.
- `kern_rst` van `verite_chip` houdt alleen de kern en de instructiecache in reset, zodat de host eerst microcode kan laden; zie ronde 25 in `SPEC_NOTES.md`.
- HoldRISC is `run`. Met `run` laag vervangt `zet_v`/`zet_d` de instructie die klaarstaat (StateData) en voert `stap` er één uit (StepRISC). De pc loopt daarbij gewoon door en een sprong
  heeft zijn vertragingsslot. Van de andere StateData-registers is alleen de instructie en haar adres te lezen.
- Registers op 0xFFE00400-0xFFE007FF gaan via de poort `x_*` naar buiten; zonder zulke registers verbind je `x_ack` met `x_req`.
- Omzetten van ICacheOff maakt de instructiecache leeg, ook met `icache_toch`. Speedy3D rekent daarop.
