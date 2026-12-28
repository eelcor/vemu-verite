; koppel.s - de Verite als rekenaar voor een Voodoo 1: omrekenen, belichten, afknippen, projecteren en de hellingen van elke driehoek. Eigen code.
;
; Invoer (FIFO): opdrachten van een kopwoord (nummer | aantal << 8 | vlaggen << 24) met woorden erachter. Kommagetallen zijn gewone 32-bits floats.
;   1 veelhoek   aantal hoekpunten (3 of meer), elk x y z s t en dan de kleur 0xAARRGGBB (vlag KLEUR) of nx ny nz (vlag LICHT)
;   2 door       aantal woorden dat ongewijzigd naar de uitvoer gaat
;   3 matrix     xx yx  xy yy  xz yz  xt yt  wx wy  wz wt: x' en y' liggen in beeld als ze tussen -w en w liggen, w = afstand
;   4 beeld      halve breedte en hoogte, midden x en y, alle vier in 1/16 punt (gehele getallen; halve hoogte negatief = y omhoog)
;   5 licht      richting x y z, omgevingslicht, sterkte (floats), kleur 0xAARRGGBB
;   6 bewaar     aantal veelhoeken, dan het adres (veelvoud van 8, vanaf 0x5000) en die veelhoeken: omgezet naar vaste komma in het geheugen
;   7 speel      adres van een bewaarde lijst: tekent hem met de matrix en het licht van nu
; Vlaggen: 1 STROOK (anders waaier), 2 KLEUR, 4 HERHAAL (hele herhalingen van de textuur eraf), 8 KEER (alleen tegen de klok in tekenen), 16 LICHT, 32 ANDERSOM (met KEER: juist met de klok mee),
;          64 KORT (alleen hoekpunten terug; de processor rekent de hellingen uit)
; Uitvoer (FIFO): kopwoord (registeradres in bytes | aantal << 24) en zoveel waarden voor opeenvolgende registers van de Voodoo.
;   Met KORT per zichtbare driehoek: kopwoord 0x80000000 | 8 bij kleur | welke van de plaatsen 0, 1 en 2 een nieuw hoekpunt krijgen (bits 0 tot 2), en dan van elk nieuw hoekpunt
;   X << 16 | Y (1/16 punt), S/w, T/w (14.18), 1/w (2.30) en bij kleur R 8.3 | G 8.3 | B 8.2 (alfa gaat niet mee). De driehoek is die van de drie plaatsen.
; s en t tellen in hele texturen. Het voorste vlak ligt op w = 4; 1/w van de Voodoo is 4/w. Geen Z: de Voodoo moet op zijn W-buffer staan.
; Geheugen: 0x4000 en 0x4400 veelhoeken bij het afknippen, 0x4800 bewaarde hoekpunten, vanaf 0x5000 vrij voor lijsten.
; Een lijst: per veelhoek het kopwoord en 0, per hoekpunt x y  z 0 (16.16)  s t (11.20) en dan kleur 0, of nx ny  nz 0 (16.16); aan het eind 0 0.
;
; Een hoekpunt is een venster van 16 registers (%192, %208 en %224):
;   0 X  1 Y (1/16 punt)   2 S/w  3 T/w (14.18)   4 1/w (2.30)   5 nog niet verstuurd (KORT)   6 R  7 A  8 G  9 B (12.12)   10 x  11 y  12 w (16.16)   13 kant   14 s  15 t (11.20)
        .org 0x100
        andn flag, flag, #8             ; instructiecache aan
        lui  %240, #0x200               ; 2,0 met 24 cijfers
        lui  %241, #4                   ; voorste vlak
        li   %242, #0x1000              ; 1,0 met 12 cijfers, en een stap in het vensternummer
        lui  %243, #0x600               ; koppen: 6 hoeken vanaf 0x08
        add  %243, %243, #0x08
        lui  %244, #0x300               ; S T W vanaf 0x34, 0x54 en 0x74, de laatste met de opdracht erbij
        add  %244, %244, #0x34
        add  %245, zero, zero           ; waar de hoekpunten vandaan komen: 0 = FIFO, anders het adres in een lijst
        lui  %246, #0x400
        add  %246, %246, #0x74
        lui  %247, #0x1F00              ; alles: 31 registers vanaf 0x08
        add  %247, %247, #0x08
        lui  %255, #0x4000              ; 1,0 met 30 cijfers
        addv %196, zero, zero
        addv %198, zero, zero
        addv %200, zero, zero
        addv %212, zero, zero
        addv %214, zero, zero
        addv %216, zero, zero
        addv %228, zero, zero
        addv %230, zero, zero
        addv %232, zero, zero

