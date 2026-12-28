; landschap.s - vlucht over een landschap met spiegelend meer. Eigen code, los van de Rendition-microcode.
;
; De host stuurt per beeld alleen de camera en een paar losse vlakken. De RISC maakt daar hoekpunten van: draaien, perspectief,
; mist en textuurcoördinaten. Elk punt levert twee schermplaatsen: die van de berg en die van zijn spiegelbeeld (hoogte -> -hoogte).
; Hoogte 0 is het water. Driehoeken die helemaal op 0 liggen worden niet getekend: daar is het meer.
;
; Opdrachten in de FIFO:
;   0  einde van het beeld
;   1  beeld beginnen: doeladres; wist ook de Z-buffer
;   2  vlakken: aantal, dan per vlak SrcBase, SrcMode, SrcMask, Stride, DstMode, kleur, mistkleur, drawctl, licht (zoals bij 4) en 4
;      hoekpunten A B C D van elk 7 woorden: X Y (16.16, op 1/16 pixel), Q F, UQ VQ, licht (0 tot 1). Driehoeken A B C en D C B, tegen de klok in op het scherm.
;      F is de mist of de alfa, naar keuze van drawctl.
;   3  terrein uitrekenen: eerste rij (adres), kolommen, rijen, dan per paar begin, stap per kolom, stap per rij:
;      A B (scherm maal w), w F, U V;  dan hoogte -> A, hoogte -> B
;   4  terrein tekenen: 0 = echt, 1 = spiegelbeeld; dan SrcBase, SrcMode, SrcMask, Stride, DstMode, mistkleur en het licht (0-255, 16.16):
;      zon rood, omgeving rood, zon groen, zon blauw, omgeving groen, omgeving blauw
;   5  licht en schaduw bijwerken, lijn voor lijn van de zon af: eerste lijn, stap naar de zon (1 of -1), aantal lijnen, schuif van het
;      lijnnummer, schuif binnen de lijn, verschuiving binnen de lijn, breuk daarvan (16.16), daling van de lichtstraal per lijn, zon x y z
; Geheugen: 0x8000 hoogtes 64 rijen x 128 kolommen (16.16; de tweede helft herhaalt de eerste), 0x10000 hoekpunten, 0x28000 Z-buffer,
;   0xD0000 licht (0 tot 1, zelfde indeling als de hoogtes), 0xD8000 hoogte van de schaduw | normaal x, 0xE0000 normaal y | normaal z
; Hoekpunt, 40 bytes: X Y, X Y gespiegeld, Q F, UQ VQ, licht -.  Q = 1/w (0.24).
;   Q b31 = te dichtbij, b5:b2 = buiten beeld (X<0, Y<0, X>320, Y>240); F b5:b2 = idem voor het spiegelbeeld, b6 = hoogte 0
        .org 0x100
        andn flag, flag, #8     ; instructiecache aan
        sprii spr6, #4          ; 565
        sprii spr14, #320       ; scissor
        sprii spr15, #240
        spri spr26, minus1
        lui  %176, #0x2
        li   %177, #0x8000
        add  %176, %176, %177
        spri spr16, %176        ; ZBase
        li   %248, #0x400               ; 1/64 pixel
        li   drawctl, #0

Lees:   add  %176, fifo, zero
        sub  %177, %176, #1
        bez  %177, Begin
        sub  %177, %176, #2
        bez  %177, Vlakken
        sub  %177, %176, #3
        bez  %177, Punten
        sub  %177, %176, #4
        bez  %177, Teken
        sub  %177, %176, #5
        bez  %177, Licht
        nop
        rjmp Lees
        nop

        ; ---------------------------------------------------------------- beeld beginnen
Begin:  spri spr4, fifo
        li   a0, #4             ; Z-buffer op 0 = oneindig ver
        add  a1, minus1, zero   ; schrijfmasker
        li   a2, #0
        li   a3, #0
        lui  %176, #0x2
        li   %177, #0x8000
        add  %176, %176, %177
        li   %177, #160         ; 160 x 4 bytes per regel
        li   %178, #640
        li   %179, #0
        li   %190, #240
