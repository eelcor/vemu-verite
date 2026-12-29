# Specificatienotities: wat komt uit de documentatie, wat is aangenomen

Bron: *V2200 Integrated 3D/2D/Video Accelerator – Technical Specifications (including RISC programming)*, Rendition 1159-001, ECN 0058, RevB 1/98 (vgamuseum.info). De V2100 is dezelfde chip op een lagere klok.

De eerste versie is gemaakt met een webtool die de PDF samenvatte. Sinds 22 december 2026 is de PDF zelf gelezen: `pdftotext -layout v2200_technical_specifications.pdf` geeft volledig leesbare tekst, met alle tabellen. Hoofdstuk 2 tot en met 5, tabel 10 en de reset zijn zo naast de code gelegd; hoofdstuk 6 (DMA), 11 (VGA) en video niet. In de code staat bij elk gedrag `[S]` (uit de specificatie) of `[A]` (aanname).

## Uit de specificatie (geïmplementeerd)

| Onderdeel | Details |
|---|---|
| Instructievormaten | 32 bit, opcode in bits 31:24. ALU `op D S2 S1`; store `op off8 S2 S1`; load `op D off8 S1`; `li`/`lui` `op D imm16`; branch `op off16 S1`; `sprii` `op imm16 S1`; jump `op addr24` |
| ALU (tabel 2.3) | 16 basisbewerkingen in vier varianten: imm8 (0x0_), register (0x1_), vector (0x2_) en vector-scalair (0x3_). Daarnaast 0x40–0x5F: addif, subif, seedsr, subfif, rotr, sl, asr, sr, slt, sltu, seq, addsl8, min, max, abs, at, sprii, spri, spr |
| Vermenigvuldigen | 64-bit product met teken, daarna `>> 0/8/16/24/31/32`, laagste 32 bits |
| f2i | IEEE-float × 2^n naar int, afronden naar −∞, verzadigen |
| Laden/opslaan (tabel 2.4) | lb/lh/lw (nul-uitgebreid), lv/lvra (paar), pre, li, lui, sb/sh/sw/sv, sy/scr/scb (verspreide bytes). Offsets geschaald met de toegangsgrootte (lv/sv/sy/scr/scb: ×8). Big-endian |
| Sprongen (tabel 2.5) | bez/bnez/bgez/blz/bgz/blez, rjmp/rjmpl, jmp/jmpl (MSB = ROM), jmprl, getpc, halt. Altijd een delay slot (niet-annulerend), behalve halt en getpc. Doel relatief aan de delay slot, ×4 |
| Step (tabel 2.6) | step/stepv 0xD0–0xDF: optelling plus het bijwerken van schaduwregisters |
| Draws en tri (tabellen 2.8–2.10) | drawp/rdrawp/drawpxy/rdrawpxy, draw1–5/rdraw1–5, tri (0xFE, vectoroptelling vóór de start). Parameterregisters a0–a31 = %128–%159, q0–q15 = %160–%175 |
| Registers (tabel 2.2) | 32 constanten (%0–%31) met waarden, %56/%57, speciale registers %32–%47, indirecte vensters %64–%127 via Seg, algemene registers %128–%255 (sp, ira, ra, fp = %252–%255) |
| FIFO's | invoer 32, uitvoer 8 (de RISC ziet hem vol bij 6, tenzij Flag bit 30). Lezen uit een lege FIFO laat de RISC wachten |
| Adresruimte | lokaal geheugen 0–0x00FFFFFF, BIOS-ROM 0xFFFE0000–0xFFFFFFFF, registers rond 0xFFE00400–0xFFE00FFC. Sequentiële pc loopt niet over de 16MB-grenzen heen |
| Reset (hoofdstuk 12) | pc = 0xFFFFFFF0 (in de ROM), HoldRISC gezet, FIFO's leeg, VGA_Mode gezet |
| Host-I/O (tabel 5.2) | FIFO-poorten 0x00/0x04/0x08/0x0C met drie byteswap-standen, FIFOInFree, FIFOOutValid, Comm, MemEndian, Intr (schrijf-1-om-te-wissen), IntrEn, Debug (SoftReset, HoldRISC, StepRISC), Status (RISCHalted, RISCHeld, Idle), StateIndex/StateData, Mode |
| Pixel Engine-registers (tabel 4) | spr 0–39 = registers, spr 48–83 = bitvelden daarvan (zie "Pixel Engine volgens hoofdstuk 4") |

## Aannames nagelopen met de PDF (22 december 2026)

**Waren fout, nu hersteld [S]:**

| Onderdeel | Was | Is |
|---|---|---|
| Load/store-offset | met teken | zonder teken, 0–255 keer de toegangsgrootte (§2.4). `vasm.py` weigert nu andere waarden |
| clip / winclip | vlaggen schuiven naar rechts; winclip in b3:b0 | nieuwe vlag in b2, oude schuiven naar links. clip = laatste 6 (b7:b2), winclip = laatste 4 (b5:b2) van hetzelfde register |
| sort | bij gelijke waarden S3 eerst; clip niet bijgewerkt | bij gelijke waarden S1, dan S2. Vier enen in clip als ⌈max⌉ − 1 < ⌈min⌉ (driehoek raakt geen beeldregel), anders vier nullen. De GL-microcode test dit (`L_TrivialReject`) |
| scale | plaats van het hoogste 1-bit | die plaats + 1; `seedsr` = seed >> (scale − S1); seed-index leesbaar in Seg b31:b19 |
| step q, stepv qu | deden niets | voeren een seed-bewerking uit op S2 |
| swfifo als vectorbron | haalde twee woorden op | één woord: even gewisseld, oneven niet |
| Flag, Comm | ruwe waarde, Comm niet aangesloten | tabel 3.2: SignalSys → RISCIntr, FIFO-bits, Status ↔ Comm b7:b4, SysStatus = Comm b3:b0 |
| riscintr | alles schrijf-1-om-te-wissen | alleen b5:b0; b21:b16 zijn enables, b31 = interrupt actief |
| Status (0x4A) | alleen Halted, Held, Idle | ook PixelIdle, FillIdle en de twee FIFO-stalls; Idle telt de stalls mee |
| Intr | volgorde gegokt | tabel 5.5. FIFOError ook bij lezen uit een lege uitvoer-FIFO; IdleIntr, RISCIntr en FIFOLowIntr (LowWaterMark, 0x49) toegevoegd |
| StateIndex/StateData | 0–255 = register, 0x100 = pc | tabel 10: 0–39 Pixel Engine, 112–133 toestand. Een register lees je door een instructie in te schrijven en index 130 (S1) te lezen; de pc zet je met een ingeschreven sprong en StepRISC |
| drawp | gelijk aan rdrawp | tekent één 32-bitblok, werkt D, XShadow en Cnt bij; rdrawp tekent alles en laat D staan; de xy-vormen zetten Cnt en XShadow terug |
| Fill Engine | cbrush en cbltf schreven niets, a1 genegeerd | cbrush8/16/32, cbltf (met chroma-key, a0 bit 7) en schrijfmasker a1 werken; regels langer dan de FIFO ook |
| SoftReset | zette alleen pc en FIFO's terug | zet ook de interne toestand terug, niet de PCI-kant (hoofdstuk 12) |
| Scissor rechts/onder = 0, PMask = 0 | "niet ingesteld" | gewoon volgens de regel: niets tekenen. Software moet spr14 en spr15 zetten |

**Bevestigd [S]:** het registernummer van sprii/spri in het S1-veld, getra/getgb, de byteswap op de FIFO-poorten, de ROP-tabel,
f2i, en de vertragingen: laden en rekenen zijn interlocked. Een speciaal register gebruiken binnen zijn hazard is verboden, dus
meteen schrijven is juist voor geldige code. getpc = adres + 8 is bevestigd met echte code.

## Aannames die blijven `[A]`

1. **Seed-ROM.** De index is 13 bits, de inhoud staat nergens. De emulator rekent 2^31 / 1,m uit op 16 bits. Meten op een echte kaart.
2. **Invoer 0 bij seedsr** geeft 0x7FFFFFFF.
3. **PMask na reset** = alles schrijven; de specificatie noemt geen beginwaarde.
4. **pc bij een instructie via StateData:** de pc loopt bij StepRISC gewoon door.
5. **FIFOInFree bij een lege FIFO:** het veld is 5 bits, maar er zijn 32 plaatsen vrij.
6. **Volle uitvoer-FIFO:** alleen een instructie die erin schrijft wacht.
7. **Q bij draw1–5:** elke pixel deelt door zijn eigen Q. Op de chip loopt Q via `step q` één pixel voor (§2.9), maar
   `vu_KaFXYZUVQ_glline` geeft geen `step q` voor de rdraw5; wat de eerste pixel dan krijgt, is onbekend.
8. **Lijn, span en dot van `tri`:** een lijn tekent op floor(x), een span op de rij floor(y). Een dot valt op xTop + 1: dat volgt
   niet uit de specificatie maar uit de microcode, zie onder.
9. **Reset en HoldRISC:** hoofdstuk 12 zegt dat de RISC na reset gaat lopen, tabel 5.7 dat Reset HoldRISC zet. De emulator volgt
   de tabel. Of de algemene registers een SoftReset overleven, staat er niet; in de emulator wel.
10. **Ondoorzichtig patroon:** BGColor vervangt bij een achtergrondpixel de kleur én de textuur; mist en blending komen daarna.
    De specificatie noemt de plaats in de pijplijn niet.
11. **Kleurpijplijn:** afronding, volgorde en bilineair filter; zie de lijst onder "Pixel Engine volgens hoofdstuk 4".

## Ontbreekt nog

- **Driehoeksengine:** vorm 5 (aaedge) geeft een trap, want het gedrag is niet beschreven. Van de Pixel Engine zijn geen ontbrekende functies uit hoofdstuk 4 meer bekend.
- **Caches** (instructiecache aan/uit, 8-byte line buffer), cycli-exacte timing, DMA (hoofdstuk 6), VGA (hoofdstuk 11), video-uitvoer en -invoer.
- **Hoe de host microcode laadt.** Dat staat niet in de specificatie. Waarschijnlijk schrijft de host via het geheugenvenster (PCI-BAR) in het lokale geheugen, zet de pc met een ingeschreven sprong (StateData) of laat de BIOS-ROM springen, en laat dan HoldRISC los. Te achterhalen met een trace van een echte driver.

## Getoetst met echte microcode (V2200-driver voor Windows NT 5)

| Bestand | Inhoud | Resultaat |
|---|---|---|
| `V20002D.UC` (35 KB) | 2D-microcode, ELF big-endian, machine 0x3d32, entry 0x1800, 395 symbolen | 100% gedecodeerd. Start op en wacht in `ReadFifo`. Opdrachttabel met 79 opdrachten uitgelezen (`tools/uc_table.py`). `Setup`, `Spr1` en `FillRectSolid` werken: `tools/uc2d_demo.py` tekent een testbeeld via de originele code |
| `V2000GL.UC` (71 KB) | OpenGL-microcode, entry 0x8000, 736 symbolen | 99,95% gedecodeerd (5 woorden in de fill-groep, nu ook bekend). Start op en wacht in `vu_ucode_module_init` |

Opdrachtformaat van de 2D-microcode: één FIFO-woord met in de lage 16 bits het opdrachtnummer en in de hoge 16 bits een parameter, gevolgd door de argumenten. Voorbeelden: `0x20 Setup` = (breedte<<16 | hoogte), (pixelshift<<20 | DstFmt), en valt door in `SetScreenInfo` (basis, ?, stride). `0x02 Spr1` met parameter = Pixel Engine-register, gevolgd door de waarde. `0x01 FillRectSolid` = (x<<16 | y), (breedte<<16 | hoogte).

## Volgende stappen

1. **Aannames meten op een echte kaart:** kleine testprogramma's per `[A]` (seed-ROM, afronding, volgorde in de pijplijn).
2. **Echte microcode disassembleren** met `vemu --hist` en `--dis`, uit drivers of games die je zelf bezit. Laat zien welke opcodes echt gebruikt worden en hoeveel er nog onbekend zijn.
3. **Vergelijken met een echte V2100** (Diamond Stealth II S220): dezelfde microcode op kaart en emulator draaien en registers via StateData vergelijken. Zo los je de aannames op, te beginnen met seedsr en de vertragingen.
4. **Pixel-engine in C**, getoetst tegen schermafbeeldingen van de echte kaart. Daarna pas RTL.

## 2D-engine, ronde 2: ScreenBlt, DrawGlyphs, ROP's (afgeleid uit V20002D.UC)

- **Step-schaduwregisters** worden nu per veld bijgehouden (`pe_x`, `pe_y`, `pe_u`, `pe_v`, `pe_cnt`, `pe_xdir`):
  `step x/y` (D0) even = X + XDir (teken van S1), oneven = Y; `step r/v` (D2) oneven = V; `step u` (D3) oneven = U;
  `stepv cnt` (DF) = Cnt (hoge 16 bits). De vectorvarianten (D8–DC) zetten beide helften. [A] voor de minder gebruikte varianten.
- **Bronkopie**: als SrcFunc (SrcMode bits 6:4) = 1 leest de Pixel Engine de bron op SrcBase + V·srcstride + U·bpp,
  in dezelfde X-richting als het doel. `rdrawp` haalt U uit het oneven S2-register. ScreenBlt van de microcode
  regelt zelf de overlaprichting (rechts-naar-links en onder-naar-boven); de emulator volgt XDir. [A]
- **ROP**: DstMode bits 3:0 (ALUMode) is een waarheidstabel f(S,D) met bit (S·2 + D). FillRectSolidRop krijgt de
  Windows R2-code min 1 als parameter (R2_COPYPEN 13 → 12 = kopiëren, R2_XORPEN 7 → 6 = XOR). Dat past bij de
  speciale gevallen in FR_RopTable (zwart 0, wit 15, inverteren 5). [S, bevestigd door tabel 4.4]
- **Fill Engine**: a0 = bytes per pixel (1/2/4), niet het DstFmt-nummer. `mblt` = transparante mono-blit uit a8–a15
  (MSB eerst, beginbit a3), `mbrush` uit a8 (32 bits), `mbltf`/`mbltfo` lezen de bits uit de FIFO (mbltfo vult
  0-bits met a8 als achtergrond [S]). `cbltf` schrijft kleurpixels uit de FIFO.
- **DrawGlyphs** (opdracht 35): parameter = aantal opake rechthoeken (elk kleur + rechthoek), daarna clip
  (t<<16|l), (o<<16|r), dan een vlag (≠0 → tekstkleur volgt), per teken (b<<16|h), (x<<16|y) en de bitmap.
  Tekens ≤ 8 px breed: 4 rijen per FIFO-woord; ≤ 16 px: 2 rijen; breder: `mbltf` per rij. Een kopwoord 0 sluit af.
  De bytes in een woord staan in x86-volgorde; de microcode draait ze met `rotr`.
- **SetScreenInfo**: tweede woord = regelbreedte in bytes (rijsprong voor de Fill Engine en y·stride).

Demo: `tools/uc2d_demo.py` (1500 opdrachtwoorden, 24 093 instructies, 428 274 pixels) → docs/demo2d.png:
vlag via FillRectSolid, kopie via ScreenBlt, overlappende verschuiving, XOR via FillRectSolidRop, tekst via DrawGlyphs.

## Pixel Engine volgens hoofdstuk 4 (ronde 3: Z-buffer, mist, blending, dithering)

Gelezen uit de PDF [S] en waar mogelijk gekruist met V2000GL.UC.