Lus:    bnez %245, Lijst
        nop
        add  %128, fifo, zero
        and  %129, %128, #255
        sub  %130, %129, #1
        sr   %249, %128, #8
        bez  %130, Veelhoek
        and  %249, %249, h1msk          ; aantal
        sub  %130, %129, #2
        bez  %130, Door
        sub  %130, %129, #3
        bez  %130, Matrix
        sub  %130, %129, #4
        bez  %130, Venster
        sub  %130, %129, #5
        bez  %130, Licht
        sub  %130, %129, #6
        bez  %130, Bewaar
        sub  %130, %129, #7
        bnez %130, Fout
        nop
        rjmp Lus
        add  %245, fifo, zero
Fout:   halt #1

Lijst:  lv   %128, 0(%245)
        sr   %249, %128, #8
        bez  %128, Uit
        and  %249, %249, h1msk
        rjmp Veelhoek
        add  %245, %245, #8
Uit:    rjmp Lus
        add  %245, zero, zero

; ---- veelhoeken uit de FIFO omzetten en bewaren
Bewaar: add  %140, fifo, zero
Bewaar1: add %128, fifo, zero
        add  %129, zero, zero
        sv   0(%140), %128
        add  %140, %140, #8
        sr   %141, %128, #8
        and  %141, %141, h1msk          ; hoekpunten
        sr   %142, %128, #25
        and  %142, %142, #1             ; KLEUR
        sr   %143, %128, #28
        and  %143, %143, #1             ; LICHT
Bewaar2: f2i %130, fifo, #16
        f2i  %131, fifo, #16
        f2i  %132, fifo, #16
        add  %133, zero, zero
        f2i  %134, fifo, #20
        f2i  %135, fifo, #20
        sv   0(%140), %130
        sv   1(%140), %132
        sv   2(%140), %134
        add  %140, %140, #24
        bez  %142, Bewaar3
        nop
        add  %132, fifo, zero
        sv   0(%140), %132
        rjmp Bewaar4
        add  %140, %140, #8
Bewaar3: bez %143, Bewaar4
        nop
        f2i  %130, fifo, #16
        f2i  %131, fifo, #16
        f2i  %132, fifo, #16
        sv   0(%140), %130
        sv   1(%140), %132
        add  %140, %140, #16
Bewaar4: sub %141, %141, #1
        bnez %141, Bewaar2
        nop
        sub  %249, %249, #1
        bnez %249, Bewaar1
        nop
        addv %130, zero, zero
        rjmp Lus
        sv   0(%140), %130

; hoekpunt en kleur of normaal uit een lijst
PuntL:  lv   %130, 0(%245)
        lv   %132, 1(%245)
        lv   s3[14], 2(%245)
        rjmp PuntR
        add  %245, %245, #24
KleurL: lv   %130, 0(%245)
        rjmp KleurR
        add  %245, %245, #8
LichtL: lv   %130, 0(%245)
        lv   %132, 1(%245)
        rjmp LichtR
        add  %245, %245, #16

Door:   sub  %249, %249, #1
        bnez %249, Door
        add  fifo, fifo, zero
        rjmp Lus
        nop

Matrix: f2i  %176, fifo, #24
        f2i  %177, fifo, #24
        f2i  %178, fifo, #24
        f2i  %179, fifo, #24
        f2i  %180, fifo, #24
        f2i  %181, fifo, #24
        f2i  %182, fifo, #16
        f2i  %183, fifo, #16
        f2i  %184, fifo, #24
        f2i  %185, fifo, #24
        f2i  %186, fifo, #24
        rjmp Lus
        f2i  %187, fifo, #16

Venster: add %188, fifo, zero
        add  %189, fifo, zero
        add  %190, fifo, zero
        rjmp Lus
        add  %191, fifo, zero