ZWis:   sub  %190, %190, #1
        bnez %190, ZWis
        fill %176, %176, %178
        rjmp Lees
        nop

        ; ---------------------------------------------------------------- losse vlakken
Vlakken:
        add  %236, fifo, zero
VlakL:  spri spr0, fifo
        spri spr1, fifo
        spri spr2, fifo
        spri spr3, fifo
        spri spr5, fifo
        spri spr19, fifo
        spri spr21, fifo
        add  drawctl, fifo, zero
        add  %249, fifo, zero           ; kleur = omgeving + zon x licht
        add  %231, fifo, zero
        add  %232, fifo, zero
        add  %233, fifo, zero
        add  %234, fifo, zero
        add  %235, fifo, zero
        add  %192, fifo, zero
        add  %193, fifo, zero
        add  %194, fifo, zero
        add  %195, fifo, zero
        add  %196, fifo, zero
        add  %197, fifo, zero
        add  %198, fifo, zero
        add  %208, fifo, zero
        add  %209, fifo, zero
        add  %210, fifo, zero
        add  %211, fifo, zero
        add  %212, fifo, zero
        add  %213, fifo, zero
        add  %214, fifo, zero
        add  %224, fifo, zero
        add  %225, fifo, zero
        add  %226, fifo, zero
        add  %227, fifo, zero
        add  %228, fifo, zero
        add  %229, fifo, zero
        add  %230, fifo, zero
        add  %240, fifo, zero
        add  %241, fifo, zero
        add  %242, fifo, zero
        add  %243, fifo, zero
        add  %244, fifo, zero
        add  %245, fifo, zero
        rjmpl Twee
        add  %246, fifo, zero
        sub  %236, %236, #1
        bnez %236, VlakL
        nop
        li   drawctl, #0
        rjmp Lees
        nop

        ; ---------------------------------------------------------------- hoekpunten uitrekenen
Punten: add  %220, fifo, zero   ; hoogtes, eerste rij
        add  %221, fifo, zero   ; kolommen
        add  %222, fifo, zero   ; rijen
        add  %208, fifo, zero   ; begin: A B
        add  %209, fifo, zero
        add  %198, fifo, zero   ; per kolom
        add  %199, fifo, zero
        add  %214, fifo, zero   ; per rij
        add  %215, fifo, zero
        add  %210, fifo, zero   ; w F
        add  %211, fifo, zero
        add  %200, fifo, zero
        add  %201, fifo, zero
        add  %216, fifo, zero
        add  %217, fifo, zero
        add  %212, fifo, zero   ; U V
        add  %213, fifo, zero
        add  %202, fifo, zero
        add  %203, fifo, zero
        add  %218, fifo, zero
        add  %219, fifo, zero
        add  %204, fifo, zero   ; hoogte -> A, B
        add  %205, fifo, zero
        li   %206, #0x999A      ; kleinste w: 0,6
        lui  %224, #160         ; midden van het beeld
        lui  %225, #120
        lui  %226, #320
        lui  %227, #240
        li   %228, #0xF000      ; hoekpunten op 1/16 pixel
        lui  %229, #0xFFFF
        add  %228, %228, %229
        li   %229, #0xFF        ; vlaggen in F
        li   %230, #0x7FFF      ; 64 rijen van 512 bytes
        li   %231, #0x8000
        lui  %234, #0xD
        sub  %234, %234, %231
        lui  %223, #1           ; uitvoertabel
        add  %237, %221, zero   ; bewaren voor het tekenen
        add  %238, %222, zero

PRij:   addv %192, %208, zero
        addv %194, %210, zero
        addv %196, %212, zero
        add  %207, %221, zero
        add  %232, %220, zero
        add  %233, %220, %234           ; tabel met licht