**Weerlegde aannames** (code en demo's zijn aangepast):

| Was | Is |
|---|---|
| Stride-veld = 1 << (veld + 6) | Tabel 4.3a. Veld 0: 0, 256, 512, 1024, 4, 256+512, 512+64, 1024+128. Veld 1: 0, 16, 32, 64, 128, 1024, 2048, 4096 |
| spr58 = textuurbasis, spr57/56 = breedte/hoogte | spr 48–83 zijn bitvelden: 58 = SrcStride, 56 = UMask, 57 = VMask (maat − 1). De basis is spr0 (SrcBase) |
| p = 8 is mist, a4–a7 bij "gouraud" | a5 = A, a8/a10/a11 = specular, a9 = mist; drawctl bit 8 RGB, 9 A, 10 specular, 11 mist |
| Kleur is subpixelgecorrigeerd | Alleen Z, Q, U en V; kleur stapt in hele rijen en pixels |
| FGColor is altijd 8888 | Per pixel (tri) wel; bij parallelle draws bevat het herhaalde pixels |
| Registers op 0xFFE00800 per 4 bytes | Per 8 bytes (tabel 10); zo leest `vu_fifo_spd3d_exit` ze ook |

Kruiscontrole: `vu_fifo_context_init` zet DstMode op 0x0050067C = kopiëren, Blend1/Blend0, dithering, DstColorNoPad.
`set_yuv2rgb` en `set_ditheren` verschuiven hun waarde precies van het DstMode-bit naar het bijbehorende SrcMode-/NoPad-bit.

**Z-buffer**
- ZBase = spr16, ZStride = Stride bits 22:16 (spr60), ZBufMode = DstMode bits 14:12 (spr67), ZBufWrMode = bit 16 (spr68).
- Test: 0 altijd, 1 nieuw < oud, 2 =, 3 ≤, 4 >, 5 ≠, 6 ≥, 7 nooit. Schrijven alleen als de test slaagt.
- Z in de engine is 21.11 (`f2i ..., #11`); in het geheugen 16 bits, Z bits 26:11 (tabel 10).
- ZScissorEn (SrcMode bit 12): pixels met Z & 0xF8000000 ≠ 0 vervallen, ook zonder Z-buffer.
- Een niet-itererende Z houdt de waarde uit het schaduwregister (a2, `step z`). Dat geldt ook voor R, G, B, A, mist, U en V.

**Kleur**: textuur (565, 1555, 4444, 332, 8888, intensiteit, alfa, 4-bit index via spr32–39) met vervangen, decal of
moduleren; mist f·(S − F) + F; blendfactoren uit tabel 4.4; dithermatrix uit tabel 4.8.

**Aannames `[A]`** in de pijplijn:
- volgorde alfatest → Z → specular → mist → blending → dithering → ROP → PMask;
- afronding van vermenigvuldigingen (dichtstbijzijnde /255), factor 15 (AddSigned) = S + D − 128;
- BlendSrcAlphaSat als in OpenGL (min(As, 1 − Ad), alfa 1);
- bilineair filter: 8 fractiebits, geen verschuiving van een halve texel (past bij DDScale: die trekt zelf 0,5 van U en V af als SrcFilter aan staat); linker 4-bit texel in de hoge nibble.

**Opdrachten van V2000GL.UC**: 13 = vlak wissen (basis, regelsprong, breedte in bytes, hoogte, kleur), 16 lijn, 24 driehoek,
26 strip (vervolg 48), 27 waaier (vervolg 49). Formaten: 1–6 = XY, KXY, KaXY, FXY, KFXY, KaFXY; 7–12 idem met Z;
13–18 XYUVQ-reeks; 19–24 XYZUVQ-reeks; vanaf 26 dezelfde reeks met één hoekpunt per keer (voor strips en waaiers).
Volgorde: K = r, g, b; Ka = r, a, g, b; daarna mist, x, y, z.

Demo: `tools/ucgl_demo.py` (218 woorden, 11 driehoeken) → docs/demogl.png. Na het nalopen van de aannames verschilt het
beeld op 6742 pixels van het vorige, meestal één ditherstap. Oorzaak: de sorteervolgorde bij gelijke hoogte en de nauwkeuriger
seed. Met die twee teruggezet is het beeld pixelgelijk.

## Lijnen, strips, waaiers en punten (ronde 4)

**draw1–5 / rdraw1–5** [S] §2.9, tabel 2.9a–c:
- DrawCtl: pair1 = b3:b0, pair2 = b8:b4, pair3 = b12:b9, pair4 = b15:b13; het vijfde paar is altijd G, B.
- Cnt heeft een teken; bij Cnt ≤ 0 gebeurt niets. `draw` past D aan, `rdraw` niet.
- Bij een oneven pair1 staat Q in het register en komt de coördinaat uit XShadow, die per pixel XDir opschuift. Bij pair1 = 15
  is die coördinaat Y. Bevestigd door `vu_KaFXYZUVQ_glline`: die zet voor Y-dominante lijnen `step x` met y en dy.
- Kruiscontrole: de registerindeling van de `vu_pe_*`-hoekpuntlezers past precies op de paren (0x0192: X Y | Z R | G B;
  0x0F22: X Y | Z – | R A | G B; 0x0982: X Y | R – | Z F | G B).

**Vormen van `tri`** [S] tabel 2.10e/f, q0: b0 aflopend, b3:b1 vorm, b5 swapxy (OF met drawctl b12). Bij swapxy staat de
hoofdrichting in de Y-registers en wordt alleen de pixel gespiegeld; zo gebruikt `vu_*_aaline` het voor X-dominante lijnen.

**Dot op xTop + 1** `[A]`: `vu_fifo_dot` zet xTop = floor(x − 0,5) maar yTop = floor(y + 0,5). `vu_fifo_point` met grootte 1 tekent
op (floor(x + 0,5), floor(y + 0,5)). Beide vallen alleen samen als de engine er in x één bij optelt.

**Primitieven in V2000GL.UC**

| Opdracht | Gegevens | Tekent met |
|---|---|---|
| 16 lijn | 2 hoekpunten; alleen formaat 7, 8, 9, 11, 12, 24 | rdraw2–5 |
| 17 polylijn | aantal lijnstukken, dan aantal + 1 hoekpunten | rdraw2–5 |
| 20 gladde lijn, 56 polylijn | als 16 en 17 | `tri` van 1 pixel met alfa; vraagt blending |
| 26 strip, 27 waaier | 3 hoekpunten; daarna per hoekpunt opdracht 48 of 49 | `tri` |
| 52 lijnstrip | 2 hoekpunten; daarna per hoekpunt opdracht 53 | rdraw2–5 |
| 57 dot, 58 dotlijst | hoekpunt; bij 58 eerst het aantal | `tri`, vorm dot |
| 59 punt, 60 puntlijst | eerst de grootte (float) | `tri` als vierkant |

Demo: `tools/ucgl_demo.py … --vormen` (3460 woorden, 116 draws, 4374 keer `tri`) → docs/demogl_vormen.png.

## Patronen (ronde 5)

[S] §4.7, tabel 4 en 4.7:
- Pat (spr 8) of IPat (spr 10, woord vanaf een willekeurig byteadres) laadt 32 bits en zet PatOffset (spr 13) op 0. Bit 31 is links.
- PatMode (spr 12): b4:b0 lengte - 1, b16 aan, b17 ondoorzichtig (achtergrondpixels krijgen BGColor, spr 20).
- PatOffset schuift per pixel op, ook als de scissor de pixel weggooit, en springt na de lengte naar 0. Hij loopt door tussen draws.
- Geldt voor parallelle draws, draw1-5 en `tri`. BGColor is uitgelijnd als FGColor: parallel herhaald over 32 bits, anders 8888.
- Van rechts naar links met parallelle draws is op de chip niet toegestaan; de emulator telt daar gewoon door.
- `tri` tekent elke rij vanaf de lange rand. Bij "naar links" telt het patroon dus van rechts af.

**Patronen in V20002D.UC**

| Opdracht | Patroon |
|---|---|
| 0x04 LoadMonoBrush, 0x03 MonoPatBlt, 0x10 ScanlineMonoBrush | penseel van 8x8, lengte 8, IPat per rij, PatOffset = (x - oorsprong) & 7 |
| 0x15 PolylinePattern (parameter = aantal **punten**) | lengte 24; stijl 1 FF81FF, 2 E38E38, 3 FF81C0, 4 FF8E38 |
| 0x16 MonoSourceBlt | bitmapwoorden rechtstreeks in Pat: tot 32 breed één `tri` per rij, breder `rdrawp` per 32 pixels |

Demo: `tools/uc2d_demo.py ... --patronen` (2310 woorden, 0 niet-geïmplementeerd) → docs/demo2d_patronen.png.

## ChromaKey en schalen (ronde 6)

[S] §4.14, tabel 4.1 en 4.14:
- match = ((texel & ChromaMask) == (ChromaColor & ChromaMask)), op de ruwe brondata; 8 en 16 bpp herhaald over 32 bits.
  ChromaKey = SrcMode b11, ChromaColor = spr 23, ChromaMask = spr 26. Niet bij 4-bit texturen.
- Parallel: een pixel die past wordt niet geschreven.
- Per pixel en bij `tri`: de texel wordt (0, 0, 0, 0), of (0, 128, 16, 128) met ChromaBlackYUV (b14). Pas met TranspReject
  (DstMode b25, alfa <= spr 29) blijft het doel staan. DDScaleCk zet spr 29 op 0x80; de host moet b25 zelf meegeven.
- Bilineair wordt elke texel eerst op de sleutel getoetst en dan gemengd [A]. Daardoor krijgt een rand een donker zoompje.

**Opdrachten in V20002D.UC**

| Opdracht | Werking |
|---|---|
| 0x07 ColorSourceBlt | per rij naar een lijnbuffer, dan `rdrawp`; de tak met `cbltf` (CSrcBlt_FillEngine) heeft geen verwijzing, dus is dode code |
| 0x17 StretchBlt | één `tri` als rechthoek met dU/dx en dV/dy uit `seedsr`; UClamp en VClamp aan. Bij clippen aan links of boven begint U, V toch op 0 |
| 0x25 DDBlt, 0x2D DDBltCk | `rdrawp`, ook bij overlap |
| 0x27 DDScale, 0x2E DDScaleCk | `rdraw1` met (X, U) per rij. SrcMask klemt alleen rechts en onder goed als de bron op 0 begint |

Demo: `tools/uc2d_demo.py ... --schalen` (2583 woorden, 0 niet-geïmplementeerd) → docs/demo2d_schalen.png.

## YUV en BGR (ronde 7)

[S] §4.15, tabel 4.1 en 4.4:
- YUV2RGB (DstMode b18): Cr = r, Y = g, Cb = b; YUVBlack = groen van FogColor, YUVContrast = spr 24 (41 na reset). Gebruikt de
  mengrekenaar, dus mist en blending doen dan niet mee; dithering wel.
- SrcFmt 0xD (4:2:2): woord Y0 Cr Y1 Cb; even U = Y0, oneven U = Y1; Cr en Cb gelden voor beide pixels. Met SrcBGR: Y0 Cb Y1 Cr.
- SrcBGR en DstBGR: rood in de laagste bits. DstColor (spr 22) wordt niet omgewisseld. Parallel kopiëren blijft ruw.

`[A]`:
- uitkomst van YUV2RGB begrensd op 0..255 (volgt niet uit de formule, wel nodig);
- 332 met BGR = bb ggg rrr; 4-bit texturen: SrcBGR geldt voor de paletkleur; intensiteit en alfa veranderen niet;
- ChromaKey bij 4:2:2 vergelijkt met de eigen Y van de pixel op beide Y-plaatsen (het masker in tabel 4.14 heeft daar twee keer MY);
- bij bilineair filteren wordt Cr/Cb tussen texels gemengd zoals elke andere kleur.

`DDYUV2RGB` in V20002D.UC is `DDScale` met YUVContrast 96 en FogColor (128, 24, 128): meer contrast dan de MPEG-stand
(41 en 16). Het beeld is dus met opzet feller dan een standaardomrekening.

Demo: `tools/uc2d_demo.py ... --video` (25374 woorden, 0 niet-geïmplementeerd) → docs/demo2d_video.png.

## Laatste stukken Pixel Engine en MPEG (ronde 8)

- **PMask** [S] §4.6 geldt nu ook bij parallelle draws. PickHit wordt gezet vóór PMask [S] §4.13. PickValid volgt b16 van `spr Pick`.
- **Schaduwregisters van `tri`** [S] §2.10: de driehoeksengine heeft eigen kopieën van a0-a31 en q0-q15, die alleen meelopen als
  drawctl[3:0] = 0xB. Eerst las de emulator de gewone registers. Twee eigen tests zetten drawctl te laat of niet; die zijn hersteld.
- **Mono** (drawctl b14) [S]: schrijven naar R, G of B (ook de hellingen) gaat naar alle drie. `[A]` R2, G2, B2 vormen een eigen drietal.
- `spr FGColor` zet ook de beginwaarden A, R, G, B van `tri` [S] §2.10. `[A]` dat geldt altijd, ook met de schaduwregisters uit.

**4:2:0 in V20002D.UC**
- Indeling: Y-vlak (pitch x hoogte), daaronder Cr links en Cb rechts (halve pitch), elk op halve breedte en hoogte.
- `MPEGMotion420` tekent met `tri`: bilineair met een fractie van 0,5 is het halve-pixelfilter. Voor twee bronnen worden de rijen om
  en om in een hulpbuffer gezet en dan verticaal gemiddeld. Het restbeeld staat met 128 opgeteld in het doel; DstMode 0xF7C + b19
  (Blend1, AddSignedDst) telt het op. Dat past bij onze aanname AddSigned = S + D - 128.
- `Blt420` bouwt per rij een 4:2:2-buffer en tekent die met `rdraw1`, YUV2RGB en dithering. Het klemt de bron niet: bij vergroten leest
  het bilineaire filter aan de rechter- en onderrand net buiten het beeld.
- **Nagerekend per byte:** alle vlakken kloppen, behalve dat een oneven som bij middelen naar beneden wordt afgerond (verschil 1).
  De MPEG-norm rondt naar boven af. `[A]` hoe het bilineaire filter van de chip afrondt; meten op een echte kaart.

Demo: `tools/uc2d_demo.py ... --mpeg` (18961 woorden, 900 keer `tri`, 0 niet-geïmplementeerd) → docs/demo2d_mpeg.png.

## Eigen microcode: snelle inlaadroute (ronde 9)

`microcode/snelblt.s` vervangt de kopieerlus van ColorSourceBlt (0x07) en DDColorSourceBlt (0x4E) door `cbltf`: de Fill Engine haalt
de pixels zelf uit de FIFO. `tools/uc_patch.py` zet de routine in een lokale kopie van V20002D.UC (alleen na controle van de SHA-256).

- **Plaats:** twee sprongen (0x1DAC, 0x1DC4), de ongebruikte ruimte vanaf 0x4ED8 en de nooit bereikte cbltf-route vanaf 0x1DCC.
- **Snel alleen als** DstMode = 0xC, SrcMode = 0x10, PMask = alles, PatMode = uit, de rechthoek binnen de scissor en het vlak van 2048
  ligt, 1 ≤ b ≤ 1984, h ≥ 1 en het aantal woorden per rij precies past. Anders gaat het werk naar de originele route (0x1EB4).
  De toestand wordt teruggelezen via 0xFFE00800 [S] tabel 10, na wachten op PixelBusy = 0.
- **Eindtoestand** gelijk aan het origineel, ook a0, a1 en a3: MonoPatBlt zet a1 niet zelf en erft die van een eerdere opdracht.
- `[A]` `cbltf` gooit de rest van het laatste woord van een rij weg en begint elke rij op een nieuw woord.
- `[A]` **`step` 0xD2 met S2 even en S1 oneven is `step v`.** De specificatie beschrijft dat niet. ColorSourceBlt zet zo V op nul
  (0x1EC0, de enige plek in beide microcodes). Als `step r` gelezen, zoals de emulator eerst deed, tekent elk plaatje na een ScreenBlt
  uit de verkeerde rij. Gevonden met de vergelijkingstest hieronder.
- **Onbekend:** waarom Rendition de cbltf-route heeft uitgezet. Een fout in de chip is niet uit te sluiten; meten op een echte kaart.

Vergeleken met het origineel: vijf demoscènes en willekeurige opdrachtreeksen (8, 16 en 32 bits, scissor, ROP, PMask, patroon,
chroma-key) geven byte voor byte hetzelfde beeld. Instructies: videoscène 147442 → 24988, schalen 30984 → 24874. Een plaatje van
een paar woorden kost juist meer instructies: de controles en de start kosten er samen ruim honderd. Het zijn instructies, geen gemeten tijd.

## Eigen microcode: gladde lijnen (ronde 10)

`microcode/snellijn.s` vervangt de binnenlus van de zes `vu_*_aaline`-routines (opdracht 20 en polylijn 56) in V2000GL.UC.

- **Origineel:** per stap twee buurpixels met alfa (255-f)·A en f·A, elk met een eigen `tri` van één pixel.
- **Nieuw:** één `tri` van twee pixels, alfa itereert (drawctl 0x020B) met dA/dx = f·A - (255-f)·A. Kleur en alfa krijgen geen
  subpixelcorrectie [S] §2.10, dus beide pixels krijgen exact de oude waarden. Bij X-dominant regelt swapxy de draaiing.
- **Volgorde:** het rekenwerk zonder schaduwregisters staat direct na `tri` en loopt door terwijl de driehoeksengine tekent.
- **Plaats:** twee woorden aan het begin van elke oude lus; de nieuwe lussen staan in vrije ruimte vanaf 0x12280.
- Begin- en eindpixels, en de voorbereiding, zijn nog de originele code.
- Opvallend in het origineel: A verloopt niet langs de lijn. De lus telt dA op bij s0[5], maar rekent met een kopie. Dat is zo gelaten.

Per lijn (KaXYZ, 32 richtingen). Cycli zijn een **schatting**: 1 per instructie, `tri` = 4 + rijen + pixels, en schrijven naar een
schaduwregister wacht op de driehoeksengine [S] §2.10. Wachten op geheugen, caches en andere vertragingen zit er niet in.

| Lengte (pixels) | Instructies | Cycli (schatting) |
|---|---|---|
| 2 | 173 → 179 | 193 → 191 |
| 8 | 280 → 265 | 354 → 283 |
| 20 | 495 → 437 | 676 → 466 |
| 70 | 1395 → 1157 | 2026 → 1231 |
| 200 | 3740 → 3033 | 5544 → 3224 |

Vergeleken met het origineel: de vormenscène en willekeurige lijnen in alle zes varianten (blending, Z, mist, textuur, patroon, scissor,
PMask) geven byte voor byte hetzelfde beeld en dezelfde Z-buffer.

## Driehoeken in snellere volgorde (ronde 11)

`tools/uc_plan.py` zet de voorbereiding van driehoeken (24 blokken, één per hoekpuntformaat) in een andere volgorde. Er komt geen
instructie bij en er verandert er geen: alleen de lege instructies (wachtplekken) worden gevuld met werk dat toch moest gebeuren.
`tools/uc_patch.py` doet dit automatisch bij V2000GL.UC, samen met de gladde lijnen.

- **Wachtregels [S] 2.2-2.4:** vermenigvuldigen 1, vectorvermenigvuldigen 0 (even) en 1 (oneven), `seedsr` 2, overige ALU 0.
- **Vaste volgorde:** `drawctl`, `spr`, schaduwregisters, `tri`. `seedsr` blijft onderling op volgorde. De eerste instructie blijft
  staan, want die ligt in het vertragingsslot van de sprong ervoor.
- **Vensters:** s0-s2 wijzen na `sort` naar %176, %192 of %208. Welke is vooraf niet bekend, dus telt elk venster als alle drie.
- **Engine bezet:** het deel dat op de driehoeksengine moet wachten wordt nooit langer dan in het origineel.
- XYZUVQ en KXYZUVQ waren door Rendition al met de hand gepland; daar valt 1 cyclus te winnen.
- De originele code gebruikt op enkele plaatsen een resultaat direct na de vermenigvuldiging. De chip wacht daar dus zelf op [A];
  de planner rekent er niet op.

Per hele driehoek, van FIFO tot `tri`. Cycli zijn een **schatting** (zelfde rekenmodel als ronde 10, zonder geheugen en caches):

| Formaat | Instructies | Cycli, ±11 pixels | Cycli, ±83 pixels | Cycli, ±812 pixels |
|---|---|---|---|---|
| KXY | 99 → 90 | 99 → 90 | 121 → 121 | 880 → 879 |
| KXYZ | 110 → 100 | 110 → 100 | 125 → 124 | 883 → 883 |
| KXYZUVQ | 133 → 133 | 134 → 133 | 136 → 135 | 885 → 885 |
| KaXYZUVQ | 165 → 152 | 165 → 152 | 167 → 154 | 895 → 895 |
| KaFXYZUVQ | 176 → 162 | 176 → 162 | 178 → 164 | 898 → 898 |

De winst is dus hooguit zo'n 9%, en alleen als de RISC-kern de rem is: bij grote driehoeken bepaalt de driehoeksengine het tempo.

Vergeleken met het origineel: beide GL-scènes en willekeurige driehoeken, strips en waaiers in alle 24 formaten geven byte voor byte
hetzelfde beeld en dezelfde Z-buffer.

## RTL van de RISC-kern (ronde 12)

`rtl/risc_core.sv`: vijf trappen zoals in [S] 2.12. Sprongen worden in D beslist; er is één vertragingsslot en niets wordt ten onrechte
uitgevoerd. Wachttijden volgens [S] 2.3 en 2.4: ALU 0, vermenigvuldigen en laden 1, `seedsr` 2.

Keuzes die niet uit de specificatie volgen:

- [A] Speciale registers (Seg, Flag, Clip, Seed, Scale, RISCIntr) wachten zelf. De chip laat dat aan de programmeur over ("hazard"), dus
  geldige code merkt geen verschil.
- [A] Een woord ophalen (%32/%33) en kijken (%40/%41) in dezelfde instructie: de RTL laat beide het eerste woord zien, de emulator bij kijken
  het volgende. De specificatie zegt er niets over en de microcode doet het niet.
- [A] `draw2`-`draw5` met een doel dat de bron half overlapt: de RTL leest per paar, de emulator alles vooraf. Komt in de microcode niet voor.
- [A] Adressen worden afgerond op de grootte van de toegang; de specificatie eist uitlijning.
- Vectorvermenigvuldigen start in één cyclus (chip: twee). Het resultaat is even snel klaar.
- De RISC rekent door terwijl de Fill Engine woorden uit de FIFO haalt, tot hij zelf de FIFO of Flag nodig heeft. De emulator wacht meteen.

Hersteld in de emulator, gevonden door de vergelijking:

- `sv` met swfifo als bron haalt één woord op, niet twee [S] 3.1.
- `clip` heeft geen doelregister [S] 2.3a. De emulator wachtte op de uitvoer-FIFO als dat ongebruikte veld toevallig 33 was.

Vergelijking: alle testprogramma's, de zeven demoscènes met de originele 2D- en OpenGL-microcode (ruim 420.000 instructies) en honderden
willekeurige programma's geven per instructie dezelfde uitkomst, ook met willekeurige wachttijden op geheugen, FIFO en engines. Met geheugen
zonder wachttijd en engines die altijd klaarstaan haalt de microcode 1,00 tot 1,01 cyclus per instructie. Tien wachtregels en de
drie bypasses zijn een voor een uitgezet; de test merkte dat steeds. Niet zo beproefd: wachten op Timer en op Cnt.
Dat laatste kan pas echt met de Pixel Engine in RTL; `eng_ready` en `eng_idle` zijn in ronde 13 getoetst.

Proefsynthese met Yosys voor de Cyclone V (Arria 10 kent Yosys niet): ongeveer 5.400 ALUT's, 1.200 flipflops, 256 MLAB-cellen, 16 M10K en
8 vermenigvuldigers, zonder combinatorische lussen. Over de haalbare kloksnelheid zegt dit niets.

## RTL van de Fill Engine (ronde 13)

`rtl/fill_engine.sv` voert alle negen opdrachten van [S] tabel 2.11a uit, met 64 bits per cyclus. `rtl/verite_chip.sv` verbindt hem met de
kern, de FIFO's en één gedeelde geheugenpoort.

- [S] De RISC rekent door tijdens een vulling. PixelBusy (Flag bit 1) staat aan tot de laatste byte in het geheugen staat. De 2D- en
  GL-microcode wachten daar zelf op.
- [S] Lengte is ten hoogste 1984 pixels. [A] Langer wordt afgekapt op 4096, gelijk aan de emulator.
- [S] Schrijfmasker a1 werkt per bit (SGRAM). Is een byte deels vrijgegeven, dan leest de RTL het woord eerst. De SDRAM-betekenis (één bit
  per byte) zit er niet in.
- [S] Het startadres is uitgelijnd op de pixelgrootte. [A] De RTL negeert de lagere bits; de emulator schrijft dan scheef.
- [A] Ligt het doelregister van een vulling onder a0-a3 of a8-a15, dan geldt de nieuwe waarde pas voor de volgende vulling.
- [A] Lengte 0 met een offset haalt bij mbltf, mbltfo en cbltf toch één woord uit de FIFO, gelijk aan de emulator.
- [A] De kern gaat voor op de geheugenpoort. De echte volgorde is onbekend; juiste microcode wacht op PixelBusy en merkt niets.
- Hersteld in de emulator: `pre` (0x73) heeft geen doelregister [S]; hij wachtte op de uitvoer-FIFO als dat veld toevallig 33 was.
- De wachtrij (16 plaatsen) vervangt de wachtregels voor a8 en voor een tweede vulling uit [S] 2.11: de kern wacht pas als hij vol is.
- cbltf haalt één FIFO-woord per cyclus op en schrijft in een aparte cyclus: ongeveer drie cycli per 8 bytes.

Vergelijking: de zeven demoscènes geven byte voor byte dezelfde vullingen en dezelfde eindstand van het geheugen, en willekeurige
programma's met alle opdrachten, diepten, uitlijningen en maskers ook. Er zijn 23 fouten bewust ingebouwd; de test merkte er 22. De laatste
(een open schrijfactie niet meetellen in PixelBusy) kan met één geheugenpoort op volgorde geen verschil geven.

Proefsynthese van alleen de Fill Engine voor de Cyclone V: ongeveer 1.700 ALUT's, 800 flipflops en 3 M10K.

## RTL van de Pixel Engine, eerste deel (ronde 14)

`rtl/pixel_engine.sv` houdt de toestand bij (`spr`, `step`, 0xFFE00800) en voert de vier parallelle draws uit: `drawp`, `rdrawp`, `drawpxy` en
`rdrawpxy`. Hij werkt met stukken van hoogstens 8 bytes. `draw1`-`draw5` (zie ronde 15) en `tri` gingen in deze ronde nog naar buiten; de testbank zet daar de pixels
en de toestand uit de emulator neer.

- [S] 2.9-2.11: een draw wacht tot de Fill Engine klaar is, een vulling tot de Pixel Engine klaar is. De kern regelt dat in D.
- [S] PixelBusy is nu echt: aan zolang een van beide engines werkt of een opdracht onderweg is.
- [A] Overlappen bron en doel op één regel, dan klopt het beeld alleen in de juiste richting. De RTL leest 8 bytes tegelijk, de emulator één
  pixel. ScreenBlt van de microcode kiest zelf de juiste richting.
- [S] Een patroon is minstens 8 bytes breed en wordt van links naar rechts getekend. Daarbuiten wijken RTL en emulator van elkaar af.
- [A] Lezen op 0xFFE00800 wacht tot de Pixel Engine stil is; schrijven gaat op volgorde mee in zijn wachtrij.
- [A] DstRdDisable telt niet bij parallelle draws, gelijk aan de emulator.
- [A] Volgorde op de geheugenpoort: kern, Pixel Engine, Fill Engine.

Vergelijking: de vijf 2D-scènes en de twee GL-scènes geven dezelfde bytes in dezelfde volgorde en dezelfde eindstand, ook in de eerlijk-stand, met
de versnelde microcode en met een trage bus (30%, afgekapt op 40.000 instructies). Van 34 bewust ingebouwde fouten merken de
drawprogramma's er 33. De laatste (een wachtende schrijfactie niet meetellen in PixelBusy) kan met deze geheugenpoort geen verschil geven.
De zeldzaamste (lezen vóór een wachtende schrijfactie) valt alleen op bij een zeer trage bus, in 1 van 10 programma's.

Proefsynthese van alleen dit deel voor de Cyclone V: ongeveer 4.400 ALUT's, 2.200 flipflops, 75 MLAB-cellen en 1 vermenigvuldiger.

## RTL van de kleurpijplijn (ronde 15)

`rtl/kleurpijp.sv` tekent de pixels van `draw1`-`draw5` en `rdraw1`-`rdraw5`, in dezelfde volgorde als `pe_pixel()` in de emulator.
`rtl/pixel_engine.sv` werkt per cyclus één registerpaar bij en geeft daarna de pixel door als fragment. Alleen `tri` gaat nog naar buiten.

- Textuur: alle formaten uit tabel 4.1, palet, 4:2:2, punt of bilineair, herhalen of begrenzen, chroma-key. Vier woorden van 8 bytes blijven
  bewaard tot de volgende draw.
- Voorste helft (scissor, deling, textuur) en achterste helft (Z tot schrijven) werken tegelijk, met een rij van acht pixels ertussen.
- [A] Leest een draw zijn eigen doel als textuur, dan ziet hij de laatste pixels nog niet; de emulator wel.
- De deling door Q is nu ook in de emulator van `draw1`-`draw5` exact: gehele getallen, naar beneden afgerond, begrensd op 32 bits. [A] Q = 0
  telt als 1. De demobeelden veranderen daar niet door. `tri` volgde in ronde 18.
- De deling kostte hier 57 cycli per pixel; sinds ronde 18 gaat er één pixel per cyclus door.
- `drawctl` gaat met de draw mee de wachtrij in, zodat de microcode hem meteen erna mag wijzigen.

Vergelijking: de vijf 2D-scènes komen nu helemaal uit de RTL (ook schalen, video en MPEG) en geven dezelfde bytes in dezelfde volgorde. In
de twee GL-scènes komen alleen de driehoeken nog uit de emulator. Willekeurige programma's zetten alle modi door elkaar. Van 81 ingebouwde
fouten merken ze er 78; de andere drie geven aantoonbaar geen verschil.

Proefsynthese voor de Cyclone V: kleurpijplijn ongeveer 4.800 ALUT's, 1.600 flipflops en 31 vermenigvuldigers; de hele Pixel Engine ongeveer
10.400 ALUT's, 4.100 flipflops, 4 M10K en 32 vermenigvuldigers.

## Waterdemo: rekenen per pixel (ronde 16)

`microcode/water.s` laat de RISC per waterpixel uitrekenen welke plek van de lucht erin spiegelt. Twee golfkaarten schuiven langs elkaar;
hun hellingen verschuiven U en V en bepalen de mist (hoeveel spiegeling, hoeveel waterkleur). De textuur is het bovenste deel van het beeld
dat net getekend is. `tools/water_demo.py` maakt lucht, golven en rijtabel; er is geen bestand van derden bij nodig.

- Eén losse `draw2` per pixel: 13 instructies, met de lus erbij 13,75. De blokstand rekent één keer per 2 of 4 pixels en gebruikt `rdraw2`.
- 320x240, onderste helft water, in de RTL bij aangenomen 60 MHz en geheugen zonder wachttijd: 943.794 cycli per beeld (63,6 per seconde);
  één berekening per 2 pixels 580.446 cycli (103,4 per seconde).
- **Schatting** voor de chip met de tijden uit §2.3-2.9 (vectorvermenigvuldigen 2 cycli, `draw` 3): 19 cycli per pixel, ongeveer 80 beelden per
  seconde bij 60 MHz. Wachten op geheugen en caches zit daar niet in, dus de echte snelheid ligt lager.
- De RTL-kern wachtte bij een losse `draw` tot de Pixel Engine stil was, omdat hij Cnt moest weten. Hij houdt Cnt nu zelf bij: 1.082.023 → 943.794
  cycli. De Pixel Engine laat zijn pijplijn tussen twee losse draws nog leeglopen, want de volgende kan lezen wat de vorige schreef.
- De tests vergelijken elke pixel met een berekening buiten de microcode om, met willekeurige golven, lucht en rijtabel.

## Transform en lighting op de kaart (ronde 17)

`microcode/tnl.s` laat de RISC al het hoekpuntwerk doen: matrix, perspectief, één gericht licht met omgevingslicht en glans, achterkanten
weglaten en de driehoek voorbereiden voor `tri` (Z en gouraud). `tools/tnl_demo.py` maakt de modellen en rekent alleen matrix en licht uit.

- 1/w: `seedsr` plus één Newton-stap, 20 cijfers achter de komma. Hoekpunten vallen op 1/16 pixel. Zo is dy nul of minstens 1/16 en blijft de
  verschuiving van `seedsr` binnen het toegestane bereik; de breedte wordt daarom op minstens 1/64 gehouden.
- Licht staat in de assen van het model, zodat de normalen niet gedraaid hoeven te worden. Glans = (n.h)^16, met h vast per beeld.
- `sort` zet de hoekpunten op volgorde en laat s0, s1 en s2 ernaar wijzen. Dat spaart alle verwisselingen.
- **Gemeten in de RTL**, geheugen zonder wachttijd: 53 cycli per hoekpunt; driehoeken gemiddeld 36,3 (knoop) en 31,3 (bol), achterkanten
  meegeteld. Daaruit volgt ongeveer 61 per zichtbare driehoek en 14 per achterkant. De tijd van `tri` zelf telt in deze getallen niet mee (zie ronde 18).
- **Schatting** voor de chip (vectorvermenigvuldigen 2 cycli): ongeveer 62 per hoekpunt en 64 per zichtbare driehoek. Voor de knoop (1536 hoekpunten,
  3072 driehoeken) is dat zo'n 0,9 miljoen driehoeken per seconde bij 60 MHz, achterkanten meegeteld. Tekenen en wachten op geheugen
  komen daar nog bij, dus de echte snelheid ligt lager.
- **Zit er niet in:** afsnijden (het model moet voor de kijker blijven, w tussen 2,5 en 100), textuur, mist, meer lichten.
- De tests vergelijken hoekpunten en beeld met een aparte berekening in kommagetallen. Van 29 ingebouwde fouten merken ze er 27; één andere is geen
  fout (`sort` met verwisselde invoer) en de ondergrens voor de breedte is niet getoetst.

## RTL van de driehoeksengine (ronde 18)

`rtl/driehoek.sv` maakt van `tri` een reeks fragmenten voor `rtl/kleurpijp.sv`: driehoek, lijn, span en dot, met swapxy en aflopende rijen.
Alle pixels komen nu uit de RTL; de testbank neemt niets meer over uit de emulator.

- De emulator rekent `tri` nu ook in gehele getallen, zodat beide bit voor bit gelijk kunnen zijn. [A] Beginwaarde + (afstand * helling) >> 16,
  naar beneden afgerond; daarna alleen optellen modulo 2^32. De 2D- en GL-demobeelden en de waterdemo veranderen niet, in de T&L-demo 4 van de
  307.200 pixels.
- [A] Alleen de randen, Z, Q, U en V krijgen subpixelcorrectie; kleuren en mist niet.
- [A] Een driehoek van meer dan 4096 rijen tekent niets; een rij van meer dan 4096 pixels wordt overgeslagen.
- Vorm 5 (aaedge) stopt de emulator; de RTL tekent dan niets. Dat geval is niet vergeleken.
- Voorbereiding: 4 cycli per driehoek en 4 per rij, met vier vermenigvuldigers. Daarna hoogstens één pixel per cyclus.
- Deling door Q: 32 trappen achter elkaar, U en V tegelijk. Dezelfde afronding als voorheen.
- [A] Een driehoek die zijn eigen doel als textuur leest, ziet zijn laatste pixels nog niet; de emulator wel. Wat een vorige driehoek tekende,
  ziet hij altijd.
- Fout gevonden in de kern: lezen van de Pixel Engine-toestand (0xFFE00800) vlak na een schrijfactie in een schaduwregister gaf de oude waarde.
  De W-trap voert nu uit terwijl X2 op het geheugen wacht. Daar hoort een vaste test bij.

Vergelijking: alle zeven scènes zijn gelijk, met de gewone en de snelle microcode en ook met een trage bus en `--eerlijk`. Willekeurige programma's
zetten alle vormen, mono, textuur, Z, mist en blending door elkaar, met schaduwregisters die tijdens het tekenen wijzigen. Van 56 ingebouwde
fouten worden er 53 gemerkt. Twee andere geven geen verschil (hoogte precies 0; quotiënt dat toch begrensd wordt); de derde is aaedge.

Gemeten, geheugen zonder wachttijd: de knoop uit ronde 17 (1536 hoekpunten, 3072 driehoeken) kost 361.922 cycli per beeld, met tekenen. Bij
aangenomen 60 MHz is dat 166 beelden per seconde. De GL-scène met grote vlakken kost 2.078.692 cycli voor 1.139.772 pixels.

Proefsynthese voor de Cyclone V: driehoeksengine ongeveer 3.750 ALUT's, 2.100 flipflops en 8 vermenigvuldigers; kleurpijplijn met de nieuwe
deling 9.100 ALUT's en 6.000 flipflops. Kern en drie engines samen: ongeveer 28.200 ALUT's, 15.100 flipflops, 29 M10K, 808 MLAB-cellen en
48 vermenigvuldigers. Een ALM bevat twee ALUT's, dus grofweg 15.000 tot 22.000 ALM's (schatting). De kloksnelheid is niet getoetst.

## RTL van de caches en de geheugenregeling (ronde 19)

`rtl/geheugen.sv` bevat de instructiecache, de datacache met storerij, de verdeler van de geheugenpoort en 4 MB blok-RAM. `rtl/sdram.sv` stuurt
SDRAM aan zoals op een V2x00-kaart. Beide geheugens passen op dezelfde poort.

- [S] De datacache is één blok van 16 bytes. `pre` en `lvra` halen 8 bytes vooruit op; een store in het blok maakt het ongeldig.
  [A] Een engine die in het blok schrijft doet dat ook. [A] Loopt er al een vooruit-ophaalactie, dan vervalt de nieuwe.
- [S] ICacheOff (Flag bit 3, na reset 1) laat de instructiecache altijd missen. [A] Grootte en indeling staan nergens: 4 KB, direct afgebeeld,
  regels van 32 bytes. [A] Met ICacheOff = 1 vervalt de inhoud, en stores werken de cache niet bij.
- De Rendition-microcode zet ICacheOff nergens uit; de host doet dat via StateData (`[M]`, vQuake: 0x05252508 zet ICacheOff, 0x02252508 wist hem). Daarom heeft de chip de ingang `icache_toch`.
  `microcode/water.s` en `microcode/tnl.s` zetten de cache zelf aan met hun eerste instructie.
- [A] Storerij van 4. Een load gaat voor op stores met een ander adres en wacht op stores naar hetzelfde dubbelwoord.
- [A] Volgorde op de geheugenpoort: load, storerij, instructies, vooruit ophalen, Pixel Engine, Fill Engine.
- SDRAM: [S] RAS 6, precharge 3, latentie 3 cycli. [A] RCD 3, herstel na schrijven 2, verversen 9 cycli en elke 900 cycli, geheugenklok gelijk
  aan de chipklok. Geen SGRAM-blokvullingen.
- [A] Bank = XOR van adresbits 21:11. De chip heeft hier MemAdrSwizzle voor [S], maar hoe die precies mengt staat er niet bij.

Vergelijking: alle zeven scènes zijn gelijk aan de emulator, met blok-RAM en met SDRAM, en de waterdemo en T&L-demo ook. Het SDRAM-model meldde geen
overtreden tijden. Van 55 ingebouwde fouten geven er 10 geen verkeerd resultaat (dubbele beveiliging, of alleen snelheid); de andere 45 worden
gemerkt.

Cycli per beeld met de instructiecache aan. "Ideaal" is antwoord na één cyclus; bij de scènes was het ophalen van instructies toen ook gratis.

| Beeld | ideaal | blok-RAM | SDRAM |
|---|---|---|---|
| 2D | 196.198 | 237.772 | 317.642 |
| 2D patronen | 149.313 | 150.284 | 162.078 |
| 2D schalen | 491.306 | 510.271 | 609.466 |
| 2D video | 910.147 | 965.356 | 1.348.367 |
| 2D MPEG | niet gemeten | 2.005.262 | 2.887.975 |
| GL | 2.078.692 | 2.260.711 | 3.431.906 |
| GL vormen | 1.253.920 | 1.276.094 | 1.445.438 |
| waterdemo | 887.440 | 985.157 | 1.490.725 |
| T&L-knoop | 376.962 | 494.167 | 1.000.382 |

- Bij aangenomen 60 MHz haalt de T&L-knoop 159, 121 en 60 beelden per seconde, de waterdemo 68, 61 en 40.
- De bankverdeling met XOR bracht de T&L-knoop op SDRAM van 1.353.260 naar 1.000.382 cycli. De 2D-scènes veranderen weinig; de gewone 2D-scène
  werd 3,5% trager.
- De grootste rem op SDRAM is de Pixel Engine: Z lezen, doel lezen en schrijven gaan na elkaar, met één open aanvraag. Opgelost in ronde 20.
- `lvra` in plaats van `lv` in de T&L-microcode scheelde hooguit 1% en is niet doorgevoerd.

Proefsynthese voor de Cyclone V: instructiecache 585 ALUT's en 5 M10K, datacache met storerij 808 ALUT's, verdeler 259, SDRAM-regeling 283. Samen
ongeveer 1.900 ALUT's en 1.200 flipflops. De 4 MB blok-RAM is niet meegesynthetiseerd. De kloksnelheid is niet getoetst.

## RTL van de snellere kleurpijplijn (ronde 20)

De achterste helft van `rtl/kleurpijp.sv` deed Z lezen, doel lezen en schrijven na elkaar, met één open aanvraag. Nu is het een pijplijn die één
pixel per cyclus kan verwerken zolang het geheugen het bijhoudt.

- `vrt_woorden` houdt acht woorden van 8 bytes vast en voegt schrijfacties samen. Er is er één voor Z en één voor het doel. Beide vragen woorden
  aan voordat de pixel er is.
- [A] Wegschrijven gebeurt vanaf vier klare woorden tegelijk, of als er plaats nodig is, of als er geen pixels meer komen.
- [A] Volgorde binnen de engine: dringend schrijven doel, dan Z, doel lezen, Z lezen, textuur.
- Twee pixels op dezelfde plaats: de tweede wacht tot de eerste klaar is. Het resultaat blijft dus gelijk aan de emulator.
- Een volgende driehoek of `draw` met textuur mag al beginnen als de textuur het doel en de Z-buffer niet kan raken. De chip rekent dat uit met
  beginadressen, strides, maskers en scissor. Anders wacht hij tot alles geschreven is.
- [A] Vallen Z-buffer en doel over elkaar, of leest een driehoek of span uit zijn eigen doel, dan zijn de laatste pixels nog niet zichtbaar. De
  emulator laat ze wel zien.
- PixelBusy zakt pas als alles in het geheugen staat.

Nieuw in de vergelijking: `vemu --commit` logt ook Z-schrijfacties (letter `D`), en het echte geheugen moet aan het eind gelijk zijn aan een
schaduwgeheugen dat het logboek volgt.

Alle zeven scènes zijn gelijk aan de emulator, met blok-RAM en met SDRAM, en de waterdemo en T&L-demo ook. Cycli per beeld:

| Beeld | blok-RAM oud | blok-RAM nieuw | SDRAM oud | SDRAM nieuw |
|---|---|---|---|---|
| 2D | 237.772 | 237.772 | 317.642 | 317.642 |
| 2D patronen | 150.284 | 147.563 | 162.078 | 159.527 |
| 2D schalen | 510.271 | 421.610 | 609.466 | 509.142 |
| 2D video | 965.356 | 815.899 | 1.348.367 | 1.129.753 |
| 2D MPEG | 2.005.262 | 1.688.675 | 2.887.975 | 2.175.186 |
| GL | 2.260.711 | 784.306 | 3.431.906 | 942.860 |
| GL vormen | 1.276.094 | 605.671 | 1.445.438 | 691.296 |
| waterdemo | 985.157 | 1.061.587 | 1.490.725 | 1.552.801 |
| T&L-knoop | 494.167 | 421.737 | 1.000.382 | 865.428 |

- Bij aangenomen 60 MHz haalt de T&L-knoop 142 beelden per seconde met blok-RAM en 69 met SDRAM. Daar is nu de RISC-kern de rem.
- De waterdemo is 8% trager op blok-RAM en 4% op SDRAM. Het water leest uit zijn eigen beeld, dus elke losse pixel wacht tot de pijplijn leeg is,
  en die is langer geworden: 26,0 in plaats van 24,0 cycli per waterpixel op blok-RAM. Dit is te verhelpen door per textuurwoord te kijken of er
  nog een pixel naar onderweg is; dat is niet gebouwd.
- De grootste rem in de pijplijn is nu textuur: per ontbrekend woord wacht hij op het geheugen.

Foutenproef: 51 verschillende ingebouwde fouten in `kleurpijp.sv`, `pixel_engine.sv` en `geheugen.sv`. De tests merken er 45. Van de andere 6 kosten er
twee alleen tijd (`step` laten wachten, niet groeperen). Drie hebben volgens de code geen gevolg: een woord te vroeg wegschrijven, en twee grenzen
die ook elders bewaakt worden. De zesde is een te vroege rustmelding terwijl er nog een Z-woord aangevraagd moet worden; die is ook met 20 extra
programma's niet betrapt, dus die beveiliging is niet getoetst.

Proefsynthese voor de Cyclone V van `kleurpijp` met submodules: van 9.182 naar 13.550 ALUT's, van 5.986 naar 8.666 flipflops en van 31 naar 48
vermenigvuldigers. De kloksnelheid is niet getoetst.

## Ronde 21: bordontwerp voor de Catapult 1768 en een JPEG-encoder

Dit hoort niet bij de Vérité zelf; er komt dus geen `[S]` of `[A]` over de chip bij. Zie `fpga1768/README.md` voor het gebruik.

- De chip draait met 4 MB blok-RAM (16 banken, antwoord na 5 cycli). Voorrang in het geheugen: JTAG-brug, chip, encoder.
- De encoder leest RGB565 en schrijft baseline JPEG 4:2:0. Een beeld van 320x240 kost ongeveer 825.000 cycli (2.750 per blok van 16x16) in simulatie.
- `make bord-test`: acht beelden door de encoder, gelezen met libjpeg (kwaliteit en grootte gelijk aan libjpeg zelf), en het hele bordontwerp via
  gesimuleerde JTAG: laden, starten, opdrachten sturen, teruglezen (gelijk aan vemu) en één JPEG.
- Een vulling met 32 bits per pixel vanaf een adres dat niet op 4 uitgelijnd is, geeft in RTL en vemu een ander resultaat: de RTL laat de lage bits weg,
  vemu niet. De specificatie eist uitlijning [S], dus dit is geen fout, maar programma's mogen er niet op rekenen.

### Op de echte kaart (23 dec 2026)

Quartus Pro 25.3, `10AXF40AA`: 25.230 ALM's (6%), 2.109 M20K (78%, vooral de 4 MB), 41 DSP's. De chip haalt 82 MHz in het slechtste geval (100 °C);
het langste pad loopt in de RISC-kern van `x1_a0` naar `npc`. De kaart levert 100 MHz, dus het ontwerp draait op de helft: 50 MHz, timing gehaald.

Geladen via JTAG (vluchtig, niet in de flash). `tools/kaart1768.py toets`: de T&L-knoop en de waterdemo zijn op de kaart byte voor byte gelijk aan vemu
(elk 153.600 bytes, zes van de zes beelden). Een beeld ruw uitlezen duurt 0,23 tot 0,30 s. Livebeeld met de JPEG-encoder: ongeveer 30 beelden per seconde bij 10 MHz TCK.

- Eerste ontwerp: stoppen vanuit de loopstand maakte de opdrachtrij niet leeg, waardoor oude opdrachten terugkwamen. Hersteld in de RTL en
  opgenomen in `tb_1768.sv`; de host stopt ook tweemaal, zodat het geladen eerste ontwerp goed werkt.
- Lezen gaat in blokken van 448 bytes: bij 960 bytes liep de FT232H vast op zijn antwoordbuffer van 1 KB.
- De leds waren in het eerste ontwerp omgekeerd aangesloten (de kaartbeschrijving zegt: hoog = aan) en de pulsen waren te kort om te zien. Nu knippert elke led
  zolang zijn onderdeel werkt (`knipper` in `verite_1768.sv`); `make bord-test` controleert dat. Nog niet op de kaart gezien.

## Ronde 22: vlucht over een landschap (eigen microcode)

`microcode/landschap.s` tekent een terrein van 64 x 64 punten dat zich naar alle kanten herhaalt, met textuur, perspectief, mist, Z-buffer en een meer
dat spiegelt. `tools/landschap_demo.py` maakt de wereld en de camera. Per beeld gaan 100 tot 300 woorden naar de kaart.

- De camera draait om de verticale as en helt opzij; op en neer kijken is een verschuiving van de horizon. Dan hangt w niet van de hoogte af, en geeft
  één berekening per punt zowel de plaats van de berg als die van zijn spiegelbeeld (hoogte -> -hoogte).
- Q = 1/w dient ook als Z (vier keer zo groot, test "groter"). Dat scheelt een parameter per driehoek.
- `clip` met `winclip` levert de vlaggen voor "buiten beeld"; ze zitten in de lage bits van Q en F.
- Volgorde: hemel, nevel over ver water, land, spiegelbeeld, spiegelbeeld van de ballonnen, rimpels (gemengd), ballonnen.
- Er is geen afsnijden aan de voorkant. Driehoeken met w < 0,6 vervallen; de camera blijft daarom minstens 1,5 cel boven het land.
- **Zit er niet in:** gladde textuur (bilineair), voorwerpen op de grond, golven die de spiegeling vervormen.
- Gemeten in de RTL met blok-RAM, gelijk aan vemu: 865.462 en 1.329.366 cycli voor twee beelden van de route (nog zonder de nevel over het water).
- **Op de kaart** (50 MHz, eerste ontwerp): één beeld byte voor byte gelijk aan vemu, 4 MB geladen en gelijk teruggelezen. Live 24 tot 30 beelden per
  seconde. Besturing met het toetsenbord in de browser; zonder toetsen volgt de piloot een vaste route.
- De tests vergelijken met een aparte berekening in kommagetallen; de textuur geeft elke cel een eigen kleur, zodat elke pixel vertelt bij welke cel hij hoort.

### Paden in de RTL verkort

- `vrt_f2i`: teken eerst verwerken, dan één keer rekenkundig naar rechts schuiven. Met Yosys bewezen gelijk aan de oude vorm.
- `vrt_woorden`: "geen plaats" gaat via een flipflop (`nood`). Registers, FIFO's en de pixelrij staan in MLAB's.
- Alle 77 RTL-tests en de zeven scènes gelijk aan vemu; alleen de GL-scène met grote vlakken kost 17 (blok-RAM) en 787 (SDRAM) cycli meer.
- Quartus, chip rechtstreeks op 100 MHz: 99,42 MHz (was 82). Het langste pad loopt nu van de tag van de instructiecache naar zijn eigen RAM.

## Ronde 23: dag en nacht in het landschap (eigen microcode)

- De textuur bevat alleen nog de kleur van de grond. Het licht rekent de chip uit: opdracht 5 in `microcode/landschap.s` loopt lijn voor lijn
  van de zon af over de 64 x 64 punten. Per punt: normaal maal zonrichting, en de hoogte van de lichtstraal die over de buren aan de zonkant scheert.
  Ligt die straal boven het land, dan is het punt donker. De rand is zacht over een kwart cel hoogte.
- Per beeld worden 8 lijnen bijgewerkt; na 8 beelden is het hele land bij. De schaduwhoogtes blijven staan, dus de volgende beurt gaat daarop door.
- `tri` itereert de kleur: omgeving + zon x licht. Eén helling voor het licht geeft er drie, voor R, G en B. De textuur wordt daarmee vermenigvuldigd.
- Een hoekpunt is nu 40 bytes. Opdracht 2 (losse vlakken) heeft per vlak een eigen mistkleur, drawctl en kleurverloop.
- De lucht bestaat uit zes vlakken met kleurverloop en daaroverheen wolken, sterren, gloed, zon en maan. De kleuren komen per beeld van de pc.
- Vlakken met dekking gaan zonder dither: met dither veranderen ook pixels met dekking 0 een beetje, en dan is de rand van het vlak te zien.
- Per beeld gaan 575 tot 950 woorden naar de kaart (was 100 tot 300).
- **Op de kaart** (50 MHz, zelfde ontwerp): één beeld byte voor byte gelijk aan vemu; live 23 tot 27 beelden per seconde.
- **Zit er niet in:** schaduw van de ballonnen, en schaduwranden fijner dan een cel.
- Gemeten in de RTL met blok-RAM, gelijk aan vemu: 1.916.531 en 1.368.315 cycli voor beeld 200 en 1300 (26 en 37 beelden per seconde op 50 MHz).

### Instructiecache korter

- Drie plaatsingen van de vorige stand gaven 97,7 tot 98,8 MHz. Het langste pad liep van de tag via `raak` naar de keuze van de instructie, door het
  decoderen, en terug naar het leesadres en de leesingang van dezelfde cache.
- De gegevenskeuze gebruikt nu `z_v` (er wordt opgezocht) in plaats van `raak`; het leesadres hangt af van `w_v` in plaats van de nieuwe aanvraag; de
  RAM leest elke cyclus. Aan de buitenkant verandert er niets: 113.947 willekeurige antwoorden gelijk aan de oude vorm, ook per cyclus.
- Quartus op 100 MHz, drie plaatsingen (zaad 2, 4, 7): 108,65, 106,69 en 108,59 MHz in het slechtste geval (100 °C); de timing is gehaald, met 0,8 ns over.
  21.156 ALM's, 2.103 M20K, 41 DSP's. Alleen de JTAG-pennen hebben geen tijdseis.
- Op de kaart (23 dec 2026): één beeld van landschap, water en tnl teruggelezen, elk 0 van 153.600 bytes anders dan vemu. Het livebeeld van
  het landschap haalt 29 tot 41 beelden per seconde (op 50 MHz 23 tot 30), inclusief JPEG en verzending over JTAG.

## Ronde 24: het DDR4 van de 1768 (bordontwerp, geen gedrag van de chip)

- De regelaar is die van Intel (`fpga1768/ddr4_ip.py`): bovenste kanaal, DDR4-2133, 72 datalijnen, zonder ECC. Een woord is 512 bits gegevens
  plus een pariteitsbit per byte. Fouten worden geteld, niet hersteld.
- `fpga1768/ddr4_mem.sv`: tussengeheugen van 512 KB, 4 wegen, regels van 256 bytes, terugschrijvend, elke cyclus een aanvraag. Een treffer kost
  8 cycli (blok-RAM: 5). Een misser houdt alles erachter tegen, ook andere vragers; antwoorden blijven dus op volgorde.
- De chip ziet nog steeds 4 MB, daarbuiten leest hij 0, net als met blok-RAM. De host kan met de JTAG-brug bij de hele 2 GB.
- De brug en de encoder nemen aan dat schrijven via JTAG nooit langer dan 6,4 us hoeft te wachten (64 bits op 10 MHz). Een misser duurt veel korter,
  maar vóór het einde van de kalibratie geldt dat niet: de host wacht daarom op statuswoord 5.
- Toetsen: `tests/ddr4_test.py` (willekeurige aanvragen, een model met wisselende wachttijden, en omgezette bits die gezien moeten worden) en
  `tests/bord1768_test.py ddr4` (de hele chip met dit geheugen, gelijk aan vemu). Het model bootst de aansluitingen van de regelaar na, niet het DDR4 zelf `[A]`.
- Quartus: timing gehaald op 100 MHz (chip) en 266,667 MHz (regelaar); 24.060 ALM's, 326 M20K (was 2.103), 41 DSP's. Kleinste marges van het DDR4 zelf:
  lezen 0,028 ns, schrijven 0,042 ns. De waarschuwing "generated for a speed grade E1 device" is loos: Quartus kent bij `10AXF40AA` geen
  snelheidsgraad. Een regelaar voor E2 is op dat label na gelijk, en de analyse geeft er dezelfde marges voor.
- **Op de kaart** (24 dec 2026): kalibratie gelukt; 256 blokjes van 4 KB verspreid over 2 GB zonder fout; landschap, water en tnl elk 0 van
  153.600 bytes anders dan vemu; 0 pariteitsfouten zodra al het gebruikte geheugen beschreven is. Live landschap: 33 metingen van 2 s, tot 37 beelden per seconde.
- **Tweede kanaal:** eigen regelaar en eigen tussengeheugen van 128 KB (`ddr4_kanaal` in `ddr4_mem.sv`), alleen voor de host, adressen vanaf 0x80000000,
  stand in statuswoord 7. Het houdt de chip niet op. Beide regelaars liggen in één I/O-kolom en delen daarom één reset. Getoetst in simulatie:
  gegevens op dezelfde lage adressen in beide kanalen blijven naast elkaar staan.
- Quartus met twee kanalen: timing gehaald, zelfde DDR4-marges; 27.060 ALM's, 397 M20K, 41 DSP's.
- **Op de kaart** (24 dec 2026): beide kanalen gekalibreerd, elk 256 blokjes van 4 KB verspreid over 2 GB zonder fout. Landschap, water en tnl elk
  0 van 153.600 bytes anders dan vemu; 768 KB in kanaal 2 stond er daarna nog ongewijzigd.

## Ronde 25: een x86-processor stuurt de chip aan (`pc/`)

- `pc/vrt_host.sv` is het begin van de PCI-kant [S] hoofdstuk 5: configuratie (0x1163/0x2000, klasse 0x030000), drie vensters, de FIFO met vier
  bytevolgordes (32 KB per volgorde in het geheugenvenster van de registers), MemEndian, Debug, Status, Intr, LowWaterMark, FrameBaseA/B.
  Wat ontbreekt staat bovenin het bestand; het belangrijkste is StateData met StepRISC. De chip begint daarom op een vast adres.
- **Gevonden met deze demo:** onze kern haalt ook tijdens HoldRISC alvast instructies op. Wie na SoftReset nog moet laden, kreeg de oude inhoud van
  het geheugen als eerste instructies. Op de chip dwingt de host een sprong af, waarna er opnieuw opgehaald wordt. `verite_chip` heeft nu `kern_rst`:
  kern en instructiecache blijven in reset tot HoldRISC voor het eerst losgelaten wordt.
- [A] Status Idle en InputFIFOStall: de RTL-kern meldt niet dat hij op de FIFO wacht. `vrt_host` noemt hem stil na 64 cycli zonder instructie,
  geheugenactie of engine, met een lege FIFO.
- [A] FrameBaseA gaat in bij de beeldwissel; VertIntr komt op hetzelfde moment. PCI-revisie 0. FIFOInFree geeft 32 bij een lege FIFO, net als vemu.
- Schrijven naar de kaart kost in deze opzet ongeveer 35 cycli van 10 ns per woord, vooral door de overgang tussen de twee klokken.
- Getoetst: `tests/pc_test.py`. De z86 (klein, Verilator) stuurt dezelfde 69 woorden als QEMU en zet hetzelfde model neer; het hele kaartgeheugen is na drie
  beelden gelijk aan vemu, dat dezelfde 46.899 busopdrachten kreeg, inclusief de start via StateData. Het bordontwerp met DDR4-model geeft via JTAG hetzelfde beeld.
- Quartus voor de 1768 (beide DDR4-kanalen, Vérité op 100 MHz, z86 klein op 50 MHz): timing gehaald, 95.262 ALM's (22%), 707 M20K (26%), 56 DSP's.
  De z86 heeft 2,8 ns over op 20 ns (58 MHz), de Vérité 0,8 ns op 10 ns. `fpga1768/uit/verite_1768_pc.rbf`.
- **Op de kaart (24 dec 2026, kaart aan een Linux-machine):** beide DDR4-kanalen foutloos, en de beelden van de z86 zijn byte voor byte gelijk aan QEMU met vemu. De z86 is
  34 ms na het loslaten bij zijn eerste beeld en maakt er ongeveer 225 per seconde.
- **Gevonden op de kaart:** die 225 had 60 moeten zijn. Het programma wist VertIntr en wacht tot hij weer aan gaat, maar z86 beantwoordde de leesactie uit zijn eigen
  schrijfbuffer en zag zijn eigen 1. Het zichtbare beeld werd zo overschreven (verscheurd livebeeld). Registers van de kaart horen in het apparaatvenster van z86
  (`ENABLE_DEVICE_MMIO`, 16 MB vanaf E1000000); dat staat nu aan in `pc_klein.sv`. `pc_demo.py --wisseltest` met `tb_pc` toetst het: zonder venster 19 van de 20 keer
  te vroeg verder, met venster 0 van de 20.
- De herstelde versie (`verite_1768_pc2.rbf`) haalt de timing (Vérité 0,7 ns over op 10 ns, z86 2,8 ns op 20 ns; 95.543 ALM's) en wisselt op de kaart 60 keer per
  seconde van beeld, steeds 16,5 tot 16,9 ms uit elkaar. Beide beeldbuffers zijn gelijk aan QEMU met vemu.
- Toetsenbord: `pc_klein.sv` heeft poort 60 en 64 (alleen lezen van codes uit set 1, zestien diep, nog geen interrupt). Opdracht 12 van de JTAG-brug zet er een code in.
  De demo draait met de pijltjes en gaat met S en W verder weg en terug. `pc_test.py` toetst dit in QEMU, dat dezelfde toetsen krijgt; met `tb_pc +toetsen` en
  `pc_test.py bus.txt mem.txt toetsen` ook met de z86.
- Beeldstroom: `vrtjtag` voor Linux haalt de beelden zelf op (opdracht `b`) en stuurt ze achter elkaar. Dat ging van 21 naar 60 beelden per seconde, alles wat de pc maakt.
- De versie met toetsenbord (`verite_1768_pc3.rbf`) haalt de timing (kleinste speling 0,41 ns op 148 controles, 95.498 ALM's). Op de kaart zijn beide beeldbuffers gelijk aan QEMU met
  vemu. Via de webpagina getoetst: pijltjes draaien, loslaten zet hem stil, S en W gaan weg en precies terug, en na 8 seconden draait hij vanzelf verder.

## Ronde 26: een pc voor DOS (`pc/pc_dos.sv`, geen gedrag van de Vérité)

- Eigen: geheugenbrug, `ide_schijf.sv` (PIO, CHS en LBA, opdrachten 10, 20, 30, 40, 70, 90, 91, E0-E7, EC, EF), `toetsenbord.sv` (8042 met A20 en herstart) en VGA-registers die alleen
  bewaren. Van z86_pc: PIC, PIT, RTC en de I/O-brug. Van z86: de processor met L1 en L2.
- B8000 gaat nooit door de caches van z86, dus de host mag het scherm op elk moment uit het geheugen lezen. De schijf heeft daar ook geen last van: die gaat met PIO via de processor.
- Schrijven naar C0000-FFFFF valt weg (`PROTECT_UMA_ROM`); de host zet de BIOS erin voordat de pc start.
- [A] De beeldstraal op 3DA telt vaste tijden (449 lijnen, 70 beelden per seconde), los van wat het programma in de CRTC zet.
- [A] De CMOS-klok begint altijd op 1 januari 2024, 0:00 uur; er is geen accu.
- Het geheugen heeft in de testbank vier of twintig klokken wachttijd en is een kwart van de tijd bezet `[A]`; het echte DDR4 is nog niet geprobeerd.
- Getoetst: `make dos-test` (schijf en toetsenbord los, en het testprogramma in QEMU). `pc/test_dos.asm` geeft op onze pc in Verilator hetzelfde als in QEMU, met één klok en met twee losse klokken.
- FreeDOS 1.4 komt in simulatie tot de prompt en schrijft een bestand dat QEMU daarna teruglezen kan; zie `docs/DOS_PLAN.md`, stap 3.
- Op het bord (macro `DOS`) zit de pc op kanaal 2 van het DDR4, naast de host; de Vérité houdt kanaal 1. Beide kanten praten via het tussengeheugen van dat kanaal, dus wat de host leest is altijd bij.
  Elke geschreven sector komt in een logboek in het DDR4; de teller loopt pas op als sector en logboek geschreven zijn.
- Op de kaart `[M]` (24 dec 2026): het testprogramma slaagt en FreeDOS start; onbeschreven DDR4 geeft pariteitsfouten, dus eerst alles vullen en dan pas tellen.

## Ronde 27: VGA voor de DOS-pc (`pc/vga.sv`, geen gedrag van de Vérité)

- Vier vlakken van 64 KB in blok-RAM, eigen registers en tekenaar. Adressen en schrijfstanden zoals QEMU 11 en de IBM VGA; `make vga-test` vergelijkt elk punt.
- De tekenaar schrijft in kanaal 1, boven de 4 MB van de Vérité; de chip zelf ziet boven 4 MB nog steeds niets. Tijdens het comprimeren begint er geen nieuw beeld.
- Schrijven naar B8000-BFFFF gaat ook naar het DDR4, voor de tekst in de browser. Lezen komt altijd uit de VGA.
- De beeldstraal volgt nu het aantal lijnen uit de CRTC; de duur van een lijn ligt vast `[A]`. Knipperen ontbreekt.
- `BENCH.COM` meet met teller 0 van de PIT. De tik van de BIOS kan achterlopen op de teller; loopt de tijd terug, dan telt hij er een tik bij.
- Synthese `[M]`: 148 controles goed, 98.761 ALM's en 829 M20K (`verite_1768_dos2.rbf`). Werkt op de kaart; na het laden van een ontwerp is oud DDR4 deels vervaagd, dus alles eerst opnieuw beschrijven.
- Beschermde modus werkt op de kaart (DOS/4GW en CWSDPMI): PC Player Benchmark 12,3 en Quake 7,7 beelden per seconde in 320x200 `[M]`.

## Ronde 28: Speedy3D (vQuake) ontleed

Bron: VQUAKE.EXE 1.06 bèta 12 en SPD3D.UC, alleen lokaal gelezen. Alles hieronder `[M]` = zo in het programma gezien.

- SPD3D.UC is een ELF net als de andere microcode (begin 0x1000, 61.120 bytes). Alle instructies zijn bekend bij vemu. Hij start op elke basis, leest een woord uit de FIFO
  en antwoordt met 0x05020014.
- Starten: Mode bit 0 aan en HoldRISC; dan per instructie StateIndex = 0x80, StateData = instructie, Debug |= 6 en wachten tot StepRISC wist. Reeks: ICacheOff aan, 64 sprongen
  van 32 bytes (0 t/m 0x7E0) om de instructiecache te legen, ICacheOff uit, sprong naar het begin, HoldRISC uit.
- De microcode gaat via het lineaire geheugenvenster naar de kaart, met MemEndian = 1.
- De kaart wordt gezocht met PCI-BIOS-functies B101h, B102h (1163:0001) en B108h. De basisadressen komen uit de configuratieruimte.
- Kaartgegevens: eerst INT 10h AX=158Dh; anders de kaart-ROM op C0000 (55 AA, `PCIR`, en daarin een VPD met sleutel `CZ`).
- Beeldstanden via VBE 4F00h-4F03h, 4F06h en 4F07h; daarnaast eigen functies 1580h, 1582h-1584h, die AX=0015h teruggeven als het goed is. Betekenis: zie ronde 29.
- Beeldwissel: wachten tot CRTCStatus (0x9C) bits 23:22 eerst 0 en dan niet 0 zijn, daarna CRTCOffset (0x98) en FrameBaseA (0x94) schrijven. Verder gebruikt: 0x80, 0x84, 0x88, 0x8C, 0x90 en de DAC op 0xB0-0xB9.

## Ronde 29: vQuake draait op vemu

QEMU 11 met vemu als PCI-kaart (`pc/qemu/verite_pci.c`) en een eigen ROM (`pc/vrtbios.asm`). vQuake 1.06 speelt zijn demo in 320x200, met de originele Speedy3D-microcode. Alleen met `-nodma`.

- Beeldregisters `[S]` 5.14 zitten nu in vemu: voor de host op 0x80-0x9C, voor de RISC op 0xFFE00400 en verder, om de 32 bytes. CRTCHorz gaat in bij het schrijven van CRTCVert, FrameBaseB bij FrameBaseA.
- FrameSwitched (bit 18) en FrameDisplayed (bit 14) van CRTCCtl: gewist door FrameBaseA, gezet door `vrt_vsync()`. De microcode wacht hierop na elke beeldwissel (opdrachten 6 en 7) `[M]`.
- Regelafstand: de formule voor CRTCOffset in tabel 5.14b is gelijk aan wat vQuake rekent. Van FrameBaseA tellen alleen de laatste drie bits mee.
- Kleurentabel `[S]` 7: host op 0xB0-0xBF, RISC op 0xFFE00580 en verder, om de 8 bytes. vemu bewaart hem alleen; het beeld loopt er niet doorheen `[A]`. vQuake laadt een vrijwel rechte lijn.
- Eerste woord voor de microcode `[M]`: het adres van een chipprogramma dat de kleurentabel laadt (opdracht 21h springt erheen). Dat adres komt uit de kaartgegevens van 158Dh. Met adres 0 begint de microcode
  opnieuw en raakt hij de draad kwijt. Ons programma staat op 0x800, in de 4 KB die de kaartgegevens als bezet melden. Plaats en inhoud op een echte kaart zijn onbekend `[A]`, net als de volgorde rood-groen-blauw.
- Eigen BIOS-functies, afgeleid uit gelijkwaardige routines in vQuake `[M]`: 1582h = eigen stand aan en kern vasthouden, 1583h = starten op DX:CX, 1584h = van VGA naar het eigen beeld. 1580h en 1587h stellen iets in
  (een waarde 0/1 en 2/16) en melden bij ons alleen "goed" `[A]`.
- QEMU tekent altijd 60 beelden per seconde `[A]`. Snelheid zegt hier niets over een echte kaart.

## Ronde 30: de Vérité als PCI-kaart in de RTL

Dezelfde aansluiting als in QEMU, nu in SystemVerilog: `rtl/crtc.sv`, `pc/vrt_host.sv`, de poort `b_*` van `pc/pc_dos.sv` en de macro `VRTPCI` in het bordontwerp. Getoetst in simulatie, niet op de kaart.

- StateData op index 128 met StepRISC `[M]`: de geschreven instructie vervangt die in de decodeertrap; de pc loopt gewoon door. Index 129 geeft het adres. Andere indexen lezen als 0 `[A]`. Een gestopte kern (halt) gaat
  verder als er een instructie ingeschoven wordt `[A]`.
- Omzetten van ICacheOff maakt onze instructiecache leeg, ook als `icache_toch` hem aan houdt. Onze cache is 4 KB; de 64 sprongen van Speedy3D over 2 KB maken hem niet vanzelf leeg.
- Beeldstraal: `BEELD` cycli per beeld (60 per seconde), wat er ook in de registers staat `[A]`. De verdeling over lijnen en onderdrukking volgt CRTCVert en CRTCHorz. Hij wacht aan het eind van een beeld zolang de encoder
  leest, zodat het beeld niet scheurt; een echte kaart doet dat niet.
- Tijdens de verticale onderdrukking volgt het zichtbare beeld FrameBaseA direct `[A]`.
- CRTCTest bit 16 kijkt alleen naar de verticale onderdrukking `[A]`. De kleurentabel is alleen opslag, net als in vemu `[A]`.
- Onze ROM deelt zelf adressen uit als de BIOS dat niet deed: geheugen op E0000000, poorten op D000, FIFO en registers op E1000000. Dat zijn onze eigen keuzes.
- Uitkomst: de busstroom van vQuake (4 miljoen regels uit QEMU) speelt op de RTL af. Na 15.400, 60.000, 150.000, 400.000, 1, 1,3, 2 en 4 miljoen regels is het hele kaartgeheugen van 8 MB byte voor byte gelijk aan dat van vemu, zonder onbekende instructies.
  Deze stroom gebruikt `tri` niet: vQuake tekent met losse draw-opdrachten `[M]`.
- Het hele bord (macro's `DOS` en `VRTPCI`) voert in Verilator het testprogramma van dertien onderdelen uit, en de encoder levert het beeld van de VGA en dat van de Vérité. Nog niet gezien: vQuake zelf op de
  gesimuleerde pc (processor, ROM en chip samen). In simulatie duurt dat uren; tot nu toe is alleen zijn busstroom op de chip afgespeeld.

## Ronde 31: vQuake op de kaart; een fout in de z86 (geen gedrag van de Vérité)

- vQuake stopte op de kaart altijd op eip 1FBE2 met een paginafout. De echte fout: `flds (%edi)` rekende met adres 0 terwijl `edi` 305DE0 was. Een momentopname uit QEMU geeft op de kaart en in Verilator dezelfde fout.
- Oorzaak: een deling op een verkeerd voorspelde weg rekent na het annuleren door. Haar uitslag komt tot 70 klokken later en de wachtrij van de z86 (LITE, NR = 16) vergelijkt maar 5 bits van het volgnummer. Een wachtende
  opdracht die precies 32 nummers later kwam, nam de dode uitslag over.
- Herstel: `pc/z86_herstel.py` leegt de delers en de vermenigvuldiger een klok nadat het venster geleegd is. Proef: `pc/deling.asm`, 6 fout zonder en 0 fout met herstel. De z86 zelf wordt niet gewijzigd of meegeleverd.
- vQuake met `-nodma` reserveert 128 KB om beelden in op te bouwen; vanaf 512x384 past het beeld daar niet in. `tools/vquake_groot.py` maakt er in de lokale kopie 1 MB van. Daarna werken alle standen tot en met 800x600 op vemu.
- Op de kaart (`verite_1768_dos4.rbf`) speelt `timedemo demo1` alle 969 beelden af: 10,1 per seconde op 320x200, 6,4 op 512x384 en 5,5 op 640x480.

## Ronde 32: wat vQuake op de kaart afremt

Gemeten op de kaart met `verite_1768_dos4.rbf`: 2.700 keer per seconde lezen waar de processor is en hoe vol de FIFO staat, tijdens `timedemo demo1`. Alles `[M]`, tenzij anders aangegeven.

| Tijd per beeld | 320x200 | 640x480 |
|---|---|---|
| woorden naar de FIFO sturen | 26,5 ms (27%) | 68,9 ms (38%) |
| texturen met licht uitrekenen | 9,5 ms (10%) | 25,3 ms (14%) |
| ander rekenwerk (zichtbaarheid, hoekpunten, spel) | 63,4 ms (64%) | 87,7 ms (48%) |
| samen | 99 ms | 182 ms |

- De Vérité staat 69% (320x200) en 60% (640x480) van de tijd stil: de processor is de rem, niet het tekenen.
- Een woord met `rep outsd` naar de I/O-poort van de FIFO kost 36,7 klokken (50 MHz), hetzelfde woord via het geheugenvenster ([S] tabel 5.1) 5,2 (`pc/kosten.asm`; de simulatie geeft dezelfde getallen).
  Dat zit in de z86: een `out` begint pas als alles ervoor klaar is. Onze brug naar de kaart is niet de oorzaak.
- vQuake vult de FIFO op een plek. `tools/vquake_snel.py` laat die in een eigen kopie via het geheugen schrijven. Uitslag op de kaart, steeds alle 969 beelden:

  | Stand | Eerst | Met `vquake_snel.py` |
  |---|---|---|
  | 320x200 | 96,3 s, 10,1 per seconde | 86,4 s, 11,2 per seconde |
  | 512x384 | 150,4 s, 6,4 | 135,0 s, 7,2 |
  | 640x480 | 176,3 s, 5,5 | 158,7 s, 6,1 |

  Het sturen zakt daarmee op 320x200 van 26,5 naar 15,8 ms per beeld en op 640x480 van 68,9 naar 48,6 ms.
- Daarna wacht de processor op 640x480 vooral op plaats in de FIFO (35 van de 49 ms). Een stuk van 1,9 miljoen woorden uit het begin van de demo, in simulatie op de RTL afgespeeld zonder processor (blok-RAM, geen DDR4), kost
  40 klokken (100 MHz) per woord. Daarvan gaat 78% naar het laden van texturen; of dat verderop in de demo ook zo is, is niet gemeten: de Speedy3D-microcode
  (BEF0-BF14) zet elk woord met vier losse `draw1`-opdrachten in het geheugen, 10 tot 14 klokken per stuk. Dat is in de RTL opgelost, zonder andere microcode: zie ronde 33.
- Het geheugen van de pc is niet de rem: missers in L1 en L2 kosten samen ongeveer 8% van de klokken en wachten op opdrachten 2% (tellers van de z86 via `pc/tel.asm`; berekend met 6 en 34 klokken extra per misser). Een opdracht kost gemiddeld
  2,7 klokken. Gemeten over een stuk van 30 seconden op 320x200.
- De opname van 320x200 is niet verder dan regel 2.317.700 af te spelen: de pc leegt de uitgaande FIFO op een manier die `noteer()` in `verite_pci.c` niet opschrijft. vemu en de RTL stoppen op dezelfde plek.

## Ronde 33: texturen sneller laden

De specificatie is hierop nagelezen `[S]`: een losse `draw` kost 3 cycli (2.9), een `rdraw` 2 + 2 per registerpaar + 1 per pixel, een `tri` 4 + 1 per regel + 1 per pixel, en parallelle draws doen 4 bytes per cyclus (2.8).
Over een textuurcache staat er niets: niet in de tekst en niet in het blokschema (daar staan alleen de instructiecache en de datacache). De datacache is een blok van 8 bytes, "production" 16 bytes (2.4).

Een losse `draw1` duurde in onze RTL 10 tot 14 cycli. Oorzaken en oplossingen, in `rtl/`:

- **Textuurwoorden vervielen bij elke draw.** De vier woorden in de kleurpijplijn blijven nu staan, met daarachter `vrt_texcache`: 256 woorden van 8 bytes, direct afgebeeld `[A]`. Beide kijken mee met alles wat schrijft
  (kern, engines, en via `vreemd` de host). Een woord waarin geschreven is, vervalt voor de volgende draw. Wat software ziet, verandert dus niet. Toets: `textuur_vernieuwd`.
- **De kern wachtte met elke draw tot de vorige Cnt had bijgewerkt.** Hij rekent nu vooruit met de losse draws die nog onderweg zijn. Toets: `draws_op_rij`.
- **De controle of textuur en doel elkaar raken was te ruim:** een regel te veel en altijd 4 bytes per pixel. In vQuake op 640x480 ligt de opzoektabel (0x1F0000) direct achter het beeld, en daardoor wachtte elke pixel op de vorige. De grens is nu precies. Toets: `textuur_raakt`.

Gemeten `[M]` in simulatie, hetzelfde stuk van 1,9 miljoen FIFO-woorden uit vQuake op 640x480 als in ronde 32 (blok-RAM, zonder processor):

| Versie | Miljoen klokken |
|---|---|
| ronde 32 | 76,6 |
| met textuurcache over draws heen | 65,9 |
| en Cnt vooruit berekend | 63,3 |
| en de precieze grens | 31,8 |

Alle vier geven dezelfde geheugeninhoud aan het eind. Open punt: vemu heeft op die plek 771 van de ruim 2 miljoen woorden anders (een regel op adres 0 en twee blokjes van 24 pixels in beeld). Dat verschil zat ook al
in de RTL van ronde 32 en is nog niet uitgezocht.

Een draw met `drawctl[3:0] = 11` is verboden `[S]` 2.9; daar wijken vemu en de RTL van elkaar af in Cnt. Dat was al zo en is zo gelaten.

## Ronde 34: het meekijken sneller

Gemeten `[M]` aan 86 opeenvolgende vQuake-beelden van 640x480 (QEMU, dus dezelfde beelden als vemu tekent):

- Met kwaliteit 85 is een beeld gemiddeld 44 KB (31 tot 58 KB). Over JTAG op 10 MHz is dat minstens 35 ms.
- Van de blokken van 16x16 is gemiddeld maar 11% gelijk aan het vorige beeld. Alleen gewijzigde blokken sturen helpt in Quake dus nauwelijks.
- Voorspellen uit het vorige beeld (H.264 met ffmpeg, bij gelijke instelling) halveert de stroom ongeveer. Niet gebouwd: de browser speelt dat over gewoon http niet zonder eigen decoder, en de kabel was niet de grootste rem.

De remmen zaten in het inpakken en in het wachten op elkaar:

- **`fpga1768/jpeg_enc.sv` is een pijplijn geworden.** Ophalen, rijen, kolommen en Huffman-codering werken tegelijk, met telkens twee buffers ertussen, en de codering slaat nullen over.
  Van 2731 naar 440 cycli per blok van 16x16 in een vQuake-beeld (simulatie, geheugen dat elke cyclus antwoordt); 640x480 gaat daarmee van 33 naar 5 ms op 100 MHz. De uitvoer is byte voor byte gelijk aan die van de oude encoder (84 gevallen).
- **Overlappen:** `vrtjtag` laat de encoder het volgende beeld inpakken terwijl het vorige over de kabel gaat, om en om in twee stukken van 256 KB.
- **Alleen nieuwe beelden:** bij de Vérité telt status 11 beeldtijden door (60 per seconde), ook zonder nieuw beeld. `vrtjtag` kijkt nu of het beeldadres veranderd is, met een vangnet van 12 beeldtijden.
- **Lezen in één keer:** de FT232H krijgt met opdracht 0x28 alleen een aantal bytes en houdt zelf TCK in als zijn buffer vol is. Eerst ging elke 448 bytes apart heen en weer over USB.

Op de kaart gemeten `[M]` (`verite_1768_dos5.rbf`: z86 op 80 MHz uit een PLL, Vérité van ronde 33, nog met de oude encoder; timing gehaald met 0,069 ns over op de processorklok, 102.983 ALM's, 24%):

- Kabel: 1144 KB/s op 10 MHz en 1668 KB/s op 15 MHz, elk 4 MB foutloos. Op 30 MHz komt het nummer van de FPGA al verkeerd binnen. `dos1768.py ... --mhz 15` is dus bruikbaar.
- BENCH: alle onderdelen 1,6 keer zo snel als op 50 MHz (34,3 miljoen gewone instructies per seconde, 18,0 miljoen kommagetallen).
- vQuake, `timedemo demo1`, 969 beelden, `pc/dos/vquake_snel.img`:

| Stand | dos4 (50 MHz) | dos5 (80 MHz) |
|---|---|---|
| 320x200 | 11,2 | 18,1 |
| 512x384 | 7,2 | 11,6 |
| 640x480 | 6,1 | 9,9 |

- De Vérité is per beeld 17,7, 33,6 en 43,0 ms bezig (20 s midden in de demo, 2.000 keer per seconde status 3 gelezen, beelden geteld aan het beeldadres). Zou de processor geen rem zijn, dan kwam zij dus op ongeveer 56, 30 en 23 beelden per seconde.
- Meekijken op 640x480: 7,7 verschillende beelden per seconde bij de kijker, terwijl vQuake er in een vergelijkbaar stuk van de demo 7,1 maakte.

Daarna met de nieuwe encoder, 25 dec 2026 `[M]` (`verite_1768_dos6.rbf`, verder gelijk aan dos5; timing gehaald met 0,137 ns over op de processorklok en de kabelklok getoetst op 33,3 ns; 103.683 ALM's, 24%).
Geheugentoets 0 fout, de 13 DOS-onderdelen, het logboek en het VGA-beeld goed, 0 pariteitsfouten. Beide versies op dezelfde manier gemeten, kabel op 15 MHz, ongeveer 29 KB per beeld van 640x480:

| | dos5, oude encoder | dos6, nieuwe encoder |
|---|---|---|
| Een beeld inpakken (300 keer, op een Linux-machine gemeten) | 33,0 ms | 5,6 ms |
| Een beeld ophalen | 14,6 ms | 17,2 ms |
| Verschillende beelden per seconde bij de kijker, vQuake, 35 tot 60 s na `vq640` | 11,5 | 11,1 |
| Hetzelfde, 60 tot 85 s | 9,1 | 9,2 |

- In vQuake komen er dus **niet** meer beelden door: vQuake maakt er zelf niet meer, en de overlap in `vrtjtag` haalde ze met de oude encoder ook al allemaal op. Een beeld is wel 27 ms eerder klaar.
- Nu is de kabel de grens. Uit de tijden volgt een plafond van ongeveer 58 beelden per seconde op 640x480 bij 29 KB per beeld, tegen 30 met de oude encoder (berekend, niet gezien: er draait nog niets dat zo snel is).
- Op 30 MHz komt ook nu het nummer van de FPGA (IDCODE) verkeerd terug. Dat nummer komt niet uit ons ontwerp, dus de grens zit in de kabel of de kaart.

## Ronde 35: de volledige z86 in het complete ontwerp

De kleine z86 (LITE) draait op de kaart op 80 MHz. Deze bouwen hebben de volledige z86 (zonder `Z86_PROFILE_LITE`), verder hetzelfde ontwerp als dos6. Stand 25 december 2026. De versie op 57 MHz haalt de timing en draait op de kaart (`verite_1768_dos7.rbf`).

| Gevraagde klok | Haalbaar volgens Quartus | Tekort | Timing |
|---|---|---|---|
| 80 MHz | 59,66 MHz | 4,261 ns, opgeteld 73.494 ns | niet gehaald |
| 60 MHz | 59,73 MHz | 0,075 ns, opgeteld 0,155 ns | net niet gehaald |
| 58 MHz (SEED 2) | 57,57 MHz | 0,128 ns, opgeteld 0,852 ns | net niet gehaald |
| 57 MHz (SEED 3) | 57,19 MHz | geen, 0,058 ns over | **gehaald**, alle klokken |

- Bij 60 MHz zit het tekort op één route: van de kop van de uitvoerrij van de decoder (`output_queue head_q`) naar twee registers van `rs_pay_q[6].a_tag[6]` in het reservation station. De andere klokken halen hun eis.
- 80 MHz lukt niet met een paar verbeteringen. In de losse proefsynthese (eis 100 MHz) hadden minstens 60.000 eindpunten meer dan 12,5 ns nodig, verspreid over de hele kern; bij 60.000 stopte de telling.
- Gebruik: 282.105 ALM's (66%, LITE 24%), 1.027 M20K, 71 DSP; 93% van de LAB's is geheel of deels in gebruik. De fitter doet er 2 uur en 43 minuten over (LITE 36 minuten).
- Op 58 MHz lopen de te trage routes van dezelfde kop van de uitvoerrij en van `active_cr0_q` naar het reservation station.

Op de kaart gemeten `[M]`: geheugentoets 0 fout, de 13 DOS-onderdelen, het logboek en het VGA-beeld goed, 0 pariteitsfouten; FreeDOS staat in 5 s op de prompt.
Schijf `vquake_snel.img`, timedemo `demo1` (969 beelden), elke stand één keer gemeten:

| | LITE op 80 MHz (gemeten met dos5) | Volledig op 57 MHz (dos7) | Verhouding |
|---|---|---|---|
| vQuake 320x200 | 18,1 beelden/s | 21,8 | 1,20 |
| vQuake 512x384 | 11,6 | 13,7 | 1,18 |
| vQuake 640x480 | 9,9 | 11,7 | 1,18 |
| BENCH, gewone instructies | 34,3 miljoen/s | 53,0 | 1,55 |
| BENCH, zeef | 280 keer/s | 502 | 1,79 |
| BENCH, kommagetallen | 18,0 miljoen/s | 13,7 | 0,76 |

- De regel `kommagetallen` van BENCH is een keten: elke bewerking wacht op de vorige. Die meet dus alleen de wachttijd, en die is per klok gelijk. Voor gewone code klopt het beeld "langzamer" niet, zie hieronder.

### Wat kosten kommagetallen, en remmen ze vQuake?

`pc/fpu.asm` als ROM in simulatie (`pc/bouw_dos.sh`), klokken van de processor per bewerking `[M]`:

| | LITE | Volledig |
|---|---|---|
| optelketen / maalketen | 3,0 / 5,2 | 3,0 / 5,0 |
| vier optellingen / vermenigvuldigingen naast elkaar, met `fxch` | 2,9 / 3,3 | 1,3 / 1,8 |
| inproduct van 3 | 30,7 | 9,8 |
| punt draaien en verschuiven (3 x 4) | 94,7 | 33,5 |
| delen, 64 / 24 bits | 74,6 / 32,6 | 20,6 / 14,6 |
| wortel, 24 bits | 32,6 | 19,5 |
| `fldcw`, per stuk | 19,3 | 18,2 |

- Een punt draaien duurt op de volledige z86 (57 MHz) dus 0,59 us, tegen 1,18 us op LITE (80 MHz): twee keer zo snel.
- vQuake geteld in QEMU met een eigen plugin, 320x200, starten en hele `timedemo demo1`: 2,25 miljard opdrachten, waarvan 13,8% x87 `[M]`. Op de kaart duurt de timedemo 44,4 s, dat is 2,53 miljard klokken.
- Bovengrens van de winst `[A]`, berekend als aantal keer klokken en zonder overlap, dus in het echt minder: optellen en vermenigvuldigen elk een klok korter samen 4,4%; `fldcw` (4,9 miljoen keer) helemaal gratis 3,5%; delen gratis 1,1%.
- `fldcw` is traag omdat de z86 er alles voor laat wachten (`serial_system` in `microcode/tools/xlat.py`).
- Drukste plekken: zie ronde 36.

## Ronde 36: wat vQuake nog meer remt

Geteld in QEMU met een eigen plugin, 320x200. De telling na de eerste 14 s is van het geheel afgetrokken; zo blijft alleen spelen over: 1,44 miljard opdrachten, 15,4% x87 `[M]`.

- De optellus op 1005229E (12,1% van de hele telling) draait alleen bij het opstarten: Quake loopt een keer vier maal door zijn geheugen. Voor de beelden per seconde maakt hij niet uit.
- De lus die de FIFO vult: 11,3% van de opdrachten tijdens het spelen. Op de volledige z86 kost een woord in simulatie 5,0 klokken; 44,1 miljoen woorden is ongeveer 9% van de 2,53 miljard klokken van de timedemo `[A]`
  (de telling heeft ook het opstarten). FIFOInFree lezen kost 21 klokken, eens per 30 woorden: ongeveer 1%.
- De routine die ruimte in de opdrachtbuffer reserveert (Speedy3D, 6A800): 11,4% van de opdrachten, 5,2 miljoen aanroepen van 38 opdrachten.
  `pc/vquake_ruimte.asm` doet de gewone weg in 17 en laat bijzondere gevallen aan de oude routine; `tools/vquake_snel.py` zet hem in de eigen kopie.
  Getoetst: oud en nieuw naast elkaar op 100.000 willekeurige buffers, 0 verschillen (57.568 gewoon, 27.136 bijzonder, 15.296 zonder ruimte); `timedemo demo1` loopt in QEMU door tot het eind. Op de kaart scheelt het maar ongeveer 1% (tabel hieronder); de schijf is `pc/dos/vquake_snel2.img`.
- Twee keer dezelfde demo geeft in QEMU geen gelijke FIFO-stroom, ook niet met hetzelfde programma. Zo vergelijken bewijst dus niets.

Op de kaart gemeten met dos7, 26 december 2026, elk een keer `[M]`:

| `timedemo demo1` | Oud (`vquake_snel.img`) | Met `vquake_ruimte.asm` |
|---|---|---|
| 320x200 | 44,5 s, 21,8 per seconde | 44,0 s, 22,0 |
| 512x384 | 70,9 s, 13,7 | 70,2 s, 13,8 |
| 640x480 | 82,6 s, 11,7 | 82,0 s, 11,8 |

Waar de processor staat, 2.700 keer per seconde gelezen tijdens de demo (met `vquake_ruimte.asm`; zelfde beelden per seconde als zonder meting) `[M]`:

| Deel van de tijd | 320x200 | 640x480 |
|---|---|---|
| wachten op FIFOInFree | 13,2% (Vérité daarvan bezig: 79%) | 25,3% (85%) |
| woorden naar de FIFO | 5,9% | 7,1% |
| reserveren in de opdrachtbuffer | 1,8% | 1,1% |
| rekenen en de rest | 80,8% (Vérité daarvan bezig: 21%) | 67,6% (23%) |

- De processor en de Vérité werken dus vooral om de beurt: terwijl de processor rekent staat de Vérité meestal stil, en terwijl de Vérité tekent wacht de processor vaak op plaats in de FIFO van 32 woorden.
- Een lange wachtrij in blok-RAM voor de FIFO zou ze tegelijk laten werken. Als alle wachttijd verdwijnt waarin de Vérité bezig is, wordt vQuake hooguit 1,12 keer (320x200) en 1,27 keer (640x480) zo snel `[A]`; in het echt minder.
  Gebouwd in ronde 37; daar staat ook waarom FIFOInFree niet zomaar 32 mag blijven melden.

## Ronde 37: een lange wachtrij voor de FIFO

De echte chip heeft dit niet. `pc/vrt_host.sv` met `RIJ` > 0 zet een wachtrij van 2^RIJ woorden in blok-RAM voor de FIFO van 32; met `RIJ` = 0 is alles als voorheen. Het bord gebruikt `RIJ` = 15 (32768 woorden).

- FIFOInFree geeft 32 alleen als rij en FIFO leeg zijn, anders hooguit 31. Op de chip betekent 32 "alles opgehaald", en `pc/demo.asm` wacht daarop. Bij minder dan 32 plaatsen in de rij klopt het getal gewoon.
- vQuake schrijft tijdens het spelen texturen en het laadicoon rechtstreeks in het kaartgeheugen, zonder iets te controleren. Daarom wachten het geheugenvenster en schrijven naar SysStatus en de beeldregisters tot de rij leeg is.
  Er lopen dan net als op de chip hooguit 32 woorden achter. Het wachten stopt als de kern stilstaat, of als er 2^20 cycli (10 ms) niets uit de rij gaat; anders kan de pc vastlopen op een kern die zelf op het geheugen wacht.
- Status en `stil` tellen de rij mee. SoftReset maakt hem leeg. Status 12 van het bord geeft het aantal woorden in de rij.
- vQuake stuurt ongeveer 33.000 woorden per beeld op 320x200 (32 miljoen woorden over 969 beelden, geteld in QEMU). Uit de monsters van ronde 36 berekend `[A]`: 8192 woorden maakt 640x480 hooguit 1,20 keer zo snel, 16384 1,30, 32768 1,34; langer helpt niet.
  Dat model is te gunstig: het haalt al het wachten weg, ook als de Vérité dan niets deed.
- Getoetst in simulatie `[M]`: twee opnamen van 4 miljoen regels uit vQuake (320x200 en 640x480), zonder rij, met 8192 en met 32768 woorden: het geheugen is na afloop byte voor byte gelijk, 0 fout.
  De hele pc met de volledige z86 en de rij haalt de dertien onderdelen van `pc/test_dos.asm` en de opstartsector van de ROM. `tests/pc_test.py` toetst volgorde, FIFOInFree, een kern die niets ophaalt en SoftReset.
- Wachten op de FIFO in simulatie, met nagebootste rekentijd (600.000 regels, geheugenmodel sneller dan DDR4) `[M]`: op 320x200 van 11,6 naar 0,1 miljoen cycli (84,6 naar 73,1 miljoen in totaal), op 640x480 van 4,5 miljoen naar 0 (54,4 naar 49,9).
  De rekentijd is geschat; dit laat zien dat het wachten verdwijnt, niet hoeveel beelden per seconde de kaart haalt.
- Synthese `[M]`: `verite_1768_dos8.rbf` (md5 55e99aae393c238255fff3e99df08e36), z86 op 57 MHz, SEED 3. Timing gehaald in alle hoeken: krapste setup 0,125 ns (processorklok), krapste hold 0,013 ns.
  281.454 ALM's (66%) en 1.091 RAM-blokken (40%; dos7 38%). Geladen op 26 dec 2026.
- Op de kaart `[M]`: geheugentoets 0 fout op beide kanalen, 0 pariteitsfouten, de dertien DOS-onderdelen, het logboek en het VGA-beeld goed. Schijf `vquake_snel.img`, timedemo `demo1` (969 beelden), elke stand één keer gemeten:

| Stand | dos7 (zonder rij) | dos8 (met rij) | Verhouding |
|---|---|---|---|
| 320x200 | 44,5 s, 21,8 beelden/s | 39,4 s, 24,6 | 1,13 |
| 512x384 | 70,9 s, 13,7 | 56,4 s, 17,2 | 1,26 |
| 640x480 | 82,6 s, 11,7 | 64,3 s, 15,1 | 1,28 |

  Dat is ongeveer de bovengrens uit het profiel van ronde 36 (1,12 en 1,27); het verschil valt binnen de onzekerheid van de monsters `[A]`. Er is dus vrijwel niets meer te halen bij de FIFO; wat overblijft is vooral rekenwerk van de processor `[A]`.

## Ronde 38: waar de processor zijn tijd laat, een snellere brug en een instelbare klok

Gemeten in simulatie `[M]`: de volledige z86 (v0.2) met twee momentopnamen uit de timedemo van vQuake (320x200, 12 en 20 s in het spel), telkens 700.000 opdrachten na 500.000 opdrachten inloop.
De Vérité neemt in dit model alles meteen op; alleen het rekenwerk en de brug tellen dus mee. Kolommen: klokken voor opname 12 en 20.

| Variant | Opname 12 | Opname 20 | Winst |
|---|---|---|---|
| zoals dos8 | 1.165.526 | 1.030.478 | |
| geheugen antwoordt in 2 in plaats van 11 klokken | 1.138.616 | 1.022.783 | 2,3% / 0,7% |
| datacache 32 KB | 1.168.886 | 1.035.695 | geen |
| opdrachtcache 32 KB | 1.225.067 | 1.084.911 | 5% trager |
| L2 van 2 MB | 1.161.178 | 1.022.288 | 0,4% / 0,8% |
| 24 wachtplaatsen voor opdrachten | 1.166.868 | 1.032.435 | geen |
| sprongtabel vier keer zo groot | 1.164.319 | 1.029.593 | 0,1% |
| **brug met acht plaatsen (gebouwd)** | 1.146.935 | 984.105 | 1,6% / 4,5% |

- De processor doet 1,4 tot 1,7 klok per opdracht. Grotere caches, tabellen en wachtplaatsen lossen niets op; die varianten zijn niet gebouwd.
- Brug (`pc/pc_dos.sv`): schrijven naar een PCI-kaart ging één opdracht tegelijk over de klokgrens. Nu staan er acht in een rij, op volgorde; lezen wacht nog steeds op alles ervoor.
- Klok: `pc/pc_pll.py` maakt vier klokken, 57, 63,3, 71,25 en 76 MHz bij `klok=57`. `pc/klokkies.sv` kiest er een zonder halve pulsen, alleen als de pc uit staat; de tijdklokken schuiven mee.
  `tools/dos1768.py ... --stand 0..3`; opdracht 13 bits 2:1, terug te lezen in status 9 bits 3:2. Quartus toetst alleen stand 0. Stand 1 tot 3 is overklokken: of dat goed gaat, moet per kaart blijken `[A]`.
- Toetsen: `tests/pc_test.py` wisselt 400 keer op willekeurige momenten van klok en kijkt naar te korte pulsen en de juiste snelheid.
- De hele pc met de volledige z86, de nieuwe brug en de Vérité haalt in simulatie de dertien onderdelen van `pc/test_dos.asm`, de deelproef en de opstartsector van de ROM, met snel en met langzaam geheugen `[M]`.
- Synthese (`verite_1768_dos9.rbf`): timing gehaald, 0,465 ns over op de processorklok (57 MHz), 282.381 ALM's (66%), 1.091 geheugenblokken (40%).
- Op de kaart `[M]`: beide DDR4-kanalen zonder fouten, en op elke stand twee keer (stand 0 een keer) alle onderdelen van `dos1768.py toets` goed. `timedemo demo1`, 969 beelden, een keer per stand, beelden per seconde:

| Stand | Klok | 320x200 | 512x384 | 640x480 |
|---|---|---|---|---|
| dos8 | 57 MHz | 24,6 | 17,2 | 15,1 |
| 0 | 57 MHz | 24,8 | 17,3 | 15,2 |
| 1 | 63,3 MHz | 27,3 | | 16,6 |
| 2 | 71,25 MHz | 30,4 | | 18,2 |
| 3 | 76 MHz | 32,2 | | 19,1 |

- De snellere brug scheelt op de kaart dus maar ongeveer 1%, minder dan in de simulatie. De winst komt van de klok: stand 3 is 30% (320x200) en 26% (640x480) sneller dan stand 0.
- Stand 1 tot 3 werkten in deze korte proef (per stand ongeveer vier minuten). Een lange duurproef is niet gedaan, dus of ze altijd goed blijven gaan is niet bekend `[A]`. De standaard blijft stand 0.

## Ronde 39: vQuake onder water

De gebruiker zag dat vQuake op de kaart soepel loopt, ook op 800x600, maar onder water traag wordt.

- Wat vQuake doet `[M]` (uit de eigen kopie van het programma en de busstroom gelezen): het tekent het beeld eerst klein, linksboven in het gewone beeldgeheugen.
  Daarna rekt het dat op dezelfde plaats uit, van onder naar boven: per beeldregel één lijn met textuur (GL-opdracht 16) en twee sinussen op de processor. De microcode tekent zo'n lijn met een losse `draw4` per punt.
- Oorzaak van de traagheid `[M]`: bron en doel beginnen op hetzelfde adres. De regel van ronde 20 vindt dan dat ze elkaar raken, en elke `draw4` wachtte tot de vorige helemaal geschreven was: 61 klokken per punt.
  Eén beeld uitrekken op 640x480 kostte zo 17,2 miljoen klokken, 0,17 s op 100 MHz. De processor was hier dus niet de rem.
- Oplossing in `rtl/kleurpijp.sv`: bij hetzelfde beginadres en dezelfde regelbreedte telt de regel. Een texel wacht alleen als er nog punten onderweg zijn naar regels waar hij uit leest. Dan schrijft de pijplijn eerst alles weg en vergeet hij verouderde textuurwoorden.
  Geldt niet bij SwapUV, schrijven naar Z, 4 bits per texel, YUV of een textuur breder dan de regel; dan blijft de oude regel gelden.
- Uitkomst in simulatie `[M]`: hetzelfde stuk busstroom uit vQuake kost 3,1 in plaats van 17,2 miljoen klokken (5,6 keer zo snel), en het geheugen is na afloop byte voor byte gelijk. Het geheugenmodel is daar sneller dan het DDR4 van de kaart.
- Toets `textuur_op_zijn_plaats` in `tests/rtl_tests.py`: losse pixels die vaak uit een net geschreven regel lezen, bit voor bit tegen vemu. Zonder de regelcontrole faalt hij.
- Synthese (`verite_1768_dos10.rbf`, ook met de brug en de klok van ronde 38): timing gehaald, 0,365 ns over op de processorklok, 282.213 ALM's (66%).
- Op de kaart `[M]`, 57 MHz, `timedemo demo1`, een keer per stand, beelden per seconde. "Golvend" is een eigen kopie van vQuake met één byte anders, zodat het beeld de hele demo golft:

| | 320x200 | 640x480 |
|---|---|---|
| golvend, dos9 | 17,9 | 5,5 |
| golvend, dos10 | 23,0 | 15,4 |
| gewoon, dos9 en dos10 | 24,8 | 15,2 |

- Op 640x480 is golvend nu even snel als gewoon: vQuake tekent het beeld dan kleiner en dat weegt op tegen het uitrekken.
- Op stand 3 (76 MHz, overklokt) haalt dos10 drie keer achter elkaar alle onderdelen van `dos1768.py toets`. Golvend 29,8 (320x200) en 17,3 (640x480), gewoon 32,2 en 19,1 beelden per seconde. Een lange duurproef is niet gedaan `[A]`; stand 1 en 2 zijn met dos10 niet getoetst.
- Hoe de echte chip dit oplost, is niet bekend `[A]`.

## Ronde 40: past een Voodoo 1 op de kaart?

Los onderzoek, 26 december 2026; niets hiervan zit in het ontwerp of op de kaart. Bron: [zSST](https://github.com/nand2mario/zSST) (f0d0e79, Apache-2.0), een Voodoo 1 (SST-1) in SystemVerilog, niet meegeleverd.
Nagebouwd met `fpga1768/proef_zsst.py <map zSST> <uitvoermap> [periode in ns] [tabel]`; dat zet alle aansluitingen op schuifregisters en meet alleen klok en ruimte `[M]`.

| Proef | ALM's | M20K | DSP | Haalbare klok |
|---|---|---|---|---|
| zoals hij is, doel 100 MHz | 35.688 (8%) | 56 | 124 | 26,9 MHz |
| met tabel, doel 50 MHz | 27.925 (7%) | 56 | 97 | 65,7 MHz, timing gehaald |
| met tabel, doel 71 MHz | 27.975 (7%) | 56 | 97 | 69,0 MHz, net niet gehaald |

- De rem was de grootte van de kleinere textuurlagen: negen vermenigvuldigingen achter elkaar in een klok, in `sst1_texture_layout` en `sst1_texture_address`. De uitkomst hangt van tien bits af en staat nu in een vaste tabel.
- Toets `fpga1768/tb_zsst_tabel.sv`: beide blokken voor en na de wijziging, 800.000 willekeurige gevallen, 0 verschil; met een expres ingebouwde fout wel verschillen `[M]`.
- Daarna zitten de langste paden bij het bilineaire filter (69 MHz) en de prestatietellers, die we niet nodig hebben (4.600 ALM's in de eerste proef).
- De echte Voodoo 1 liep op 50 MHz `[B]`. De eigen toets van zSST (`make test`) slaagt, maar kijkt alleen naar registers en opdrachten. Beelden zijn nog niet getoetst.
- Nog te doen voor een werkende kaart: een tweede PCI-kaart in `pc/pc_dos.sv`, geheugen in DDR4 (4 MB beeld en textuur), eigen beelduitvoer, en overschakelen tussen VGA en Voodoo. Of de timing blijft kloppen naast de z86 is niet bekend `[A]`.

## Ronde 41: een Voodoo 1 naast de Vérité, in simulatie

26 december 2026. Alleen in simulatie: geen synthese, niets op de kaart. De chip is zSST uit ronde 40, ongewijzigd en niet meegeleverd.

![het proefbeeld](docs/demo_voodoo.png)

- `pc/voodoo_host.sv` is alles rond de chip: PCI-configuratie (121A:0001, apparaat 10, één venster van 16 MB, initEnable op 0x40 `[B]`), een rij van 16 opdrachten naar de klok van de Voodoo, een geheugenbrug van 128 naar 64 bits, een eigen beeldstraal voor de terugslag, en de stand van het zichtbare beeld.
  `pc/voodoo.sv` knoopt daar zSST aan. Versie en klasse in de PCI-configuratie zijn `[A]`.
- Twee kaarten op één bus: de Voodoo zegt met `mijn` dat een opdracht voor hem is, de Vérité krijgt die dan niet te zien. Het adresvenster van de kaarten in `pc/pc_dos.sv` is dan 64 MB (`PCI` = 2); met één kaart verandert er niets.
- Lezen en schrijven van het geheugen gaan door dezelfde rij. Daarom mag `memory_writes_idle` van zSST altijd 1 zijn: een leesactie ziet alles wat ervoor geschreven is.
- De vier punten van een geheugenwoord staan andersom dan zSST ze aanbiedt, zodat onze beelduitvoer (565) ze kan lezen; zie ronde 42.
- Proefbeeld: een driehoek met textuur in perspectief, waar een driehoek met kleurverloop half achter zit (`tools/voodoo_demo.py`, met een eigen rekenmodel in Python). Uitkomst `[M]`: van de 307.200 punten weet het model er 288.746 zeker, en die zijn alle gelijk.
  De overige 18.454 liggen op een rand van een driehoek of een textuurvak; daarvan is alleen gekeken of ze geschreven zijn. Kantlijnen, bilineair filter, mist, menging en de kleinere textuurlagen zijn dus niet getoetst.
- Hetzelfde beeld komt eruit via de bus zonder processor (chip op 52 en 70 MHz) en via `pc/voodoo_demo.asm` op de hele pc (z86, chip op 54 MHz), met en zonder Vérité ernaast.
- zSST rekent kleur, diepte en textuur uit in het midden van een punt `[M]`. Of de echte Voodoo 1 dat zonder extra instelling ook deed, is niet nagegaan `[A]`.
- Afwijking in zSST `[M]`: bij het beeldvenster (`lfbMode`) betekent "voorste" altijd geheugenbeeld 0, ook na een beeldwissel; bij driehoeken wisselt het wel mee. Het venster hoort mee te wisselen; hersteld in ronde 45. Programma's die rechtstreeks in het beeld schrijven, kunnen daardoor in het verkeerde beeld terechtkomen.
- De gammatabel van de Voodoo wordt overgeslagen; sinds ronde 45 niet meer.

## Ronde 42: beelduitvoer van de Voodoo, in simulatie

26 december 2026. Macro `VOODOO` in `fpga1768/verite_1768.sv`, bovenop `DOS` en `VRTPCI`. Geen synthese, niets op de kaart.

- Beeldkeuze: Voodoo, anders Vérité, anders VGA. De Voodoo gaat voor zodra een programma hem de monitor geeft (fbiInit0 bit 0, geen blanking, maat ingesteld) en geeft hem terug als dat bit laag wordt.
  Encoder, status 6 (adres) en status 11 (maat, nummer) volgen de keuze. Status 11 bit 48 is ook bij de Voodoo hoog; het hostprogramma kijkt dan al naar het adres, dus de livepagina hoeft naar verwachting niet te veranderen `[A]`. Bit 49 zegt dat het de Voodoo is, status 10 geeft versie 4.
- Geheugen: 8 MB in kanaal 1 vanaf 24 MB (beeld en diepte 4 MB, textuur 4 MB). Voorrang: brug, pc, Vérité, en daarna om de beurt de Voodoo en de encoder. De chip loopt op de halve klok, 50 MHz.
- Wisselen zonder scheuren: de Voodoo wisselt op zijn eigen klok. Vlak voor de terugslag vraagt zijn straal toestemming; die komt pas als de encoder klaar is met lezen. Van de toestemming tot het nieuwe adres er is (hooguit een microseconde op 50 MHz) begint de encoder niet.
  Vraagt een programma een wissel zonder te wachten op de terugslag, dan gaat die meteen en kan een beeld wel scheuren.
- Toetsen `[M]`:
  - `tb_voodoo_host.sv` (in `make voodoo-test`): een lezer die vaak juist tijdens een wissel wil beginnen, vier klokverhoudingen, geen wissel tijdens het lezen en steeds het goede adres. Zonder het wachten van de straal of van de lezer faalt hij.
  - Het hele bord via JTAG (`tb_1768dos` met `+voodoo`): VGA, dan Voodoo, dan weer VGA. Vier beelden gecomprimeerd, drie daarvan terwijl elke terugslag een wissel klaarstond: geen wissel tijdens het lezen. Dat de encoder moest wachten, kwam in die proef niet voor; dat geval zit alleen in de losse toets.
    Met `stop` expres los wisselt hij 18 keer tijdens het lezen en keurt de toets het bord af.
  - Het beeld dat de encoder leest is gelijk aan het rekenmodel (zelfde 288.746 punten), na JPEG 29,4 dB (25.662 bytes).
  - Hetzelfde bord zonder Voodoo (`VRTPCI`) slaagt nog voor alle onderdelen.
- De synthese staat in ronde 43. Nog te doen: een ROM of driver die het venster een adres geeft, en een echt programma. De gammatabel ontbreekt nog `[A]`.

## Ronde 43: synthese met de Voodoo erbij

26 december 2026. Alles samen in één ontwerp: de volledige z86 op 57 MHz, VGA, de Vérité, de Voodoo op 50 MHz, twee kanalen DDR4 en de encoder. Het draait op de kaart.

- `pc/quartus.py ... vrt vol voodoo=<map zSST>` maakt het project. De vertaling van zSST voor Quartus en de tabel uit ronde 40 komen uit `fpga1768/proef_zsst.py`; zSST zelf wordt niet meegeleverd.
  Die vertaalde bron geeft in simulatie (52 en 70 MHz) hetzelfde proefbeeld: 0 van de 288.746 punten verschil `[M]`.
- `pc/voodoo.sdc` legt de klok van de Voodoo vast en begrenst de overgangen naar de andere klok.
- Uitslag `[M]`, twee pogingen met een andere beginwaarde (SEED):

| | dos10 (zonder Voodoo) | SEED 2 | SEED 3 |
|---|---|---|---|
| ALM's | 282.213 (66%) | 303.267 (71%) | 303.283 (71%) |
| processorklok, over | 0,365 ns | **-0,126 ns** | 0,882 ns |
| 100 MHz, over | 0,555 ns | 0,651 ns | 0,638 ns |
| Voodoo-klok (50 MHz), over | | 3,899 ns | 3,896 ns |

- SEED 3 haalt alles, ook hold, recovery, removal en pulsbreedte: `fpga1768/uit/verite_1768_dos11.rbf`. SEED 2 valt af. De krapste setup van SEED 3 zit bij de DDR4-regelaar (0,217 ns).
- Overgangen tussen de klokken bij SEED 3 `[M]`: de bits van de tellers komen binnen 0,42 ns van elkaar aan (5 mag), de beeldstand is hooguit 2,3 ns onderweg (8 mag).
  De regel voor het teruggelezen woord (`v_q` naar `b_rd`) past Quartus niet toe ("No path was found"), hoewel de 32 paden er zijn; waarom is niet uitgezocht. Los gemeten met `report_path`: hooguit 5,63 ns (8 mag). Meet dit na bij elke nieuwe synthese.
- Synthese, plaatsen en bedraden duurden samen ruim 3 uur. De lange draden zijn op de drukste plek tot 156% gevraagd, tegen 140% bij dos10. Een andere beginwaarde kan dus net niet passen, zoals SEED 2.
- Op de kaart `[M]`: `tools/dos1768.py toets` slaagt op 57 en 76 MHz. `tools/dos1768.py voodoo` laat `pc/voodoo_demo.asm` op de kaart tekenen: 0 van de 288.746 punten verschil met het rekenmodel, 29,4 dB na de encoder en
  geen pariteitsfouten, twee keer op 57 MHz en een keer op 76 MHz (stand 3). Het programma schrijft zijn uitslag daarvoor ook op B9000.
  De allereerste keer telde kanaal 1 drie pariteitsfouten; sinds de toets ook het doelgebied van de encoder vooraf beschrijft, zijn het er nul. Waarschijnlijk was dat dus onbeschreven DDR4 `[A]`.
- vQuake is even snel als met dos10 `[M]`: 32,2 beelden per seconde op 320x200, stand 3 (timedemo demo1).
- Niet getoetst: omschakelen tussen Vérité en Voodoo, een echt 3Dfx-programma, en de stand 1 en 2 van de processorklok met dit bestand.

## Ronde 44: 128 MB en een adres voor de Voodoo

26 december 2026. Voorbereiding voor Quake op de Voodoo (QDOS, zie `docs/DOS_PLAN.md`). Op de kaart: zie ronde 45.

- `pc/pc_dos.sv` heeft een parameter `MB` (16, 32, 64 of 128; standaard 16). Het bord gebruikt 128. Geheugen en schijf liggen al ver genoeg uit elkaar (de schijf begint op 256 MB).
- De geheugenmaat in de CMOS (17/18, 30/31 en 34/35) komt niet uit wat wij vooraf invullen: de RTC van z86_pc geeft daar altijd waarden die bij zijn ingang `ram_size` horen. De eerste versie zette 35 zelf en
  leek te slagen, maar DOS had maar 16 MB gezien. Dat viel op doordat een proef met 128 MB precies evenveel cycli kostte als met 16 MB. De proeven tellen het geheugen nu na.
- `pc/vrtbios.asm` geeft de Voodoo (121A:0001) E2000000 als hij nog geen adres heeft, en zet zijn geheugen aan. Heeft de BIOS geen PCI, dan beschrijft de ROM ook eenmaal al het geheugen boven 16 MB, omdat
  onbeschreven DDR4 pariteitsfouten geeft; de host vult alleen de eerste 16 MB. `tools/dos1768.py start` toont en wist daarom na 20 seconden de tellers.
- Getoetst `[M]`: `pc/test_dos.asm` beproeft nu ook elke MB van 17 tot 127 (QEMU met 128 MB, de pc en het hele bord in Verilator; de host leest de woorden op 17 en 127 MB terug).
  Het wissen maakt in QEMU precies 16 tot 128 MB leeg en laat het woord eronder staan. `pc/rom_proef.asm` roept onze ROM aan op de z86 zelf: zeven keer OK met 16 en met 32 MB. Het wissen kostte
  14,7 miljoen cycli voor 16 MB; omgerekend zijn dat er 103 miljoen voor 112 MB, dus ongeveer 1,8 s op 57 MHz. FreeDOS start op de gesimuleerde z86 en `mem` meldt 131.072K, gelijk aan QEMU (zonder onze ROM; 34 minuten).
- QDOS (van derden, niet meegeleverd) start in QEMU met 128 MB met alle drie de tekenlagen (fxMesa, Mesa, Sage), laadt `pak0.pak` en `gl.dxe` en keert daarna zonder melding terug naar DOS. QEMU heeft geen Voodoo;
  dat hij daarom stopt ligt voor de hand: op de kaart, met Voodoo, start hij wel (ronde 45).

## Ronde 45: GLQuake op onze Voodoo, op de kaart

27 december 2026. Het ontwerp met 128 MB (ronde 44) staat op de kaart: `fpga1768/uit/verite_1768_dos12.rbf`. GLQuake (QDOS, van derden) speelt erop, in 640x480, met de Voodoo als videokaart.

- Synthese `[M]`: twee pogingen haalden allebei de timing. SEED 3: processorklok 0,601 ns over, 100 MHz 0,537 ns; SEED 4 (gekozen): 0,600 en 0,939 ns; 303.254 ALM's (71%). Het teruggelezen woord van de Voodoo is hooguit 3,44 ns onderweg (8 mag).
- Toetsen op de kaart `[M]`: `tools/dos1768.py toets` (ook elke MB van 17 tot 127) en `voodoo` slagen. De eerste keer telde kanaal 2 12 pariteitsfouten; daarna nul, ook na twee keer opnieuw laden en in alle spellen hieronder. Oorzaak niet gevonden;
  zie de uitleg bij `dos13` hieronder.
- Glide 3 vindt de kaart zonder hulp: FBI-revisie 2, 4 MB beeld, een TMU met 4 MB, ICS5342 als beeldchip. Tekenlaag: fxMesa. De demo's van Quake lopen door zonder zichtbare fouten.
- Snelheid `[M]`, elk een keer gemeten, `timedemo demo1` (969 beelden) in de console van het spel; `+timedemo` op de opdrachtregel doet bij QDOS niets:

| | beelden per seconde |
|---|---|
| GLQuake 640x480, stand 0 (57 MHz) | 10,8 |
| GLQuake 640x480, stand 3 (76 MHz) | 11,6 |
| GLQuake 640x480, stand 3, klein venster (`viewsize 30`) | 16,4 |
| vQuake 320x200 op de Vérité, stand 0, met hetzelfde ontwerp | 24,8 (gelijk aan dos9 en dos10) |

- Een 1,33 keer zo snelle processor geeft maar 8% winst. Het meeste wachten zit dus niet in het rekenen van de processor, maar in de Voodoo, zijn geheugen of de bus; welke van de drie is niet uitgezocht.
- **Hang bij een volgende start** `[M]`: GLQuake voor de tweede of latere keer starten zonder de pc uit te zetten gaf soms een zwart beeld (2 van de 5 keer). Achter het Voodoo-beeld drukt Glide dan eindeloos textuurblokken af (tot voorbij 2 miljard bytes).
  Glide meet de grootte van het textuurgeheugen met een punt in het voorste beeld dat het via het venster terugleest; in zSST is "voorste" bij het venster altijd beeld 0 (zie ronde 41), dus na een oneven aantal wissels leest hij het verkeerde beeld.
  `pc/zsst_herstel.py` laat het venster meewisselen; de bouwscripts en de toets passen dat vanzelf toe.
- **Te donker**: Glide zet de gammatabel op 1,70 (te zien in zijn logboek), en die sloegen we over. `pc/voodoo.sv` haalt nu steeds alle 64 kleurwaarden door de tabel van zSST en schrijft de uitkomst in een kleurtabel in `fpga1768/jpeg_enc.sv`.
  De encoder gebruikt hem alleen als het beeld van de Voodoo komt, en neemt nieuwe waarden alleen tussen twee beelden over. Het kost een extra klok in de pijplijn, geen snelheid.
- Toetsen `[M]`: `tests/jpeg_test.py` met de tabel aan en uit (kwaliteit gelijk aan libjpeg), en `tests/voodoo_test.py --zsst`: na een wissel leest het venster het zichtbare beeld als voorste, schrijven komt in het gekozen beeld, en de tabel komt over met de tussenwaarden.
- Heen en weer tussen de kaarten `[M]`: GLQuake, afsluiten, vQuake, afsluiten, GLQuake; het beeld volgt telkens, en DOS komt terug in tekst.
- **Met beide herstellingen op de kaart** `[M]`: `fpga1768/uit/verite_1768_dos13.rbf` (SEED 4; processorklok 0,576 ns over, 100 MHz 0,610 ns, 303.841 ALM's). Het teruggelezen woord is hooguit 1,58 ns onderweg en de gammatabel 6,34 ns (8 mag).
  SEED 6 haalt de timing ook, maar is niet geladen. `toets` en `voodoo` slagen (0 van 288.746 punten verschil, 29,3 dB). GLQuake startte 8 van de 8 keer goed, met vQuake ertussen; de hang is niet meer gezien. Het beeld is nu helder.
- **Pariteitsfouten na het laden** `[M]`: in de eerste ronde na het laden telde kanaal 2 er 7934 bij het opstarten, en daarna kanaal 1 369 en kanaal 2 6 in de spellen. Dezelfde start en spellen nog eens, zonder opnieuw te laden: overal nul.
  Dat past bij DDR4 dat na het laden nog nooit beschreven is (daar klopt de pariteit niet van). Tellingen direct na het laden zeggen dus niets; pas de tweede ronde telt.
- Snelheid met dos13 `[M]`, een keer gemeten: GLQuake 640x480 op stand 3 12,2 beelden per seconde (dos12: 11,6). De oorzaak van het kleine verschil is niet uitgezocht. vQuake is met dos13 alleen gestart, niet opnieuw gemeten.

## Ronde 46: wat GLQuake op de Voodoo afremt

27 december 2026, met `verite_1768_dos13.rbf`, stand 3, 640x480, `timedemo demo1`. Tijdens het spel zijn er 190.000 tot 265.000 steekproeven van de programmateller genomen (status 8) en teruggezocht in de bibliotheken `[M]`, elke meting een keer:

| ms per beeld | gewoon | zonder wachten op de terugslag | klein venster (`viewsize 30`) |
|---|---|---|---|
| wachten in de driehoekslus van Glide | 30,6 | 27,0 | 9,0 |
| rest van Glide | 14,5 | 13,5 | 14,4 |
| Mesa | 24,5 | 25,1 | 25,2 |
| Quake en het geluid | 12,2 | 11,9 | 12,2 |
| samen | 81,8 | 77,5 | 60,8 |
| beelden per seconde | 12,2 | 12,9 | 16,5 |

- **Oorzaak**: de processor staat 37% van de tijd stil in de lus die per driehoek de registers van de Voodoo vult, omdat de rijen naar de Voodoo vol zijn. Van processor tot chip zijn er 96 plaatsen (8 in de z86, 8 in `pc_dos`, 16 in `voodoo_host`, 64 in zSST),
  nog geen drie driehoeken van ongeveer 33 woorden. Met minder punten daalt alleen het wachten; het schrijven zelf is dus niet traag. De Vérité had hetzelfde (ronde 37). Tijdens het rekenen van Mesa en Quake kan de Voodoo daardoor ook niet vooruitwerken.
- Wachten op de terugslag (`FX_GLIDE_SWAPINTERVAL=0` zet het uit) kost 4,3 ms.
- zSST zelf, in simulatie op 50 MHz: 48 miljoen punten per seconde bij grote driehoeken met een rechte linkerkant, 24,8 met een schuine linkerkant. Hij loopt op elke lijn vanaf de linkerrand van het omhullende vlak, een klok per punt, ook buiten de driehoek.
  Kleine driehoeken (32 punten) halen 14 tot 19 miljoen; daar telt mee dat elke driehoek in het geheugen moet staan voor de volgende begint, en ook de tijd van het schrijven in de proef.
- **Grens**: zonder dat wachten blijft er 51 ms over, dus hooguit 19,6 beelden per seconde. Dat haalt een lange wachtrij alleen als de Voodoo zelf met een beeld in minder dan 51 ms klaar is; hoe lang hij over een beeld doet is niet gemeten `[A]`.
- Mogelijke verbeteringen: een lange wachtrij voor de Voodoo (blok-RAM genoeg); daarbij moet het statusregister buiten de rij om antwoord geven, met de wachtende opdrachten en wissels meegeteld, anders wacht elke statusvraag tot de rij leeg is. Daarna het zoeken naar de linkerkant overslaan.

## Ronde 47: een lange wachtrij voor de Voodoo

27 december 2026. Ronde 46 liet zien dat de processor 37% van de tijd op een volle rij wacht. `pc/voodoo_host.sv` heeft daarom nu een rij van 32.768 woorden (`LANG` = 15, blok-RAM) voor de korte rij die de klokgrens over gaat. zSST zelf is niet veranderd.

- **Status buiten de rij om.** Lezen van het statusregister antwoordt meteen; al het andere lezen loopt nog door de rij en ziet dus alles wat ervoor geschreven is. In de status:
  - bezig (bits 9:7) is 1 zolang er iets in de rij, onderweg of in de chip is, en nog 15 klokken daarna, omdat het bezig-bit van de chip later aankomt dan de teller van de rij;
  - wachtende wissels (30:28) tellen vanaf het schrijven van `swapbufferCMD` tot de chip gewisseld heeft, met 7 als hoogste. Is alles stil, dan gaat de telling naar nul, zodat een wissel die de chip negeert nooit blijft staan;
  - terugslag en zichtbaar beeld komen van de chip; de vrije plaats is 63 en FFFF zoals zSST ook meldt. Is de rij vol, dan is bits 5:0 nul en wacht de bus.
- **Configuratie wacht.** Schrijven in de PCI-configuratie van de Voodoo wacht tot de chip alles uit de rij heeft aangenomen. Anders gold een nieuwe initEnable al voor opdrachten die nog in de rij stonden.
- **Meten op de kaart**: status 13 = {klokken dat de Voodoo bezig is, klokken dat de bus op hem wacht}, status 14 = {woorden naar de Voodoo, woorden nu in de rij}. Alle tellers lopen rond.
- Toetsen `[M]`: `tests/voodoo_test.py` (Icarus, vier klokverhoudingen): 1003 woorden in de rij zonder wachten terwijl de chip niets aanneemt, status met drie wachtende wissels, een volle rij, volgorde zonder verlies of dubbel, wachten van de configuratie, en terug naar rust.
  Met zSST (52 en 70 MHz) en op het hele bord in Verilator: beeld gelijk aan het rekenmodel. De tijd per driehoek is gelijk aan die van ronde 46.
- De toets met zSST gaf eerst een fout: de testbank gaf het wachten op status op na 200.000 vragen, en die gaan nu veel sneller. De grens is nu een tijd.
- **Op de kaart** `[M]` (`verite_1768_dos14.rbf`, stand 3): GLQuake `timedemo demo1` 17,1 beelden per seconde (969 beelden in 56,8 s), was 12,2. Per beeld (58,6 ms) wacht de bus nog 9,9 ms op de Voodoo, was 30,6.
  De Voodoo is per beeld 54,0 ms bezig en krijgt ongeveer 44.500 woorden. Hij is nu dus zelf de rem, en de rij loopt geregeld vol (midden 23.400 woorden). Verder versnellen moet in het tekenen:
  zSST tekent een driehoek met een schuine linkerkant half zo snel (ronde 46).
- `toets` en `voodoo` van `tools/dos1768.py` slagen op de kaart, en GLQuake en vQuake starten om en om zonder hangen (9 starts in drie reeksen). Pariteitsfouten in kanaal 1: 934, 2 en 0 in drie opeenvolgende rondes zonder herladen; dat past bij lezen van nog nooit beschreven geheugen, zoals in ronde 45.

## Ronde 48: te vage texturen op de Voodoo

27 december 2026. De gebruiker zag dat texturen op de Voodoo minder scherp zijn. Dat klopt, en het ligt aan zSST (f0d0e79), niet aan de JPEG-encoder.

- **De fout** zit in de keuze van het textuurniveau (`tmu/sst1_tmu_front_staged.sv`). Niveau = log2(helling van S en T per punt) - log2(1/W) + bijstelling. Twee constanten waren verkeerd:
  - de helling staat er in het kwadraat, dus haar log2 moet door 2; er stond een deling door 4. MAME deelt door 2 `[B]`;
  - 1/W is 2.30, dus 1,0 staat op bit 30; er stond 29. Dat volgt ook uit zSST zelf: de deling van S/W door 1/W gaat van bit 30 uit.
- **Gevolg**: het niveau klopte niet, afhankelijk van afstand en richting. Uitgerekend voor een vloer in Quake: dichtbij en op middellange afstand ongeveer een niveau te hoog, dus een textuur die twee keer te grof is; ver weg scheelt het minder. In willekeurige gevallen tot 4 niveaus ernaast `[M]`.
- **Herstel** in `pc/zsst_herstel.py`, zonder zSST te wijzigen. De oude proefbeelden vingen dit niet, omdat ze maar een niveau gebruiken.
- **Toets** `[M]`: `tests/voodoo_test.py --niveau <map>` (`pc/tb_voodoo_lod.sv`) legt 3000 willekeurige hellingen naast de formule: grootste afwijking 0,007 niveau; zonder herstel (`oud`) 4,004, en dan faalt hij. Hij zit ook in `--zsst`.
  Het proefbeeld blijft gelijk aan het rekenmodel, ook op het hele bord. De tijd per driehoek van een niveau is gelijk gebleven.
- **Op de kaart** `[M]` (`verite_1768_dos15.rbf`, SEED 4: geen negatieve speling, k2 +0,232, k1 +0,309, pc-klok +0,479; 304.048 ALM's; brede leeslijn hooguit 1,61 ns): `toets` en `voodoo` slagen, en de texturen zijn zichtbaar scherper.
  GLQuake `timedemo demo1` op stand 3: 16,9 beelden per seconde (57,2 s), was 17,1. De Voodoo is 54,7 ms per beeld bezig (was 54,0): scherpere texturen kosten dus bijna niets.
  GLQuake en vQuake starten om en om zonder hangen (5 starts); pariteitsfouten in kanaal 1 na het laden 441, in de ronde daarna 0 in beide kanalen.
- Een crash in GLQuake die hierbij opviel, staat in ronde 49.

Uitslag van de synthese van ronde 47: SEED 4 haalt de timing niet (pc-klok -1,83 ns, 345 paden, vrijwel alle in de z86; ook k1 -0,18), SEED 6 wel (pc-klok +0,347, k2 +0,245, clk +0,634; 304.949 ALM's; het pad van de brede leeslijn hooguit 1,93 ns). Die is `verite_1768_dos14.rbf`: lange rij, nog zonder dit herstel.

## Ronde 49: vloeren die vaag bleven, en een crash door te weinig geheugen

27 december 2026. Na ronde 48 zag de gebruiker dat vloeren en alles dichtbij nog vaag waren.

**Vloeren.** Het niveau kwam uit de hellingen van S/W en T/W. Die veranderen op een schuin vlak ook doordat de afstand verandert: d(S/W) = W-deel x echte verandering + S x d(1/W). Dat tweede deel groeit met S, dus met de plek in het level.
Uitgerekend voor een vloer in Quake (60 tot 120 eenheden weg, 500 tot 2000 van de oorsprong): niveau 1 tot 4 waar 0 hoort, dus 2 tot 16 keer te grof. Bij een muur recht vooruit is d(1/W) nul.

- `pc/voodoo_lod.sv` berekent het niveau nu per punt na de deling, uit d(S/W) - S x d(1/W), met S en T zonder overloop. Het duurt vier klokken langer, maar er kan nog elke klok een punt in. `pc/zsst_herstel.py` sluit het aan.
- 86Box had dezelfde fout en trekt het deel nu ook af, per acht punten `[B]`. Of de echte Voodoo 1 dat deed is niet gevonden `[A]`: misschien was die op dit punt net zo vaag.
- Toets `[M]`: `tests/voodoo_test.py --niveau <map>` met 4000 punten, ver van de oorsprong en op schuine vlakken: grootste afwijking 0,011 niveau; met de berekening van ronde 48 (`oud`) 8, en dan faalt hij.
  Het proefbeeld is gelijk aan het rekenmodel (52 en 70 MHz, en op het hele bord), de gewone DOS-toets op het bord slaagt, en de tijd per driehoek is gelijk.
- Synthese: SEED 4 en 7 halen allebei de timing. Gekozen: SEED 7 (krapste +0,212 ns, pc-klok +0,676 ns, 304.124 ALM's, pad tussen de klokken van de Voodoo hooguit 1,12 ns): `fpga1768/uit/verite_1768_dos16.rbf`.
- Op de kaart `[M]` (27 dec 2026): op dezelfde plek in e1m1 zijn de voegen en stenen van de vloer nu te zien, waar eerst een vage vlek was. Vijf levels achter elkaar laden, timedemo `demo1` 16,9 beelden per seconde op stand 3 (gelijk aan dos15).
  Pariteitsfouten: na het laden 6524 en in de eerste ronde 6 in kanaal 2, in de ronde daarna 0 in beide kanalen. Met vQuake tussen twee keer GLQuake (3 starts, alle goed) 96 in kanaal 1 en 0 in kanaal 2; net als eerder waarschijnlijk onbeschreven DDR4 `[A]`.

**Crash.** `map e1m1` terwijl demo 1 loopt gaf steeds dezelfde leesfout op adres nul. Uitgezocht met de disassembly en een kopie van het hele geheugen (128 MB) na de crash `[M]`:

- De fout zit in `grTexDownloadMipMapLevel` van Glide: Mesa geeft een laag zonder gegevens (256x128, RGB565). In Mesa's opslag van een laag volgt op een mislukte geheugenaanvraag alleen "niet gelukt", zonder melding.
- Het geheugen was op: alles boven 48 MB was ongebruikt, hoewel de pc 128 MB heeft. Op de schijf stond CWSDPMI r1 uit 1995 (van de gewone Quake); bij QDOS hoort r7 uit 2010.
- Met `-heapsize 16384` (16 in plaats van 32 MB voor Quake zelf) laadt het level wel. Direct starten met `+map e1m1`, of eerst `map e1m2`, gaat ook goed.
- Opgelost door op `pc/dos/qdos.img` CWSDPMI r7 te zetten, die al bij QDOS zat. Daarmee laden e1m1, e1m2, e1m3, e1m4 en nog eens e1m1 achter elkaar vanuit de demo, met 32 MB voor Quake. Snelheid gelijk: 16,9 beelden per seconde.
  Waarom r1 niet verder komt is niet uitgezocht; dat r1 zelf de grens legt is afgeleid uit het verschil tussen beide `[A]`.
- vQuake en daarna GLQuake starten en stoppen goed, maar telden twee keer precies 1 pariteitsfout in kanaal 1 (videogeheugen). Kanaal 2, het geheugen van de pc, telt er nul. Waarschijnlijk leest vQuake een woord dat nooit beschreven is:
  het proefscript wist de 8 MB van de Vérité niet vooraf `[A]`.

## Ronde 50: scheurende en fletse beelden van de Voodoo

27 december 2026. De gebruiker vond het beeld van de Vérité mooier: de Voodoo is fletser en scheurt.

**Scheuren.** Na `swapbufferCMD` met wachten op de terugslag nam zSST de volgende driehoek al aan terwijl de wissel nog openstond. Die kwam dan in het beeld dat nog getoond moest worden. Opdrachten die op rust wachten (`fbzMode`, `fastfillCMD`)
wachten ook op de wissel; driehoeken niet. Met de lange wachtrij van ronde 47 staat de volgende driehoek bijna altijd al klaar.

- `pc/zsst_herstel.py` laat driehoeken en schrijven via het beeldvenster nu wachten tot de wissel gedaan is (`sst1_device.sv`).
- Toets `[M]`: `tests/voodoo_test.py --zsst <map>`: groen vlak, wissel, meteen een driehoek. Zonder herstel zijn 55.088 van de 76.800 woorden nog groen, met herstel allemaal. Met een tweede vlak in plaats van een driehoek ziet de toets de fout niet.
- De weg naar het scherm is nagelezen: de encoder houdt de wissel tegen zolang hij leest, en het kabelprogramma gebruikt twee stukken geheugen om en om. Daar is geen oorzaak gevonden.
- Synthese: SEED 7 haalt de timing (krapste +0,002 ns, een houdtijd; pc-klok +0,486 ns, 304.589 ALM's), SEED 4 niet (-0,492 ns). Het pad tussen de klokken van de Voodoo is 6,31 ns (8 mag). `fpga1768/uit/verite_1768_dos17.rbf`, op de kaart.
- Op de kaart `[M]`: 16,9 beelden per seconde op stand 3, even snel als zonder dit herstel. De levels e1m1 en e1m2 en de reeks GLQuake, vQuake, GLQuake gaan goed.
- De kapotte beelden die op de livepagina te zien waren hadden (ook) een andere oorzaak: zie ronde 51.

**Flets.** Glide zet zelf gamma 1,70 (ronde 45); vQuake laat de kleuren zoals ze zijn. Gemeten op beelden van de kaart, helderheid 0-255 op 1%, 50% en 99%: GLQuake 9, 51 en 93; vQuake 1, 15 en 67 (vergelijkbare plekken, niet hetzelfde beeld).
Omgerekend naar gamma 1,3 geeft GLQuake 3, 31 en 68, en naar 1,0 geeft hij 1, 17 en 46. `SST_GAMMA` staat als naam in Glide, maar doet op de kaart niets, ook niet samen met `SST_RGAMMA`, `SST_GGAMMA` en `SST_BGAMMA` `[M]`; waarom is niet uitgezocht. QDOS meldt zelf "gamma adjustment not available".
Wat wel werkt is de optie `-gamma 1.31` (1,7 / 1,3) van QDOS, die het palet van de texturen aanpast; hij staat nu in `GLQ.BAT`. Begin van e1m1 `[M]`: van 6, 58 en 117 naar 2, 40 en 94; omgerekend naar gamma 1,3 zou het 2, 37 en 92 zijn.


## Ronde 51: kapotte beelden door de JPEG-encoder

28 december 2026. Bij het toetsen van `verite_1768_dos17.rbf` waren 2 van 16 beelden uit een lopende demo halverwege stuk: de rest van het beeld 16 punten verschoven en in een verkeerde kleur, ook de statusbalk. Dat is geen scheur maar schade in de JPEG-stroom.

- Tweemaal uitlezen geeft 60 van de 60 keer dezelfde bytes, dus het is niet de kabel. Met het spel op pauze is hetzelfde beeld 300 keer gecodeerd: vijf stromen weken af `[M]`. In alle vier de afwijkende soorten ontbreekt precies het teken van de laatste coëfficiënt van een blok (plaats 63).
- Oorzaak: `fpga1768/jpeg_enc.sv` gaf de buffer van een blok vrij zodra dat laatste teken de codering in ging; de waarde werd pas een stap later gelezen. Staat de codering dan lang stil omdat het geheugen bezet is, dan heeft het volgende blok de waarde overschreven. Is die nul, dan valt het teken weg.
  De fout is niet van de Voodoo en kan ook bij vQuake optreden; of dat gebeurde is niet gemeten.
- Herstel in RTL: de buffer komt een stap later vrij (`los`). Zit nog niet in een versie voor de kaart; komt mee met de volgende synthese.
- Herstel zonder synthese: `mjpeg.kwant_opdrachten` zet de laatste coëfficiënt standaard op nul, dan komt het gevaarlijke geval niet voor. Kost alleen het allerfijnste detail. Met `heel=True` blijft hij staan (voor de toets).
- Op de kaart met het herstel in de host `[M]`: 600 van de 600 stilstaande beelden gelijk, en 0 van de 200 bewegende beelden stuk.
- Toets: `tests/jpeg_test.py`, twee gevallen "haperend geheugen" (`+hort` in `fpga1768/tb_jpeg.sv`). De oude encoder faalt daarop (8,8 en 9,8 dB), de nieuwe haalt 43,3 en 40,7 dB. `make bord-test` en `make dos-test` slagen.


## Ronde 52: Sound Blaster 16

28 december 2026. De DOS-pc heeft een geluidskaart (parameter `GELUID` van `pc/pc_dos.sv`, macro `GELUID` op het bord). De SB16, de OPL3 en de DMA-regelaar komen uit z86_pc (niet meegeleverd); `pc/geluid.sv` is wat eromheen zit. Hij draait op de kaart (`verite_1768_dos18.rbf`), zie onderaan.

- **Aansluiting.** Poorten 220-22F en 388-38B, IRQ 5 (7 en 10 via de menger), DMA 1 en 5. De DMA gebruikt de ingang van de z86 die zijn caches kent, dus er is geen eigen weg naar het geheugen en oude gegevens uit een cache kunnen niet klinken.
  Een 8-bits kanaal werkt pas als kanaal 4 openstaat; dat doet de BIOS (gezien in `boot0.rom`), een eigen ROM moet het zelf doen. QEMU let daar niet op.
- **Vaste 44100 Hz.** Alles wordt gemengd (volumes van de menger, 2 dB per stap; luidspreker van de PIT erbij) en gaat als paren van 16 bits per 64 bytes naar een ring van 256 KB op FF00000 in kanaal 2: 1,5 seconde. De sterkte van de luidspreker is gekozen `[A]`.
  Bas, hoge tonen en versterking van de menger doen niets. Opnemen geeft een vast patroon: er is geen ingang.
- **Geen dubbele monsters.** De DMA brengt een monster telkens iets eerder of later. Valt dat samen met onze tik, dan zou er bij 44100 Hz steeds een monster dubbel zijn of ontbreken (in de bordsimulatie 95 van de 2047). Onze tik schuift dan een kwart op,
  om en om eerder en later, zodat het gemiddelde tempo gelijk blijft. Daarna hoogstens een dubbel monster per begin.
- **OPL3.** Hij loopt op 25 MHz in plaats van 24,576; met 503 in plaats van 494 klokken per monster is dat 49701,8 Hz. Naar 44100 Hz met een rechte lijn tussen twee monsters: de ruis boven 5 kHz zakt bij de proeftoon van -37 naar -53 dB.
  Hersteld in de kopie (`pc/geluid_herstel.py`): de eerste lezing van 388 na een schrijf naar 389 gaf FF, omdat het antwoord bij het vorige adres hoorde.
- **Naar de browser.** Status 15 is {regels tot nu toe, tot waar er beweging is}, status 10 heeft bit 8. `vrtjtag` stuurt met vlag 2 van `v` de nieuwe regels achter elk beeld aan, met hun nummer; stilte gaat er niet over. De pagina haalt ze op `/geluid`
  en geeft elk stuk zijn plaats in de tijd, 0,08 s vooruit en bij haperen meer `[A]`. Vol geluid kost 176 KB/s van de ongeveer 1668 KB/s van de kabel. Wat het in beelden per seconde kost staat onderaan.
- **Getoetst.** `pc/geluid.asm` doet zes dingen en is zelf getoetst in QEMU. In de hele pc en op het hele bord (via JTAG uit de ring gelezen) klopt elk monster van de 8-bits en 16-bits proef.
  `make geluid-test`, en `tests/geluid_test.py --kaart <map z86_pc>` met twaalf beginmomenten: 48 toetsen.
- **Synthese.** 312.486 ALM's (73%), 1277 blokken geheugen, 177 DSP's. Seed 7 mist de timing op een pad: -0,025 ns op de processorklok (57 MHz), alleen in het langzame model bij 100 graden (bij 0 graden +0,52), van de opslagrij naar `dirty_line_count_q` in de datacache van de z86.
  Op verzoek van de gebruiker toch op de kaart gezet; andere seeds lopen nog.
- **Op de kaart** `[M]` (28 dec 2026): `dos1768.py geluid` (nieuw: draait `pc/geluid.asm` en haalt het geluid over de kabel) klopt op stand 0 drie keer achter elkaar en op stand 3 een keer, elk monster; `toets` en `voodoo` slagen ook op stand 3.
  De opdracht vraagt eerst een keer voordat de pc aangaat, want `vrtjtag` telt vanaf de eerste vraag.
- **Hangende noot.** Een herstart van de pc wist de registers van de OPL3 niet zichtbaar goed: een klinkende noot bleef staan (sterkte 50 na uitzetten in een uitstervende toon), omdat het niveau van de omhullende bewaard blijft en de uitsterfsnelheid dan nul kan zijn.
  Onze ROM (`pc/vrtbios.asm`) zet bij elke start alle noten los, de uitsterftijd op de snelste en de toonhoogte op nul. Een OPL die ooit speelde geeft in rust 0 of -2, onhoorbaar; met toonhoogte nul verandert dat niet meer en gaat er dus ook niets over de kabel.
- **Snelheid** `[M]`, GLQuake `timedemo demo1`, 640x480, stand 3, terwijl beeld en geluid over de kabel gaan, twee keer gemeten met dezelfde uitslag: 16,6 beelden per seconde met geluid (16 bits stereo, 11025 Hz via DMA 5) en 16,9 met `-nosound`.
  Over de kabel komen er dan 14,7 tot 14,9 en 15,0 tot 15,1 beelden per seconde. `GLQ.BAT` op `qdos.img` zet nu `BLASTER` en laat `-nosound` weg; `GLQ -nosound` kan nog steeds.
- Pariteitsfouten tijdens geluid (ongeveer 4 per 1,5 s) kwamen van de regel na de ring, die vooruit gelezen wordt en nooit beschreven was; `dos1768.py` beschrijft hem nu. Zonder geluid waren het er 0.

## Ronde 53: Quake op een RISC-V, met de Vérité als tekenaar

28 december 2026. In `riscv/` draaien Quake en GLQuake (bron van id Software, niet meegeleverd) op een kale rv32imfd in QEMU, zonder besturingssysteem. Uitleg: `docs/RISCV.md`.

- **Tekenlaag** (`riscv/gl_verite.c`): transformeren, afknippen tegen zes vlakken, achterkanten weg, en elke veelhoek als waaier naar V2000GL.UC: formaat 19 (x y z u v q) of 21 (r a g b x y z u v q), vervolg met woord 49.
  De microcode vermenigvuldigt zelf u en v met q; hele herhalingen van de textuur gaan er per veelhoek af, zodat de vaste komma niet overloopt. `[S]` voor de registers, de rest eerder afgeleid (ronde 3 en 4).
- **Lichtkaart**: 8 bits helderheid (SrcFmt 2), gemengd met Blend0 × bron + (1 − bronkleur) × doel, dus factoren 6 en 1. Alfatest via TranspReject met spr 29 = 0xAA (GLQuake wil > 0,666).
- **Bilineair**: de tekenlaag trekt een halve texel af, want de engine verschuift zelf niet `[A]`, zoals bij DDScale.
- **Niveau per veelhoek**: de Vérité kent geen niveaus. Grover zolang het vlak in de textuur meer dan 2,5 keer dat op het scherm is `[A]`; kleiner dan 8 x 8 wordt niet bewaard.
- **Gemeten** `[M]`, `timedemo demo1`: 1,29, 1,34 en 1,37 miljoen instructies per beeld op 320x200, 512x384 en 640x480, tegen 3,1, 7,6 en 11,0 als de processor zelf tekent. Per beeld 21.400 woorden, 1.147 driehoeken, 1,03 miljoen beeldpunten.
  Van de instructies zit 32% in `glVertex3f` en 21% in `veelhoek`; dubbele precisie is samen nog geen 2%.
- **RTL** `[M]`: een beeld van 320x200 (7.361 woorden, 469 keer `tri`, 245.888 beeldpunten zonder het wissen) is byte voor byte gelijk aan vemu en kost 912.051 cycli met geheugen dat meteen antwoordt, 959.633 met blok-RAM (`riscv/beeld_rtl.py`).
  Hetzelfde beeld op 640x480 (8.308 woorden, 1.341.521 beeldpunten) kost 4.698.639 cycli en is ook gelijk. Dat is 3,7 en 3,5 cycli per beeldpunt; een gemiddeld beeld van 640x480 komt zo op ongeveer 28 per seconde bij 100 MHz `[A]`. De Vérité is daar dus de rem, niet de processor.
- **QEMU 11.2**: `rdinstreth` geeft de onderste helft van de teller terug; `bord_tel()` houdt het overlopen daarom zelf bij `[M]`.
- **vemu**: `--mem N` geeft 1 tot 16 MB kaartgeheugen (was altijd 4).
- **Nog niet**: invoer, geluid, en wachten op de Vérité voordat een lichtkaart wordt overschreven.

## Ronde 54: een RISC-V-kern, en GLQuake voor DOS
- **Kern**: VexiiRiscv (MIT), rv32imfd, 16 + 16 KB cache, AXI4. Quake op de Verilog in Verilator (`riscv/sim_kern.cpp`), 20 beelden vanaf beeld 11 van `demo1`, elk 1/60 s speltijd: controlegetal f6a69c26, gelijk aan QEMU `[M]`.
  Enkel 3,453 klokslagen per instructie, 169 MHz, 6.284 ALM's; dubbel 1,586, 151 MHz, 9.579 ALM's `[M]` (10AXF40AA, eis 7 ns, een zaad, alleen de kern). Geheugen: eerste woord na 30 klokslagen, daarna elke klokslag 8 bytes.
- **GLQuake voor DOS** (`pc/quake/`): draait in QEMU met vemu als kaart en V2000GL.UC, in 320x200, 512x384, 640x480 en 800x600 `[M]`, ook met de Sound Blaster van QEMU. `timedemo demo1` loopt in 320x200 en 640x480 tot het eind (969 beelden).
  Per beeld op 640x480: 21.814 woorden, 998 driehoeken, 0,94 miljoen beeldpunten, 9 kB textuur, 703 keer FIFOInFree lezen; 12,4 MB in de kaart. Nog niet op het bord gedraaid; de snelheid in QEMU zegt daar niets over.
- **Geluid**: zonder de omgevingsvariabele BLASTER wacht Quake bij het starten op een toets, met een zwart beeld. `GLV.BAT` zet hem zelf.
- **Opdrachten van V2000GL.UC** `[M]`, uit de disassembly en in gebruik: 4 = FrameBaseA zetten, 5 = stereostand met twee adressen, 6 = wachten tot FrameDisplayed, 8 = wachten tot alles getekend is en een woord in de uitvoer-FIFO zetten,
  9 = geheugen vullen (adres, bytes, woorden), 10 = rechthoek vullen (adres, regelafstand, bytes per regel, regels, woorden). 9 en 10 gaan via de Fill Engine en bereiken de registers op FFE00000 dus niet.
- **Opdracht 4 bij 320 breed**: staat CRTCHorz op 40 tekens en is het beeld hoogstens 480 lijnen, dan zet de microcode bit 17 op het adres in %160, dat dan niet gezet is `[M]`. De tekenlaag gebruikt daar opdracht 5, met twee keer hetzelfde adres.
- **Volgorde**: texturen gaan via opdracht 10 door de FIFO. Zo blijven ze op volgorde met de driehoeken, en hoeft de processor niet te wachten tot de rij van 32768 woorden leeg is (wat het geheugenvenster op het bord wel doet).
- **Beeldwissel**: drie beelden; de chip doet 8, 6 en 4 zelf, de processor telt de meldingen en loopt hoogstens een beeld vooruit.
- **Quake zelf**: `R_TranslatePlayerSkin` zet 512 KB op de stapel, evenveel als een DJGPP-programma standaard heeft; `_stklen` is nu 2 MB. Met 32 MB in de pc gaat CWSDPMI wisselen en loopt het fout; `tools/glqv.py` geeft QEMU 128 MB.
- `pc/qemu/verite_pci.c` heeft nu 16 MB kaartgeheugen (was 8), evenveel als het venster.
- Toetsen: `tests/glqv_test.py` (14, `make glqv-test`) vergelijkt de woorden naar de FIFO met een eigen berekening.

## Ronde 55: de Vérité rekent, de Voodoo tekent

28 december 2026. Idee van de eigenaar: de Vérité als coprocessor voor transform en lighting, de Voodoo 1 als pixelpijplijn, op de DOS-pc. Uitleg en getallen: `docs/KOPPELING.md`.

- **Eigen microcode** (`microcode/koppel.s`): opdrachten 1 veelhoek, 2 doorgeven, 3 matrix, 4 beeldmaat, 5 licht; kopwoord nummer | aantal << 8 | vlaggen << 24. Uitvoer: kopwoord registeradres in bytes | aantal << 24, dan waarden voor
  opeenvolgende registers van de Voodoo. 20 woorden per driehoek met textuur, 32 met kleur erbij. De Voodoo tekent met de W-buffer; 1/w staat als 4/w in 2.30.
- **Zoals het in 1997 kon** (stand 1): de busmaster van de Vérité leest alleen naar zijn eigen FIFO `[S]`, en de Voodoo 1 is geen busmaster. De processor leest dus de uitvoer-FIFO (8 woorden) en schrijft door, om en om met de invoer (32 woorden).
- **Getoetst** `[M]`: RTL gelijk aan vemu, 370.964 cycli voor 1.000 getekende driehoeken (371 per stuk), 18.065 woorden erin en 31.146 eruit. De processor zelf laten rekenen (`pc/koppel/reken.c`) geeft hetzelfde beeld op hoogstens 0,28% van de punten na.
  `KOP 3` leest op de kaart dezelfde stroom terug als vemu geeft (controlesom 2e9ea236).
- **KORT** (vlag 64, stand 4): alleen hoekpunten terug, elk een keer, bij de eerste zichtbare driehoek die het gebruikt. Kopwoord 0x80000000 | 8 bij kleur | nieuwe plaatsen, dan per hoekpunt X en Y samen, S/w, T/w, 1/w en een kleurwoord (8.3, 8.3, 8.2).
  De processor rekent de hellingen uit (`kort()` in `reken.c`). 7.804 woorden in plaats van 31.146; RTL gelijk aan vemu, 307.492 cycli `[M]`. De alfa gaat niet mee. `KOP 5` op de kaart: controlesom 060dca88, gelijk aan vemu.
- **Vormen bewaren** (stand 6): opdracht 6 zet veelhoeken om naar vaste komma in het geheugen van de Vérité, opdracht 7 speelt zo'n lijst af (indeling boven in `koppel.s`). 71 woorden per beeld in plaats van 18.065, uitvoer woord voor woord gelijk `[M]`.
  RTL gelijk aan vemu; 348.182 cycli per beeld (met de hoekpunten via de FIFO 307.492): het lezen uit het geheugen kost meer dan uit de FIFO. Op de kaart: controlesom gelijk (`KOP 7`) en 921.081 tot 921.270 klokslagen per beeld zonder tekenen, tegen 978.787 als de processor alles rekent.
- **Op de kaart** `[M]` (`verite_1768_dos18.rbf`, stand 3): 19,7 beelden per seconde op 640x480 in alle drie de vormen. Zonder tekenen (optie `n`): 982.865 klokslagen per beeld (processor rekent), 1.798.278 (stand 1) en 1.042.986 tot 1.050.693 (stand 4).
  Optie `k` (alles wegknippen) is hiervoor niet bruikbaar: de Voodoo loopt de driehoeken dan nog af en bepaalt het tempo (49,2 beelden per seconde in stand 0 en 4).
- **Kleinere niveaus**: met alleen de grootste versie van elke textuur haalde de Voodoo 11,0 beelden per seconde. De texturen staan nu met alle negen niveaus in zijn geheugen, 192 KB per stuk.
- **Rechtstreekse verbinding** (stand 2, bestaat op geen echte kaart): PCI-configregister 0x44 van de Voodoo, bit 0 = aan; dan gaat de uitvoer van de Vérité zonder processor de lange rij van de Voodoo in. Een oneven registeradres is een bericht
  voor de processor, zichtbaar in bits 31:16. Zit in `pc/voodoo_host.sv` en het bordontwerp, getoetst in simulatie, nog niet op de kaart.
- **In simulatie zonder de extra rij van 32768 woorden** `[M]`, zonder tekenwerk, processor 50 MHz, twee beelden: 950.933 klokslagen per beeld (processor rekent), 1.947.374 (stand 1), 1.167.962 (stand 4), 903.281 (stand 6) en 909.003 (stand 2, met wegknippen, waarvan de processor 456.436 bezig is).
- `pc/tb_dos.sv`: `+dmemin` vult het geheugen van de Voodoo vooraf en `+slaap` laat de kaarten stilstaan tot het eerste gebruik; zo hoeft een meting niet door het opstarten van DOS.
- Toetsen: `make koppel-test` (49) en vier erbij in `tests/voodoo_test.py`.
- GLQuake op de RISC-V-kernen van ronde 54 `[M]`: 5.547.526 klokslagen per beeld enkel, 2.778.985 dubbel (320x200, alleen de processor).

## Ronde 56: GLQuake op de Vérité, op de kaart

28 december 2026. De DOS-versie uit ronde 54 op `verite_1768_dos18.rbf`, zonder nieuw FPGA-ontwerp. Twee fouten in ons programma, die QEMU niet liet zien omdat daar alles op nul begon:

- **%128 bij het starten** `[M]`: V2000GL.UC begint met `bez %128`. Is dat register niet 0, dan zet de microcode niets klaar maar haalt hij een bewaarde toestand uit zijn eigen geheugen op, met alle registers van de Pixel Engine. %129 is het adres waar hij
  vier plus de plaats van zijn toestand neerzet. SoftReset wist de registers niet, dus na de ROM staat daar van alles in; gevolg: een willekeurig PMask en verkeerde kleuren. `vrt_dos.c` zet beide nu op 0.
- **Geheugen**: het bord geeft de Vérité 8 MB (`CHIPBITS` in `verite_1768.sv`); schrijven daarboven doet niets. De tekenlaag ging uit van 16 MB, en de belichting stond er net boven. `vrt_dos.c` laat de kern nu zelf nagaan of er 16, 8 of 4 MB is.
- **Texturen wisselen**: met `GV_FIFO` staan alle texturen in het geheugen van de pc; een laag gaat pas naar de kaart als hij gebruikt wordt, en is die vol, dan gaat de langst ongebruikte eruit. Dat mag midden in een beeld, omdat alles op volgorde door de FIFO gaat.
  Met 4 MB beginnen de beelden op 256 KB (de microcode gebruikt tot 0x12F7C `[M]`). `-kaart 4` doet alsof de kaart 4 MB heeft.
- **Gemeten op de kaart** `[M]` (`timedemo demo1`, 969 beelden, stand 3, met geluid):

| Beeld | Kaart van 8 MB | Beperkt tot 4 MB | Gewisseld per beeld bij 4 MB |
|---|---|---|---|
| 320x200 | 29,7 | 29,7 | 0,2 |
| 512x384 | 22,4 | niet gemeten | |
| 640x480 | 15,9 | 14,3 | 5,5 (117 KB) |

  GLQuake op de Voodoo haalt op dezelfde pc 16,6 met geluid. Op 640x480 wacht de processor het meest op de chip, op 320x200 bijna niet meer.
- **Registers teruglezen**: `-toestand` zet bij het afsluiten de 40 registers van de Pixel Engine in `GLV.TXT`. De vastgehouden kern leest ze van 0xFFE00800 `[S]` tabel 10.
- **QEMU**: het apparaat `verite` begint nu met willekeurig geheugen en willekeurige registers, zoals een echte kaart (`rommel=0` zet dat uit). De oude versie geeft daarmee ook in QEMU een onbruikbaar beeld.
- Toetsen: `tests/glqv_test.py` (18): ook met 120 texturen op een kaart van 4 en 16 MB, waarbij elke driehoek zijn eigen textuur moet vinden.

## Ronde 57: van Voodoo 1 naar Voodoo 2

28 en 29 december 2026. Op verzoek van de eigenaar, in drie stappen: driehoeken opzetten in de chip, een tweede textuureenheid, en zich melden als Voodoo 2. Keuze bij het bouwen (`voodoo2`, `VOODOO2=1`); zonder die keuze blijft het een Voodoo 1.
Eerst getoetst in simulatie, sinds 29 december ook op de kaart (onderaan). `[B]` = zo staat het in de Glide-bron of in MAME; een echte Voodoo 2 om op te meten is er niet.

- **`pc/voodoo2_voor.sv`** staat voor zSST. Hij pakt de CMDFIFO uit (pakketten 0 tot en met 5), rekent van drie hoekpunten de beginwaarden en hellingen uit (hooguit ongeveer 130 klokken per driehoek) en geeft daarna gewone Voodoo 1-opdrachten door.
  Een echte kaart legt de CMDFIFO in zijn eigen geheugen; hier gaan de woorden in volgorde van schrijven meteen door `[A]`: dat werkt zolang de processor op volgorde schrijft, en dat doet Glide.
- **`pc/voodoo2_tmus.sv`** zet twee textuureenheden achter elkaar in de plaats van één: TMU1 eerst, TMU0 mengt met wat eruit komt `[B]`. Elk heeft 4 MB eigen geheugen. Gebruikt TMU0 de uitkomst niet, dan slaan we TMU1 over.
- **Melden**: PCI-nummer 121A:0002, initEnable met revisie, registers fbiInit5 tot en met 7, cmdFifo* en hvRetrace. hvRetrace heeft ook een horizontale plaats nodig, anders blijft Glide hangen bij het zoeken naar een beeldscherm `[M]`; de schaal daarvan is `[A]`. fbiInit6 bit 12 = beeldscherm aangesloten `[B]`.
- **Nog niet gemaakt** `[A]`: vullen met de blit-registers en pakket 5 naar ruimte 0 worden genegeerd. Glide gebruikte ze in onze proeven niet.
- **Fout in zSST, ook op de Voodoo 1** `[M]`: kwam een rechtstreekse registerschrijfactie op dezelfde klok als een aflevering uit de rij, dan ging die laatste verloren. Hersteld in `pc/zsst_herstel.py`. In `verite_1768_dos18.rbf` zit de fout nog.
- **De RTL zelf in QEMU**: `pc/qemu/voodoo_pci.c` hangt het Verilator-model als PCI-kaart in QEMU (`tools/voodoo_qemu.py`, ongeveer 1,3 miljoen klokken per seconde). Daarmee herkent de echte Glide 3 van 3dfx de kaart als Voodoo 2, zet hij de CMDFIFO aan,
  en speelt GLQuake (QDOS) de demo, met Mesa en met Sage als OpenGL-laag `[M]`. Met `EEN=1` is het de Voodoo 1: de balk onderin heeft dan dezelfde helderheid (9,4 / 6,9 / 0,1 tegen 9,5 / 6,7 / 0,1).
- **Twee texturen tegelijk** `[M]`: alleen getoetst met onze eigen proefscène (0 van de 248.521 zekere punten anders dan het rekenmodel). GLQuake doet het met de OpenGL-lagen van QDOS niet: standaard tekent hij in twee doorgangen; met `-mtex` stopt Sage met
  `glBindTexture: GL_INVALID_ENUM`, en Mesa rekent dan alles zelf uit en schrijft losse punten (geen enkele driehoek, ook niet met `-lm_4` of `-lm_a`). Van de tweede eenheid heeft GLQuake dus pas iets aan een andere OpenGL-laag.
- **De hele pc** met de z86 (`pc/bouw_dos.sh` met `VOODOO2=1`): `pc/voodoo_demo.asm` tekent het proefbeeld van de Voodoo 1 ook op de Voodoo 2, 0 van de 288.746 zekere punten anders `[M]`; `pc/rom_proef.asm` slaagt.
- Toetsen: `make voodoo-test` draait ook `tests/voodoo2_test.py`; met `--zsst <map>` de hele kaart, met de chip op 52 en 94 MHz.
- **Synthese, eerste ronde** `[M]`: met alles erbij (volledige z86 op 57 MHz, Vérité, Voodoo 2, geluid) 323.860 ALM's (76%), 1.307 blokken RAM (48%) en 236 DSP's (16%); met de Voodoo 1 was het 312.486 ALM's (73%).
  Vier plaatsingen misten de timing: -0,310 en -0,203 ns (zaad 7 en 3, nog met een oudere `voodoo2_voor.sv`), -0,059 ns (zaad 11) en -1,328 ns (zaad 13). Bij de eerste drie zat het tekort alleen in de klok van de z86,
  op een tot drie eindpunten; de paden die we bekeken liepen allemaal naar `dirty_line_count_q` in de datacache. De Voodoo 2 haalt zijn klok in alle vier.
- **De teller van de datacache** telde bij vier wegen twaalf bits na elkaar op. `pc/z86_herstel.py` telt nu eerst de bits en doet dan een optelling; de stand is elke klok gelijk (`tests/dos_test.py`: alle 16.384 invoeren, met 2 en 4 wegen).
  Daarmee halen alle drie de plaatsingen de timing op 57 MHz: +0,329, +0,291 en +0,199 ns (zaad 3, 11 en 19), bij 323.796, 322.559 en 322.473 ALM's `[M]`. De beste is `verite_1768_dos19.rbf` (29 december 2026).
  De hele pc met de volledige z86 en deze teller slaagt in simulatie voor `voodoo_demo.asm` (0 van de 288.746 zekere punten anders), `rom_proef.asm` en `deling.asm`.
- **Op de kaart** `[M]` (`verite_1768_dos19.rbf`): alle onderdelen van `dos1768.py toets` en `voodoo` goed, proefbeeld 0 van de 288.746 zekere punten anders. De echte Glide 3 voor de Voodoo 2 (cvg) vindt de kaart en GLQuake (QDOS) speelt.
  `timedemo demo1`, 640x480, stand 3, met geluid en livebeeld, elk een keer gemeten:

| | Voodoo 1 (dos18) | Voodoo 2 (dos19) |
|---|---|---|
| hele beeld | 16,6 | 17,5 (een eerdere meting met een andere gamma, vlak na de start: 17,0) |
| klein venster (`viewsize 30`) | niet gemeten | 22,1 |

  De winst is dus klein; hieronder staat waarom. Een eerste timedemo na het starten geeft steeds 16,9 tot 17,0, een volgende 17,5.
- **Groene kern in vlammen** `[M]`: Glide voor de Voodoo 2 schrijft vakje 32 van de gammatabel altijd als 0 (in de code staat een voorwaarde verkeerd om door de voorrang van bewerkingen), en zSST mengt de felste kleur voor 7/8 met dat vakje.
  Op een echte kaart viel het kennelijk niet op, dus die gebruikt het vakje waarschijnlijk anders `[A]`. `tools/voodoo2_schijf.py` herstelt het in de eigen kopie van Glide; de RTL is niet veranderd.
- **Te donker** `[M]`: op de Voodoo 1 blijft de tabel op gamma 1,7 staan, op de Voodoo 2 zet Quake hem bij elk level zelf op 1,0. `-gamma 1.31` uit ronde 50 maakte het daar dus dubbel donker; de schijf voor de Voodoo 2 gebruikt `-gamma 0.77`. `SSTV2_GAMMA` doet niets.
- De eerste start na het laden van een ontwerp gaf 10.858 pariteitsfouten in kanaal 2 en daarna nog 6; in de vier starts erna 0. Waarschijnlijk leest de pc dan geheugen boven 16 MB dat nog nooit beschreven is `[A]`.

## Ronde 58: wat GLQuake op de Voodoo 2 afremt

29 december 2026, `verite_1768_dos19.rbf`, stand 3, 640x480, `timedemo demo1`, elke meting een keer. Per meting 155.000 tot 201.000 steekproeven van de programmateller (status 8), plus de tellers van status 13 en 14 `[M]`:

| ms per beeld | gewoon | zonder wachten op de terugslag | klein venster (`viewsize 30`) |
|---|---|---|---|
| Voodoo bezig | 55,6 | 47,5 | 27,1 |
| de bus wacht op de Voodoo | 12,2 | 7,7 | 0,2 |
| Glide, met het wachten erbij | 20,4 | 15,1 | 7,8 |
| Mesa | 24,2 | 23,5 | 24,1 |
| Quake en het geluid | 13,4 | 13,3 | 13,6 |
| DOS en BIOS | 1,0 | 0,9 | 1,0 |
| samen | 59,0 | 52,9 | 46,5 |
| beelden per seconde | 16,9 | 18,9 | 21,5 |

- **Op volle grootte is de Voodoo de rem**, niet de processor: hij is bijna het hele beeld bezig en zijn rij loopt vol. Pas met een klein venster is het de processor (46,5 ms).
- Het opzetten in de chip helpt de processor wel: Glide kost zonder wachten 7,8 ms, op de Voodoo 1 was dat 14,4 (ronde 46). Die winst is op volle grootte niet te zien.
- **Waar de Voodoo zijn tijd laat**: zSST zoekt op elke lijn vanaf de linkerrand van het omhullende vlak naar de driehoek, een punt per klok. In de tekenopdrachten van GLQuake (QEMU, 44 beelden, 1.069 driehoeken per beeld) liggen 789.000 punten in de driehoeken,
  maar loopt hij er 1,67 miljoen af, 2,1 keer zo veel. Op 50 MHz is dat 33 ms, waarvan 18 ms buiten de driehoeken. Berekend uit de hoekpunten, niet gemeten in de chip; de beelden zijn niet dezelfde als in de timedemo.
- **Mogelijk**: acht punten tegelijk overslaan als dezelfde zijde bij x en bij x + 8 allebei "buiten" zegt. De zijden zijn recht, dus alles ertussen ligt dan ook buiten en het beeld blijft gelijk. Verwachting `[A]`: de Voodoo van 47,5 naar ongeveer 32 ms.
  Daarna is de processor de rem, bij ongeveer 21 beelden per seconde. Een hogere klok voor de Voodoo (nu 50 MHz, Quartus geeft hooguit 59,6) voegt daar dan weinig aan toe.

## Ronde 59: de Voodoo slaat lege punten over

29 december 2026. zSST zocht op elke lijn punt voor punt van de linkerrand van het omhullende vlak naar de driehoek (ronde 58). `pc/zsst_herstel.py` laat hem nu acht punten verder gaan als dit punt en het punt acht verder allebei buiten dezelfde zijde liggen.
Een zijde is recht, dus de punten ertussen liggen er dan ook buiten en het beeld blijft gelijk. Het geldt voor de Voodoo 1 en de Voodoo 2.

- **Keuze van de sprong** `[M]`: nageteld op de tekenopdrachten van GLQuake (QEMU, 44 beelden), stap voor stap zoals de chip loopt, per beeld:

| | stappen | op 50 MHz |
|---|---|---|
| zoals het was | 1.812.000 | 36,2 ms |
| sprong van 8 | 1.047.000 | 20,9 ms |
| sprong van 8 of 32 | 983.000 | 19,7 ms |
| 4 of 32, en de lijn afbreken als de driehoek voorbij is | 969.000 | 19,4 ms |

  In de driehoeken liggen 789.000 punten. Dit telt alleen stappen, geen wachten op geheugen of textuur. Een sprong van 8 haalt bijna alles; de rest is de extra vergelijkingen niet waard.
  Het waren er iets meer dan ronde 58 schatte (1,67 miljoen): een lijn zonder een enkel punt erin liep hij helemaal af, en die telde daar niet mee.
- **Toetsen** `[M]`: `tests/voodoo2_test.py` zet de nieuwe regels los in Icarus en gaat na dat een sprong nooit een punt van de driehoek overslaat (1.600 lijnen, ook vlakke, rechte en platte driehoeken); met een te grote sprong faalt hij.
  `tests/voodoo2_test.py --sprong <map zSST>` tekent 600 willekeurige driehoeken met en zonder de sprong (diepte, menging, stippels, textuur, omgekeerde y, half buiten beeld): het hele geheugen is gelijk, op de Voodoo 1 en de Voodoo 2, en de chip is 51% van de tijd bezig.
  `ZONDER_SPRONG=1` in de omgeving laat de wijziging weg.
- **GLQuake nagespeeld** `[M]`: dezelfde 44 beelden (met het laden van de texturen erbij) door de RTL in Verilator, met en zonder de sprong: het hele geheugen is gelijk, en de Voodoo is per beeld 32,5 in plaats van 46,7 ms bezig (70%).
- De bestaande toetsen met zSST slagen, en de hele pc met de z86 ook (`voodoo_demo`: 0 van de 288.746 zekere punten anders).
- **Synthese** `[M]`: drie plaatsingen, +0,306 (zaad 19), +0,196 (zaad 3) en -0,364 ns (zaad 11); 323.389 ALM's (76%), net zo veel als zonder de sprong.
- **Op de kaart** `[M]` (`verite_1768_dos20.rbf`, zaad 19): alle onderdelen van `dos1768.py toets` en `voodoo` goed, 0 van de 288.746 zekere punten anders. GLQuake, `timedemo demo1`, 640x480, stand 3, met geluid, elk een keer, tussen haakjes de meting van ronde 58:

| ms per beeld | gewoon | zonder wachten op de terugslag | klein venster (`viewsize 30`) |
|---|---|---|---|
| Voodoo bezig | 40,4 (55,6) | 32,2 (47,5) | 23,8 (27,1) |
| de bus wacht op de Voodoo | 2,5 (12,2) | 0,5 (7,7) | 0,0 (0,2) |
| Glide, met het wachten erbij | 10,2 (20,4) | 7,6 (15,1) | 7,5 (7,8) |
| Mesa | 24,3 | 23,5 | 24,2 |
| Quake en het geluid | 13,6 | 13,6 | 13,7 |
| samen | 49,1 (59,0) | 45,6 (52,9) | 46,3 (46,5) |
| beelden per seconde | 20,3 (16,9) | 21,9 (18,9) | 21,6 (21,5) |

  De Voodoo is 15 ms per beeld korter bezig, zoals berekend. Nu is de processor de rem: een klein venster scheelt nog maar 3 ms, en de helft van de tijd zit in Mesa.
- Pariteitsfouten: 104 en 6 bij de eerste ronde na het laden, daarna 12 en 0 per ronde. Die 12 waren er in ronde 58 ook in elke ronde, steeds in kanaal 1; de oorzaak is niet uitgezocht.

## Ronde 60: waar Mesa zijn tijd aan besteedt

29 december 2026. GLQuake op de Voodoo 2 gebruikt Mesa 3.4.2 `[M]` (staat in het bestand). De steekproeven van ronde 58 en 59 zijn per functie verdeeld; de functies zijn herkend aan hun machinecode `[A]`, want er staan geen namen in.
Vier metingen (hele beeld en klein venster, voor en na ronde 59) geven per groep hooguit 0,5 ms verschil. In ms per beeld `[M]`:

| | ms |
|---|---|
| hoekpunten een voor een aannemen (`glVertex`, `glTexCoord`, `glColor`, `glBegin`, `glEnd`, met het doorverwijzen) | 5,1 |
| omrekenen: matrix 2,4, randtoets en delen door w 2,2, naar beeldmaat 0,7 | 5,3 |
| knippen aan de beeldrand | 3,7 |
| hoekpunten klaarzetten voor Glide | 1,9 |
| driehoeken langslopen en doorgeven | 1,9 |
| overig: buffers wissen en aanvullen, toestand nagaan, tientallen kleine functies | 6,4 |
| samen | 24,3 |

- **Wat de Vérité kan overnemen**: het omrekenen (5,3 ms), en met het knippen erbij 9,0 ms. Daar gaat het vervoer vanaf. Een beeld heeft ongeveer 1.700 hoekpunten (QEMU, geteld in de tekenopdrachten `[M]`), met minstens drie woorden heen en drie terug.
  Teruglezen en doorschrijven kostte in ronde 55 minstens 32 klokslagen per woord. Dan is de winst bij alleen het omrekenen naar schatting 2 tot 3 van de 49 ms `[A]`.
  Teruglezen vervalt met de rechtstreekse verbinding (stand 2), maar die bestaat op geen echte kaart.
- **Een eigen, kleine OpenGL-laag** kan meer weghalen: ook het aannemen, het klaarzetten en het overige zijn dan grotendeels weg. Aanwijzing: GLQuake op de Vérité met onze laag (`riscv/gl_verite.c`) doet op 320x200 een heel beeld in 33,7 ms (ronde 56), waarbij de chip bijna niet remt.
  Quake kost daarvan ongeveer 13,6 ms, dus onze laag met het schrijven naar de kaart hooguit ongeveer 20 ms. Mesa en Glide samen kosten 31,7 ms zonder wachten. Dat zou de processor van 45 naar ongeveer 34 ms per beeld brengen `[A]`; het zijn wel verschillende bouwsels van Quake.
- Dan is de Voodoo weer de rem (32 ms bezig zonder wachten op de terugslag). Een eigen laag kan muur en belichting in een keer tekenen met de tweede textuureenheid, wat Mesa hier niet doet (ronde 57); dat scheelt de Voodoo en de processor een doorgang.
- In de metingen zonder wachten op de terugslag staat Mesa op een ander adres; die zijn hier niet gebruikt.

## Ronde 61: een eigen tekenlaag op de Voodoo 2, met en zonder de Vérité

29 december 2026. Mesa en Glide zijn vervangen door een eigen, kleine OpenGL-laag (`pc/quake/gl_voodoo2.c`), en de Vérité kan de hoekpunten van de muren omrekenen (`microcode/muur.s`). Alleen software; op de kaart staat nog `verite_1768_dos20.rbf`.

- **De laag**: rekent om, knipt af en schrijft waaiers (pakket van soort 3) in de CMDFIFO. De muren worden verzameld en per textuur getekend, met muur en belichting in een doorgang: de muur in TMU1, de belichting in TMU0. Diepte is de W-buffer.
  Registers en pakketten volgens Glide en MAME `[B]`. De klok, de DAC en de beeldstraal van een echte Voodoo 2 stelt de laag niet in `[A]`: op een echte kaart geeft hij zo waarschijnlijk geen beeld.
- **De Vérité** krijgt per beeld de matrix en nummers van muren; hun hoekpunten staan al in zijn geheugen. Hij rekent ze om en zet de pakketten voor de Voodoo klaar. De processor haalt die op en schrijft ze door, zoals in een pc met beide kaarten had gekund.
  Muren die door het oog of langs de rand lopen doet de processor zelf (9 per beeld). In de RTL kost een hoekpunt ongeveer 138 klokken; de uitvoer is daar gelijk aan die van vemu `[M]`.
- **Op de kaart** `[M]`: 640x480, stand 3, met geluid, `timedemo demo1` (969 beelden). Links ronde 59 (QDOS met Mesa en Glide), rechts de eigen laag:

| | Mesa en Glide | eigen laag | eigen laag met Vérité |
|---|---|---|---|
| beelden per seconde | 20,3 | **24,6** | 24,7 |
| zonder wachten op de terugslag | 21,9 | **30,7** | 30,7 |
| klein venster (`viewsize 30`) | 21,6 | **29,7** | 29,7 |
| klein venster, zonder wachten op de terugslag | niet gemeten | **40,1** | 40,0 |

| ms per beeld, eigen laag | gewoon | met Vérité | klein venster | met Vérité |
|---|---|---|---|---|
| wachten op de beeldwissel | 19,8 | 19,5 | 6,6 | 6,4 |
| muren | 3,3 | 3,6 | 2,8 | 3,2 |
| de rest: Quake, geluid, modellen, aanroepen | 17,6 | 17,4 | 15,5 | 15,4 |
| samen | 40,7 | 40,5 | 24,9 | 25,0 |

  De twee kolommen "klein venster" zijn zonder wachten op de terugslag. Quake is links een ander bouwsel (QDOS) dan rechts (de bron van id), dus een deel van het verschil kan daarvan komen.
- **De eigen laag haalt de processor van de rem**: die is nog 21 ms per beeld bezig (was ongeveer 45) en wacht de helft van de tijd op de Voodoo en de terugslag.
- **De Vérité helpt hier niet.** De muren kosten de processor zelf maar 3,3 ms, en via de Vérité 3,6: de 3.225 woorden per beeld ophalen en doorschrijven, en wachten tot ze er zijn (1.095 keer kijken zonder dat er iets stond), kost evenveel als het rekenwerk scheelt.
  Dat past bij de schatting van ronde 60: het vervoer eet de winst op. In beelden per seconde is het 24,6 tegen 24,7, twee keer gemeten.
  Winst zit er alleen in als de processor iets anders kan doen terwijl de Vérité rekent, en dan nog hooguit ongeveer 3 van de 40 ms.
- **Beeld** `[M]`: in QEMU, met de RTL van de Voodoo erin, verschillen 317 van de 307.200 punten tussen met en zonder Vérité, hooguit een kleurstap.
- **Onderweg hersteld**: Quake zet standaard al het vrije geheugen vast (115 van de 128 MB). Dan is er niets over voor de texturen, en crasht `malloc` later, soms pas bij het openen van het meetbestand. Het programma neemt nu 32 MB voor Quake zelf (`-mem` verandert dat).
  Bij een crash komt eerst het gewone scherm terug; eerder bleef het laatste beeld van de Voodoo staan en leek de pc vastgelopen. Nagegaan op de kaart met een opzettelijke crash `[M]`.
  gcc 12 schreef het laatste woord van een kopieerlus twee keer naar de kaart; omdat het voorstuk van de Voodoo de woorden telt, gaat het schrijven nu met vaste instructies.
- **Toetsen**: `make v2gl-test` (zonder Quake, DOS of driver): zeven controles, onder andere dat de Vérité dezelfde driehoeken geeft als de processor (hooguit 0,0079 punt en 0,00051 textuur verschil) en dat de rij twee keer rond kan.

## Ronde 62: een RISC-V in plaats van de DOS-pc

- **Bordontwerp** (macro `RISCV` naast `DOS` en `VRTPCI`): `pc/pc_rv.sv` neemt de plaats in van `pc_dos.sv`, met VexiiRiscv (RV32IMFD, twee instructies per klokslag, 2 x 16 KB cache) en `pc/rv_brug.sv`. DDR4, Vérité, encoder en kabel zijn dezelfde. Adressen staan in `docs/RISCV.md`.
- **De brug** heeft drie AXI-poorten (instructies, gegevens, buiten de cache) en een eigen klok voor de kern. Getoetst met willekeurig verkeer bij 71, 120, 152 en 238 MHz: 0 fouten `[M]`.
- **Synthese** `[M]`: 120 MHz gehaald met +0,360 ns bij de eerste poging (hoogste klok 137 MHz bij 100 graden; de Vérité 106 MHz op zijn klok van 100). Het hele ontwerp is 39.761 ALM's, 9% van de chip (met de x86 en de Voodoo 2 was het 76%), en 57 DSP's.
- **Hele bord in simulatie op 120 MHz** `[M]`: het proefprogramma (`riscv/proef_1768.c`, met eigen microcode `riscv/tel.s`) heeft alle tien onderdelen goed: klok, kommagetallen, bestand, geheugen, geheugen buiten de cache, toets, kaartgeheugen, FIFO (6,3 klokslagen van de kern per woord), en verder geluid en het beeld via de encoder.
- **GLQuake op dat gesimuleerde bord** `[M]`: start, leest `pak0.pak` en tekent. De opdrachten voor de Vérité zijn daar opgevangen en met de echte GL-microcode in vemu tot beeld gemaakt.
- **Fout in de tekenlaag hersteld**: `gl_verite.c` gebruikte `~0` voor "nog geen kleur gestuurd", en dat is ook gewoon wit. Wit als eerste kleur van een beeld werd dus niet verstuurd. Daardoor bleef het laadscherm zwart zolang Quake nog op vermenigvuldigen stond; de DOS-versie had dezelfde fout. Toets in `tests/glqv_test.py`.
- **Kleine C-bibliotheek**: `malloc` en `free` geven geheugen nu echt terug; de vorige versie gaf alleen uit.
- **Op de kaart** `[M]` (`verite_1768_rv1.rbf`, 120 MHz, met geluid, `timedemo demo1`, 969 beelden, elk een keer gemeten). Het proefprogramma slaagt er helemaal. Links dezelfde tekenlaag op de DOS-pc (stand 3, z86 op 76 MHz, ronde 56):

| Beeld | DOS-pc | RISC-V | keer dat de FIFO vol was, per beeld | keer op een beeld gewacht, per beeld |
|---|---|---|---|---|
| 320x200 | 29,7 | **46,4** | 461 | 8.332 |
| 512x384 | 22,4 | **24,9** | 34.708 | 82.563 |
| 640x480 | 15,9 | **16,6** | 89.617 | 147.854 |

  Op 512 en 640 breed wacht de processor vooral op de Vérité; sneller rekenen helpt daar bijna niet. De schatting vooraf van rond 28 op 640x480 was te hoog: die ging uit van geheugen dat meteen antwoordt.
  De eerste start na het laden gaf 11 pariteitsfouten in kanaal 1, de tweede 0. Dat past bij geheugen dat nog nooit beschreven is, zoals in ronde 57 `[A]`.
  Demo's, menu, een nieuw spel, lopen, geluid en opnieuw starten werken via de livepagina.
- Toetsen: `make riscv-test` (met `tests/rv_test.py`); het hele bord met `pc/bouw_rv.sh` en `rv_test.py --bord`.

## Ronde 63: de Voodoo 2 naast de RISC-V, met de Vérité als rekenhulp

- **Bordontwerp**: `pc/quartus_rv.py ... voodoo2=<map zSST>` en `ZSST=<map>` voor `pc/bouw_rv.sh` zetten de Voodoo 2 van ronde 57 tot 59 naast de Vérité. Aan `fpga1768/verite_1768.sv` hoefde niets te veranderen.
- **Software**: `riscv/bouw.py bord v2` bouwt GLQuake met de tekenlaag van ronde 61 (`pc/quake/gl_voodoo2.c`); `-verite` laat de Vérité de muren omrekenen. Er is geen microcode van Rendition voor nodig, alleen `microcode/muur.s`.
- **Fout in de opstart van de Vérité hersteld** (`pc/quake/v2_dos.c`, dus ook in de DOS-versie met `-verite`): de instructiecache werd leeggemaakt voor het laden van `muur.s` in plaats van erna.
  Tijdens het stappen met StepRISC haalt de kern al vooruit op, op ons bord vanaf 0x100. Daarna stond het programma wel goed in het geheugen, maar kwam uit de cache wat er eerst stond `[M]`. De Vérité stuurde toen onzin, die als pakketten in de rij van de Voodoo belandde, en die liep vast.
  vemu heeft geen instructiecache en zag dit dus niet; het hele bord in simulatie wel. De meting met `-verite` in ronde 61 is met de oude volgorde gedaan; de fout kan daar verborgen zijn gebleven doordat het geheugen het programma nog van een eerdere start had `[A]`.
- **Hele bord in simulatie op 120 MHz** `[M]` (`riscv/proef_v2.c`): 18 zichtbare muren met twee texturen, omgerekend door de processor en daarna door de Vérité. Van de 49.152 vergeleken punten verschillen er 652, hooguit twee kleurstappen.
- **Synthese** `[M]`: timing gehaald bij de eerste poging, krapste punt +0,308 ns (DDR4). De RISC-V loopt op 120 MHz met +1,212 ns over (hoogste klok 140 MHz bij 100 graden), de Vérité haalt 107 MHz en de Voodoo 62 MHz op zijn klok van 50. Het ontwerp is 77.556 ALM's (18% van de chip), 738 geheugenblokken (27%) en 220 DSP's (14%).
- **Meekijken** in `fpga1768/tb_1768rv.sv`: `+vdin=` (wat de Voodoo krijgt), `+vrtin=` (registers van de Vérité), `+vpc=` (eerste instructies van de Vérité), `+spion` (elke milliseconde de stand).
- Toetsen: `tests/rv_test.py --maak2` en `--bord2`, en `tools/rv1768.py toets2` voor op de kaart.
- **Op de kaart** `[M]` (`verite_1768_rv2.rbf`, 120 MHz, met geluid, `timedemo demo1`, 969 beelden). Het proefprogramma slaagt en geeft dezelfde beeldsom als in de simulatie. De eerste start gaf 1.614 pariteitsfouten in kanaal 1, de tweede 0; dat past weer bij onbeschreven geheugen `[A]`.
  Gewoon 640x480 is twee keer gemeten, de rest een keer. Links de DOS-pc van ronde 61, met dezelfde tekenlaag:

| beelden per seconde | DOS-pc | DOS-pc met Vérité | RISC-V | RISC-V met Vérité |
|---|---|---|---|---|
| 640x480 | 24,6 | 24,7 | **25,5** | 25,5 |
| 640x480, zonder wachten op de terugslag | 30,7 | 30,7 | **31,5** | 31,5 |
| klein venster (`viewsize 30`), zonder wachten op de terugslag | 40,1 | 40,0 | **41,0** | 41,0 |
| 512x384 | niet gemeten | niet gemeten | **30,6** | niet gemeten |

- **De Voodoo is de rem.** Op 640x480 wacht de processor 21,3 van de 39,2 ms op de beeldwissel, en ook zonder de terugslag nog 14,3 van de 31,8 ms. Een snellere processor helpt daar bijna niet; een snellere Voodoo wel.
- De processor zelf is nog 17,9 ms per beeld bezig (DOS-pc: ongeveer 21). Dat is minder winst dan verwacht; waar die tijd heen gaat is nog niet uitgezocht.
- **De Vérité** rekent 210 muren per beeld om, maar het scheelt niets: 2,9 ms voor de muren met, 2,8 ms zonder. Net als in ronde 61 eet het heen en weer brengen van de woorden de winst op.
- Beeld, geluid, menu, nieuw spel en lopen werken via de livepagina.

## Ronde 64: een eigen klok voor de Voodoo 2

- De Voodoo liep op de halve klok van de chip (50 MHz). Met `deler=` bij `pc/quartus_rv.py` en `pc/pc_pll.py` (macro `VDKLOK`) komt zijn klok uit een vijfde uitgang van de PLL. De overgangen in `pc/voodoo_host.sv` waren al voor losse klokken gemaakt. De beeldstraal schaalt mee, dus de beeldwissel blijft op 60 keer per seconde.
- **Synthese** `[M]`, beide bij de eerste poging: 60 MHz haalt +1,185 ns, 66,7 MHz haalt +0,063 ns (hoogste klok 66,95 MHz bij 0 graden). De RISC-V houdt bij 120 MHz +0,994 ns over, de Vérité haalt 109 MHz. 77.093 ALM's, 18% van de chip.
- **Hele bord in simulatie met 66,7 MHz** `[M]`: `riscv/proef_v2.c` slaagt met dezelfde beeldsom (34be6b37) als bij 50 MHz.
- `VDKLOK=66666667` voor `pc/bouw_rv.sh` geeft dezelfde klok in simulatie. hvRetrace telt met de snellere klok verder door per regel; alleen Glide leest dat register `[A]`.
- **Op de kaart** `[M]` (`verite_1768_rv3.rbf`, met geluid, `timedemo demo1`, elk een keer gemeten). Het proefprogramma slaagt met dezelfde beeldsom; de eerste start gaf 1.016 pariteitsfouten in kanaal 1, de tweede 0:

| beelden per seconde | Voodoo op 50 MHz (ronde 63) | Voodoo op 66,7 MHz |
|---|---|---|
| 640x480 | 25,5 | **29,6** |
| 640x480, met Vérité | 25,5 | 29,6 |
| 640x480, zonder wachten op de terugslag | 31,5 | **39,5** |
| 512x384 | 30,6 | **37,3** |
| 512x384, zonder wachten op de terugslag | niet gemeten | 53,9 |
| klein venster (`viewsize 30`), zonder wachten op de terugslag | 41,0 | 52,7 |

  Zonder de terugslag is de winst 25% bij een klok die 33% sneller is. De processor wacht dan nog 9,5 van de 25,3 ms op de Voodoo; de overige 15,8 ms is hij zelf bezig.