Licht:  f2i  %160, fifo, #16
        f2i  %161, fifo, #16
        f2i  %162, fifo, #16
        f2i  %163, fifo, #12
        f2i  %168, fifo, #12
        add  %128, fifo, zero
        getra %164, %128
        rjmp Lus
        getgb %166, %128

Veelhoek:
        sr   %248, %128, #24            ; vlaggen
        and  %130, %248, #4
        sl   %130, %130, #29
        asr  %253, %130, #11            ; masker van de hele herhalingen, of 0
        and  %130, %248, #32
        sl   %130, %130, #26
        asr  %250, %130, #31
        xor  %250, %250, minus1         ; draairichting; wisselt per driehoek
        and  %130, %248, #1
        mul  %130, %130, %242
        li   %172, #0x5000
        sub  %172, %172, %130           ; strook: 0 1 2 0 1 2, waaier: 0 1 2 1 2
        li   %252, #0x4000              ; venster 3 = hoekpunt 0
        li   %173, #2                   ; de eerste twee hoekpunten geven nog geen driehoek

Punt:   add  seg, %252, zero
        bnez %245, PuntL
        add  s3[5], zero, #1
        f2i  %130, fifo, #16
        f2i  %131, fifo, #16
        f2i  %132, fifo, #16
        f2i  s3[14], fifo, #20
        f2i  s3[15], fifo, #20
PuntR:  mulsr24vs %134, %176, %130
        mulsr24vs %136, %178, %131
        mulsr24vs %138, %180, %132
        mulsr24v  %140, %184, %130
        mulsr24   %142, %186, %132
        addv %134, %134, %136
        addv %138, %138, %182
        add  %140, %140, %141
        add  %142, %142, %187
        addv s3[10], %134, %138
        add  s3[12], %140, %142
        li   %130, #0x4000
        seq  %130, %252, %130           ; bij het eerste hoekpunt: welke hele herhalingen eraf gaan
        bez  %130, NaBasis
        and  %129, %248, #18
        sub  %131, %173, #2
        bnez %131, NaBasis              ; een strook komt weer op venster 0 uit
        nop
        and  %174, s3[14], %253
        and  %175, s3[15], %253
NaBasis: subv s3[14], s3[14], %174
        bez  %129, NaKleur
        and  %129, %129, #2
        bez  %129, Belicht
        nop
        bnez %245, KleurL
        nop
        add  %130, fifo, zero
KleurR: getra %132, %130
        getgb %134, %130
        mulsr16vs s3[6], %132, %242
        rjmp NaKleur
        mulsr16vs s3[8], %134, %242
Belicht: bnez %245, LichtL
        nop
        f2i  %130, fifo, #16
        f2i  %131, fifo, #16
        f2i  %132, fifo, #16
LichtR: mulsr16v %130, %130, %160
        mulsr16 %132, %132, %162
        add  %130, %130, %131
        add  %130, %130, %132
        max  %130, %130, #0
        mulsr16 %130, %130, %168
        add  %130, %130, %163
        mulsr16 s3[6], %164, %130
        mulsr16 s3[7], %165, %242
        mulsr16vs s3[8], %166, %130
NaKleur: rjmpl Beeldplaats
        nop
        sub  %173, %173, #1
        bgez %173, Volgende
        nop
        xor  %250, %250, minus1
        and  %130, %205, %221           ; alle drie buiten dezelfde rand: niets te zien
        and  %130, %130, %237
        bnez %130, Volgende
        or   %131, %205, %221
        or   %131, %131, %237
        bnez %131, Knip
        nop
        rjmpl Opzet
        nop
Volgende: add %252, %252, %242
        sr   %130, %252, #12
        sub  %130, %130, #7
        bnez %130, Tel
        sub  %249, %249, #1
        add  %252, %172, zero
Tel:    bnez %249, Punt
        nop
        rjmp Lus
        nop

; ---- hoekpunt in venster 3: kant bepalen en, als het in beeld ligt, de plaats op het scherm
Beeldplaats:
        sub  %130, zero, s3[12]
        clip s3[10], s3[12]
        clip %130, s3[10]
        clip s3[11], s3[12]
        clip %130, s3[11]
        clip %241, s3[12]
        and  %131, clip, #0x7C          ; 64 rechts, 32 links, 16 boven, 8 onder, 4 te dichtbij
        bnez %131, Buiten
        add  s3[13], %131, zero
        seedsr %132, s3[12], #18        ; 4/w, 30 cijfers achter de komma
        mulsr24 %133, s3[12], %132
        sub  %133, %240, %133
        mulsr24 %132, %132, %133
        add  s3[4], %132, zero
        mulsr32vs %134, s3[10], %132
        mulsr24vs s3[2], s3[14], %132
        add  %134, %134, #4             ; anders komt de rand door afronden op -1/16
        sub  %135, %135, #4             ; de halve hoogte is negatief
        mulsr16v %134, %134, %188
        jmprl zero, (%254)
        addv s3[0], %134, %190