PKol:   lw   %176, 0(%232)              ; hoogte
        lw   %236, 0(%233)              ; licht
        max  %177, %194, %206
        seedsr %178, %177, #10          ; Q = 1/w
        mulsr16vs %180, %204, %176      ; hoogte in A en B
        slt  %179, %194, %206           ; te dichtbij
        seq  %190, %176, #0             ; hoogte 0
        addv %184, %192, %180
        subv %186, %192, %180           ; spiegelbeeld
        mulsr24vs %188, %196, %178      ; UQ VQ
        mulsr24vs %184, %184, %178
        mulsr24vs %186, %186, %178
        andn %178, %178, #0x7F
        sl   %179, %179, #31
        addv %184, %184, %224
        addv %186, %186, %224
        andvs %184, %184, %228
        andvs %186, %186, %228
        clipv zero, %184
        clipv %184, %226
        or   %178, %178, %179
        or   %178, %178, winclip
        clipv zero, %186
        clipv %186, %226
        andn %179, %195, %229           ; F
        sl   %190, %190, #6
        or   %179, %179, %190
        or   %179, %179, winclip
        sv   0(%223), %184
        sv   1(%223), %186
        sv   2(%223), %178
        sv   3(%223), %188
        sw   8(%223), %236
        addv %192, %192, %198           ; volgende kolom
        addv %194, %194, %200
        sub  %207, %207, #1
        addv %196, %196, %202
        add  %232, %232, #4
        add  %233, %233, #4
        bnez %207, PKol
        add  %223, %223, #40

        addv %208, %208, %214
        addv %210, %210, %216
        addv %212, %212, %218
        li   %176, #512
        add  %220, %220, %176           ; volgende rij, met omloop na 64 rijen
        and  %176, %220, %230
        sub  %222, %222, #1
        bnez %222, PRij
        or   %220, %176, %231
        rjmp Lees
        nop

        ; ---------------------------------------------------------------- terrein tekenen
Teken:  add  %239, fifo, zero           ; 0 = echt, 1 = spiegelbeeld
        spri spr0, fifo
        spri spr1, fifo
        spri spr2, fifo
        spri spr3, fifo
        spri spr5, fifo
        spri spr21, fifo
        add  %249, fifo, zero           ; zon en omgeving, rood
        add  %231, fifo, zero
        add  %232, fifo, zero           ; zon groen blauw
        add  %233, fifo, zero
        add  %234, fifo, zero           ; omgeving groen blauw
        add  %235, fifo, zero
        li   drawctl, #0x9FB            ; Z, Q, U, V, kleur en mist itereren
        lui  %199, #1                   ; rij j
        mul  %201, %237, #40
        nop
        add  %200, %199, %201           ; rij j + 1
        sub  %202, %238, #1             ; rijen met cellen
        li   %215, #0x3C

TRij:   sub  %203, %237, #1             ; cellen in deze rij
        lv   %176, 2(%199)              ; linkerkolom
        lv   %178, 2(%200)
        nop
        andv %216, %176, %178
        or   %218, %176, %178
TKol:   lv   %176, 7(%199)              ; rechterkolom: Q F
        lv   %178, 7(%200)
        sub  %203, %203, #1
        andv %180, %176, %178
        or   %182, %176, %178
        andv %184, %216, %180           ; vlaggen die alle vier hebben
        or   %186, %218, %182           ; b31: minstens één te dichtbij
        bez  %239, TEcht
        and  %187, %184, %215
        and  %187, %185, %215           ; spiegelbeeld: vlaggen uit F
TEcht:  or   %186, %186, %185           ; b31: ook als alle vier geheel in de mist liggen
        and  %188, %185, #0x40
        and  %186, %186, msb
        or   %187, %187, %188
        addv %216, %180, zero
        or   %187, %187, %186
        bnez %187, TWeg
        add  %218, %182, zero
        bnez %239, TSpieg
        lv   %194, 2(%199)              ; A = (i, j)
        lv   %192, 0(%199)
        lv   %196, 3(%199)
        lw   %198, 8(%199)
        lv   %208, 5(%199)              ; B = (i+1, j)
        lv   %210, 7(%199)
        lv   %212, 8(%199)
        lw   %214, 18(%199)
        lv   %224, 0(%200)              ; C = (i, j+1)
        lv   %226, 2(%200)
        lv   %228, 3(%200)
        lw   %230, 8(%200)
        lv   %240, 5(%200)              ; D = (i+1, j+1)
        lv   %242, 7(%200)
        lw   %246, 18(%200)
        rjmpl Twee
        lv   %244, 8(%200)
        rjmp TWeg
        nop