Buiten: jmprl zero, (%254)
        nop

; ---- een driehoek uit de vensters 0, 1 en 2
Opzet:  subv %130, %208, %192
        subv %132, %224, %208
        mul  %134, %130, %133
        mul  %135, %132, %131
        and  %136, %248, #8
        sub  %134, %134, %135           ; oppervlak x 2, met de draairichting als teken
        bez  %134, Terug
        nop
        bez  %136, Orde
        xor  %135, %134, %250
        bgez %135, Terug
        nop
Orde:   and  %136, %248, #64
        bnez %136, Kort
        nop
        sort %225, %209, %193           ; A, B, C van boven naar onder
        subv %130, s0[0], s1[0]         ; AB
        subv %132, s1[0], s2[0]         ; BC
        abs  %136, %130
        abs  %137, %131
        abs  %138, %132
        abs  %139, %133
        mul  %134, %130, %133
        mul  %135, %132, %131
        or   %136, %136, %137
        or   %138, %138, %139
        or   %136, %136, %138
        sub  %134, %134, %135           ; oppervlak x 2 in 1/256 punt
        seedsr %137, %136, #1
        add  %138, scale, zero          ; b: bits van de langste rand
        abs  %137, %134
        seedsr %139, %137, #1
        add  %139, scale, zero          ; o: bits van het oppervlak
        sr   %140, seed, #1
        sub  %141, %138, %139
        add  %141, %141, #9
        max  %141, %141, #0             ; n: zoveel bits gaan de hellingen aan het eind omhoog (kleine driehoeken)
        sub  %142, %141, #11
        bgez %142, Terug                ; dunner dan 1/64 punt
        li   %143, #31
        sub  %143, %143, %139
        sl   %144, %137, %143
        mulsr31 %144, %144, %140        ; een Newton-stap: 1/oppervlak
        li   %145, #40
        sub  %145, %145, %139
        sub  %145, %145, %141
        sub  %144, %255, %144
        sl   %144, %144, #1
        mulsr31 %140, %140, %144
        asr  %146, %134, #31
        and  %147, %134, msb            ; teken voor triangleCMD
        xor  %140, %140, %146
        sub  %140, %140, %146
        sl   %130, %130, %145
        sl   %131, %131, %145
        sl   %132, %132, %145
        sl   %133, %133, %145
        mulsr32vs %130, %130, %140
        mulsr32vs %132, %132, %140
        and  %136, %248, #18
        subv %148, s0[2], s1[2]
        subv %150, s1[2], s2[2]
        mulsr32vs %142, %148, %133
        mulsr32vs %144, %150, %131
        mulsr32vs %150, %150, %130
        mulsr32vs %148, %148, %132
        subv %150, %150, %148        ; per y
        subv %148, %142, %144        ; per x
        sub %152, s0[4], s1[4]
        sub %153, s1[4], s2[4]
        mulsr32 %142, %152, %133
        mulsr32 %143, %153, %131
        mulsr32 %153, %153, %130
        mulsr32 %152, %152, %132
        sub %153, %153, %152        ; per y
        sub %152, %142, %143        ; per x
        bnez %136, Kleur
        nop
        add  fifo, %243, zero
        add  fifo, s0[0], zero
        add  fifo, s0[1], zero
        add  fifo, s1[0], zero
        add  fifo, s1[1], zero
        add  fifo, s2[0], zero
        add  fifo, s2[1], zero
        add  fifo, %244, zero
        add  fifo, s0[2], zero
        add  fifo, s0[3], zero
        add  fifo, s0[4], zero
        add  fifo, %244, #0x20
        sl   fifo, %148, %141
        sl   fifo, %149, %141
        sl   fifo, %152, %141
        add  fifo, %246, zero
        sl   fifo, %150, %141
        sl   fifo, %151, %141
        sl   fifo, %153, %141
        jmprl zero, (%254)
        add  fifo, %147, zero