TSpieg: lv   %192, 1(%199)              ; spiegelbeeld: B en C verwisseld, want links en rechts om draait ook om
        lv   %196, 3(%199)
        lw   %198, 8(%199)
        lv   %224, 6(%199)
        lv   %226, 7(%199)
        lv   %228, 8(%199)
        lw   %230, 18(%199)
        lv   %208, 1(%200)
        lv   %210, 2(%200)
        lv   %212, 3(%200)
        lw   %214, 8(%200)
        lv   %240, 6(%200)
        lv   %242, 7(%200)
        lw   %246, 18(%200)
        rjmpl Twee
        lv   %244, 8(%200)
TWeg:   add  %199, %199, #40
        bnez %203, TKol
        add  %200, %200, #40
        add  %199, %199, #40            ; laatste punt van de rij overslaan
        sub  %202, %202, #1
        bnez %202, TRij
        add  %200, %200, #40
        li   drawctl, #0
        rjmp Lees
        nop

        ; ---------------------------------------------------------------- licht en schaduw
        ; Schaduw: de lichtstraal die over het vorige punt aan de zonkant scheert, is hier 'daling' lager. Ligt hij boven het land, dan is het
        ; hier donker. Het vorige punt ligt meestal tussen twee rasterpunten in.
Licht:  add  %192, fifo, zero           ; lijn
        add  %193, fifo, zero           ; stap naar de zon
        add  %194, fifo, zero           ; aantal
        add  %195, fifo, zero           ; schuif lijn
        add  %196, fifo, zero           ; schuif binnen de lijn
        add  %197, fifo, zero           ; verschuiving
        add  %198, fifo, zero           ; breuk
        add  %199, fifo, zero           ; daling
        add  %200, fifo, zero           ; zon x
        add  %201, fifo, zero           ; zon y
        add  %202, fifo, zero           ; zon z
        li   %203, #0x8000              ; hoogtes
        lui  %204, #0xD                 ; licht
        add  %205, %204, %203           ; schaduw en normaal x
        lui  %206, #0xE                 ; normaal y en z
        sl   %207, if1_0, %196
        sr   %207, %207, #16            ; stap binnen de lijn
        li   %208, #63
        sl   %208, %208, %196           ; masker binnen de lijn
        li   %190, #256
        lui  %191, #1
LLijn:  add  %176, %192, %193
        and  %176, %176, #63
        sl   %209, %176, %195           ; vorige lijn
        sl   %210, %192, %195           ; deze lijn
        add  %209, %209, %205
        and  %211, %197, #63
        sl   %211, %211, %196
        add  %177, %209, %211
        lw   %212, 0(%177)              ; schaduw bij het eerste punt
        li   %213, #64
LPunt:  add  %211, %211, %207
        and  %211, %211, %208
        add  %177, %209, %211
        lw   %214, 0(%177)
        add  %178, %210, %205
        add  %179, %210, %203
        lw   %180, 0(%179)              ; hoogte
        lw   %181, 64(%178)             ; normaal
        add  %182, %210, %206
        sub  %176, %214, %212
        lw   %183, 0(%182)
        lw   %184, 64(%182)
        mulsr16 %176, %176, %198
        mulsr16 %181, %181, %200
        mulsr16 %183, %183, %201
        mulsr16 %184, %184, %202
        add  %176, %176, %212
        add  %212, %214, zero
        sub  %176, %176, %199           ; hoogte van de lichtstraal
        add  %181, %181, %183
        sub  %185, %180, %176
        add  %181, %181, %184           ; licht = normaal . zon
        sl   %185, %185, #2             ; zachte rand: kwart cel hoogte
        max  %181, %181, #0
        add  %185, %185, %191
        max  %176, %176, %180
        max  %185, %185, #0
        sw   0(%178), %176
        min  %185, %185, %191
        add  %186, %210, %204
        mulsr16 %181, %181, %185
        add  %187, %186, %190
        add  %210, %210, %207
        sw   0(%186), %181
        sub  %213, %213, #1
        bnez %213, LPunt
        sw   0(%187), %181              ; herhaling, 64 kolommen verder
        sub  %192, %192, %193
        and  %192, %192, #63
        sub  %194, %194, #1
        bnez %194, LLijn
        nop
        rjmp Lees
        nop

        ; ---------------------------------------------------------------- twee driehoeken: A B C en D C B