Kleur:  subv %134, s0[6], s1[6]
        subv %136, s1[6], s2[6]
        mulsr32vs %142, %134, %133
        mulsr32vs %144, %136, %131
        mulsr32vs %136, %136, %130
        mulsr32vs %134, %134, %132
        subv %136, %136, %134        ; per y
        subv %134, %142, %144        ; per x
        subv %138, s0[8], s1[8]
        subv %154, s1[8], s2[8]
        mulsr32vs %142, %138, %133
        mulsr32vs %144, %154, %131
        mulsr32vs %154, %154, %130
        mulsr32vs %138, %138, %132
        subv %154, %154, %138        ; per y
        subv %138, %142, %144        ; per x
        add  fifo, %247, zero
        add  fifo, s0[0], zero
        add  fifo, s0[1], zero
        add  fifo, s1[0], zero
        add  fifo, s1[1], zero
        add  fifo, s2[0], zero
        add  fifo, s2[1], zero
        add  fifo, s0[6], zero
        add  fifo, s0[8], zero
        add  fifo, s0[9], zero
        add  fifo, zero, zero
        add  fifo, s0[7], zero
        add  fifo, s0[2], zero
        add  fifo, s0[3], zero
        add  fifo, s0[4], zero
        sl   fifo, %134, %141
        sl   fifo, %138, %141
        sl   fifo, %139, %141
        add  fifo, zero, zero
        sl   fifo, %135, %141
        sl   fifo, %148, %141
        sl   fifo, %149, %141
        sl   fifo, %152, %141
        sl   fifo, %136, %141
        sl   fifo, %154, %141
        sl   fifo, %155, %141
        add  fifo, zero, zero
        sl   fifo, %137, %141
        sl   fifo, %150, %141
        sl   fifo, %151, %141
        sl   fifo, %153, %141
        jmprl zero, (%254)
        add  fifo, %147, zero
; ---- KORT: alleen de hoekpunten die de processor nog niet heeft
Kort:   sr   %136, %248, #1
        sr   %137, %248, #4
        or   %136, %136, %137
        and  %136, %136, #1             ; met kleur
        sl   %130, %136, #3
        sl   %131, %213, #1
        sl   %132, %229, #2
        or   %130, %130, %197
        or   %131, %131, %132
        or   %130, %130, %131
        or   fifo, %130, msb
        lui  %137, #0x10
        sub  %137, %137, #1             ; grootste kleur
        bez  %197, KortA
        sl   %130, %192, #16
        add  %197, zero, zero
        and  %131, %193, h1msk
        or   fifo, %130, %131
        add  fifo, %194, zero
        add  fifo, %195, zero
        bez  %136, KortA
        add  fifo, %196, zero
        min  %130, %198, %137
        min  %131, %200, %137
        min  %132, %201, %137
        sr   %130, %130, #9
        sr   %131, %131, #9
        sr   %132, %132, #10
        sl   %130, %130, #21
        sl   %131, %131, #10
        or   %130, %130, %131
        or   fifo, %130, %132
KortA:
        bez  %213, KortB
        sl   %130, %208, #16
        add  %213, zero, zero
        and  %131, %209, h1msk
        or   fifo, %130, %131
        add  fifo, %210, zero
        add  fifo, %211, zero
        bez  %136, KortB
        add  fifo, %212, zero
        min  %130, %214, %137
        min  %131, %216, %137
        min  %132, %217, %137
        sr   %130, %130, #9
        sr   %131, %131, #9
        sr   %132, %132, #10
        sl   %130, %130, #21
        sl   %131, %131, #10
        or   %130, %130, %131
        or   fifo, %130, %132
KortB:
        bez  %229, KortC
        sl   %130, %224, #16
        add  %229, zero, zero
        and  %131, %225, h1msk
        or   fifo, %130, %131
        add  fifo, %226, zero
        add  fifo, %227, zero
        bez  %136, KortC
        add  fifo, %228, zero
        min  %130, %230, %137
        min  %131, %232, %137
        min  %132, %233, %137
        sr   %130, %130, #9
        sr   %131, %131, #9
        sr   %132, %132, #10
        sl   %130, %130, #21
        sl   %131, %131, #10
        or   %130, %130, %131
        or   fifo, %130, %132
KortC:
        nop
Terug:  jmprl zero, (%254)
        nop

; ---- afknippen: %131 = welke randen. De drie hoekpunten naar het geheugen, rand voor rand snijden, en de rest als waaier tekenen.
Knip:   add  %169, %131, zero
        li   %128, #0x4000
        li   %130, #0x4800
        sv   0(%128), %202
        sv   1(%128), %204
        sv   2(%128), %206
        sv   3(%128), %198
        sv   4(%128), %200
        sv   0(%130), %192
        sv   1(%130), %194
        sv   2(%130), %196
        sv   3(%130), %198
        sv   4(%130), %200
        sv   5(%130), %202
        sv   6(%130), %204
        sv   7(%130), %206
        sv   8(%128), %218
        sv   9(%128), %220
        sv   10(%128), %222
        sv   11(%128), %214
        sv   12(%128), %216
        sv   8(%130), %208
        sv   9(%130), %210
        sv   10(%130), %212
        sv   11(%130), %214
        sv   12(%130), %216
        sv   13(%130), %218
        sv   14(%130), %220
        sv   15(%130), %222
        sv   16(%128), %234
        sv   17(%128), %236
        sv   18(%128), %238
        sv   19(%128), %230
        sv   20(%128), %232
        sv   16(%130), %224
        sv   17(%130), %226
        sv   18(%130), %228
        sv   19(%130), %230
        sv   20(%130), %232
        sv   21(%130), %234
        sv   22(%130), %236
        sv   23(%130), %238
        li   %129, #3
        li   %130, #0x4400
        and  %139, %169, #4
        bez  %139, Rand0
        nop
        li   %132, #0
        li   %133, #0
        rjmpl Snij
        sr   %134, %241, #1
Rand0:
        and  %139, %169, #64
        bez  %139, Rand1
        nop
        sub  %132, zero, #128
        li   %133, #0
        rjmpl Snij
        li   %134, #0
Rand1:
        and  %139, %169, #32
        bez  %139, Rand2
        nop
        li   %132, #128
        li   %133, #0
        rjmpl Snij
        li   %134, #0
Rand2:
        and  %139, %169, #16
        bez  %139, Rand3
        nop
        li   %132, #0
        sub  %133, zero, #128
        rjmpl Snij
        li   %134, #0
Rand3:
        and  %139, %169, #8
        bez  %139, Rand4
        nop
        li   %132, #0
        li   %133, #128
        rjmpl Snij
        li   %134, #0
Rand4:
        sub  %130, %129, #3
        blz  %130, Herstel
        nop
        add  %170, %128, zero           ; volgende hoekpunt
        add  %171, %129, zero           ; nog te gaan
        add  %169, %250, zero           ; draairichting bewaren
        li   %251, #0x4000              ; venster
        xor  %250, %250, minus1
Waaier: add  seg, %251, zero
        add  s3[5], zero, #1
        lv   s3[10], 0(%170)
        lv   s3[12], 1(%170)
        lv   s3[14], 2(%170)
        lv   s3[6], 3(%170)
        lv   s3[8], 4(%170)
        max  s3[12], s3[12], %241
        sub  %130, zero, s3[12]         ; afronding bij het snijden: op de rand, niet erover
        min  s3[10], s3[10], s3[12]
        min  s3[11], s3[11], s3[12]
        max  s3[10], s3[10], %130
        max  s3[11], s3[11], %130
        rjmpl Beeldplaats
        add  %170, %170, #64
        sub  %171, %171, #1
        sub  %130, %129, %171
        sub  %130, %130, #3
        blz  %130, Stap                 ; de eerste twee hoekpunten geven nog geen driehoek
        nop
        xor  %250, %250, minus1
        rjmpl Opzet
        nop
Stap:   add  %251, %251, %242
        sr   %130, %251, #12
        sub  %130, %130, #7
        bnez %130, Nog
        nop
        li   %251, #0x5000
Nog:    bnez %171, Waaier
        nop
        add  %250, %169, zero