Twee:   add  %250, ra, zero
        subv %204, %224, %208           ; C - B, deelt de schuine zijde
        subv %176, %208, %192           ; B - A
        subv %178, %224, %192           ; C - A
        and  %206, %211, %227           ; hoogte 0 bij B en C
        mulsr24 %180, %176, %179        ; oppervlak x 2, exact in 24.8
        mulsr24 %181, %177, %178
        and  %182, %206, %195
        and  %182, %182, #0x40
        sub  %180, %180, %181
        bnez %182, Twee2                ; helemaal op het water
        nop
        bgez %180, Twee2                ; achterkant of leeg
        nop
        rjmpl Drie
        sort %209, %193, %225           ; s0, s1, s2 = boven, midden, onder
Twee2:  subv %176, %208, %240           ; B - D
        and  %182, %206, %243
        and  %182, %182, #0x40
        mulsr24 %180, %204, %177        ; (C - B) x (B - D)
        mulsr24 %181, %205, %176
        add  ra, %250, zero
        sub  %180, %180, %181
        bnez %182, Terug
        nop
        bgez %180, Terug
        nop
        sort %225, %241, %209

        ; ---------------------------------------------------------------- driehoek s0 s1 s2 voorbereiden en starten
Drie:   subv %176, s2[0], s0[0]         ; lange rand
        subv %178, s1[0], s0[0]         ; bovenste rand
        subv %180, s2[0], s1[0]         ; onderste rand
        seedsr %182, %177, #10          ; 1/dy, 24 cijfers achter de komma
        seedsr %183, %179, #10
        seedsr %184, %181, #10
        subv %186, s2[2], s0[2]         ; Q F langs de lange rand
        subv %188, s2[4], s0[4]         ; UQ VQ
        mulsr24 a14, %176, %182         ; dx/dy van de drie randen
        mulsr24 a30, %178, %183
        mulsr24 q14, %180, %184
        mulsr24vs %186, %186, %182
        mulsr16 %185, a14, %179
        mulsr24vs q12, %188, %182
        subv %180, s1[2], s0[2]
        sub  %185, %178, %185           ; breedte bij het middelste hoekpunt
        subv %190, s1[4], s0[4]
        and  q0, %185, msb              ; negatief: lange rand rechts
        abs  %185, %185
        max  %185, %185, %248           ; kleinste breedte waar door gedeeld wordt
        add  %207, %182, zero           ; bewaren voor het licht
        mulsr16vs %182, %186, %179
        seedsr %185, %185, #10          ; 1/breedte
        mulsr16vs %176, q12, %179
        add  q3, %186, zero
        subv %180, %180, %182
        sl   q2, %186, #2               ; Z = 4 Q
        subv %190, %190, %176
        mulsr24vs %180, %180, %185      ; dQ/dx dF/dx
        add  q9, %187, zero
        mulsr24vs a28, %190, %185       ; dUQ/dx dVQ/dx
        add  q5, %187, zero
        add  a19, %180, zero
        sl   a18, %180, #2
        add  a25, %181, zero
        add  a21, %181, zero
        sub  %176, s2[6], s0[6]         ; licht langs de lange rand
        mulsr24 %176, %176, %207
        sub  %177, s1[6], s0[6]
        mulsr16 %178, %176, %179
        mulsr16 q4, %249, %176          ; kleur = omgeving + zon x licht, dus de hellingen zijn zon x helling
        sub  %177, %177, %178
        mulsr16vs q6, %232, %176
        mulsr24 %177, %177, %185        ; per pixel
        mulsr16 %178, %249, s0[6]
        mulsr16vs %180, %232, s0[6]
        mulsr16 a20, %249, %177
        mulsr16vs a22, %232, %177
        add  a4, %178, %231
        addv a6, %180, %234
        addv a0, s0[0], zero            ; beginwaarden
        addv a16, s1[0], zero
        add  q1, s2[1], zero
        add  a3, s0[2], zero
        sl   a2, s0[2], #2
        add  a9, s0[3], zero
        add  a5, s0[3], zero
        jmprl zero, (ra)
        tri  a12, s0[4], zero           ; UQ VQ en starten
Terug:  jmprl zero, (ra)
        nop