Herstel: li  %130, #0x4800
        lv   %192, 0(%130)
        lv   %194, 1(%130)
        lv   %196, 2(%130)
        lv   %198, 3(%130)
        lv   %200, 4(%130)
        lv   %202, 5(%130)
        lv   %204, 6(%130)
        lv   %206, 7(%130)
        lv   %208, 8(%130)
        lv   %210, 9(%130)
        lv   %212, 10(%130)
        lv   %214, 11(%130)
        lv   %216, 12(%130)
        lv   %218, 13(%130)
        lv   %220, 14(%130)
        lv   %222, 15(%130)
        lv   %224, 16(%130)
        lv   %226, 17(%130)
        lv   %228, 18(%130)
        lv   %230, 19(%130)
        lv   %232, 20(%130)
        lv   %234, 21(%130)
        lv   %236, 22(%130)
        lv   %238, 23(%130)
        add  %197, zero, #1             ; de processor heeft nu andere hoekpunten op deze plaatsen
        add  %213, zero, #1
        rjmp Volgende
        add  %229, zero, #1

; ---- Snij: veelhoek %128 met %129 hoekpunten langs een rand; binnen is w/2 + x*%132/256 + y*%133/256 - %134 >= 0. Uitkomst weer in %128 en %129.
Snij:   bez  %129, Terug                ; niets meer over
        sl   %135, %129, #6
        add  %135, %135, %128
        sub  %135, %135, #64
        lv   %150, 0(%135)              ; het laatste hoekpunt is het vorige van het eerste
        lv   %152, 1(%135)
        lv   %154, 2(%135)
        lv   %156, 3(%135)
        lv   %158, 4(%135)
        mulsr8 %136, %150, %132
        mulsr8 %137, %151, %133
        add  %136, %136, %137
        asr  %139, %152, #1
        add  %136, %136, %139
        sub  %136, %136, %134           ; afstand tot de rand
        add  %135, %128, zero           ; lezen
        add  %138, %130, zero           ; schrijven
Zijde:  lv   %140, 0(%135)
        lv   %142, 1(%135)
        lv   %144, 2(%135)
        lv   %146, 3(%135)
        lv   %148, 4(%135)
        add  %135, %135, #64
        mulsr8 %137, %140, %132
        mulsr8 %139, %141, %133
        asr  %131, %142, #1
        add  %137, %137, %139
        add  %137, %137, %131
        sub  %137, %137, %134
        xor  %139, %136, %137
        bgez %139, Zelfde
        abs  %139, %136
        abs  %131, %137
        add  %131, %131, %139
        seedsr %170, %131, #1           ; waar op de zijde: |vorige| / (|vorige| + |deze|)
        li   %171, #31
        sub  %171, %171, scale
        sr   %170, seed, #1
        sl   %131, %131, %171
        sl   %139, %139, %171
        mulsr31 %131, %131, %170
        sub  %131, %255, %131
        sl   %131, %131, #1
        mulsr31 %170, %170, %131
        mulsr31 %139, %139, %170
        asr  %139, %139, #4             ; 24 cijfers achter de komma
        subv %170, %140, %150
        mulsr24vs %170, %170, %139
        addv %170, %170, %150
        sv   0(%138), %170
        subv %170, %142, %152
        mulsr24vs %170, %170, %139
        addv %170, %170, %152
        sv   1(%138), %170
        subv %170, %144, %154
        mulsr24vs %170, %170, %139
        addv %170, %170, %154
        sv   2(%138), %170
        subv %170, %146, %156
        mulsr24vs %170, %170, %139
        addv %170, %170, %156
        sv   3(%138), %170
        subv %170, %148, %158
        mulsr24vs %170, %170, %139
        addv %170, %170, %158
        sv   4(%138), %170
        add  %138, %138, #64
Zelfde: blz  %137, Buit
        nop
        sv   0(%138), %140
        sv   1(%138), %142
        sv   2(%138), %144
        sv   3(%138), %146
        sv   4(%138), %148
        add  %138, %138, #64
Buit:   addv %150, %140, zero
        addv %152, %142, zero
        addv %154, %144, zero
        addv %156, %146, zero
        addv %158, %148, zero
        sub  %129, %129, #1
        bnez %129, Zijde
        add  %136, %137, zero
        sub  %129, %138, %130
        sr   %129, %129, #6
        add  %131, %128, zero           ; de twee plaatsen ruilen
        add  %128, %130, zero
        jmprl zero, (%254)
        add  %130, %131, zero
