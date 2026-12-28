; tnl.s - transform en lighting op de RISC-kern: de pc stuurt per beeld alleen een matrix en een licht. Eigen code, los van
; de Rendition-microcode.
;
; Per beeld 23 FIFO-woorden: doeladres, aantal hoekpunten, aantal driehoeken (beide > 0), dan 16.16-getallen met teken:
;   m00 m10  m01 m11  m02 m12  tx ty      schermrichtingen; de host heeft rij 0 en 1 al met brandpunt/16 vermenigvuldigd
;   m20 m21  m22  tz                      diepte w, moet voor elk hoekpunt tussen 2,5 en 100 liggen (er is geen afsnijden)
;   lx ly lz                              richting naar het licht, in de assen van het model, lengte 1
;   hx hy hz                              richting halverwege licht en kijker (glans), idem
;   omgevingslicht, sterkte van het licht
; Geheugen, gevuld door de host:
;   0x10000  hoekpunten, 32 bytes: x y, z nz, nx ny, kleur 00RRGGBB, -       (16.16)
;   0x30000  driehoeken, 16 bytes: drie adressen in de uitvoertabel, -
;   0x50000  uitvoertabel, 32 bytes: x y (scherm), z r, g b, -               z 21.11, rest 16.16
;   0x70000  achtergrond 320 x 240, 565      0xA0000  Z-buffer 320 x 240
        .org 0x100
        andn flag, flag, #8     ; instructiecache aan
        sprii spr6, #4          ; 565
        sprii spr14, #320       ; scissor
        sprii spr15, #240
        lui  %176, #0x0042      ; bron, doel en Z: 640 bytes per regel
        li   %177, #0x4242
        add  %176, %176, %177
        spri spr3, %176
        spri spr26, minus1
        lui  %176, #0xA
        spri spr16, %176        ; ZBase
        lui  %240, #0x80        ; 2,0 met 22 cijfers achter de komma
        li   %241, #320         ; schaal van Z
        lui  %242, #0x800
        sub  %242, %242, #1     ; Z op oneindig
        lui  %244, #160         ; midden van het beeld
        lui  %245, #120
        li   %246, #0xF000      ; hoekpunten op 1/16 pixel
        lui  %247, #0xFFFF
        add  %246, %246, %247
        li   %248, #0x400       ; kleinste breedte waar door gedeeld wordt: 1/64 pixel

Beeld:  add  %227, fifo, zero   ; doel
        add  %228, fifo, zero   ; hoekpunten
        add  %229, fifo, zero   ; driehoeken
        add  %180, fifo, zero   ; m00 m10
        add  %181, fifo, zero
        add  %182, fifo, zero   ; m01 m11
        add  %183, fifo, zero
        add  %184, fifo, zero   ; m02 m12
        add  %185, fifo, zero
        add  %186, fifo, zero   ; tx ty
        add  %187, fifo, zero
        add  %188, fifo, zero   ; m20 m21
        add  %189, fifo, zero
        add  %190, fifo, zero   ; m22
        add  %237, fifo, zero   ; tz
        add  %176, fifo, zero   ; lx ly
        add  %177, fifo, zero
        add  %191, fifo, zero   ; lz, naast m22
        add  %178, fifo, zero   ; hx hy
        add  %179, fifo, zero
        add  %236, fifo, zero   ; hz
        add  %238, fifo, zero   ; omgevingslicht
        add  %239, fifo, zero   ; sterkte
        spri spr4, %227

        ; ---- transform en lighting, per hoekpunt
        lui  %224, #1
        lui  %225, #5
        add  %226, %228, zero
Punt:   lv   %192, 0(%224)              ; x y
        lv   %194, 1(%224)              ; z nz
        lv   %196, 2(%224)              ; nx ny
        lw   %198, 6(%224)              ; kleur
        mulsr16vs %200, %180, %192      ; kolommen van de matrix maal x, y en z
        mulsr16vs %202, %182, %193
        mulsr16vs %204, %184, %194
        mulsr16v  %206, %188, %192      ; m20*x, m21*y
        mulsr16v  %208, %190, %194      ; m22*z, lz*nz
        mulsr16v  %210, %176, %196      ; lx*nx, ly*ny
        mulsr16v  %212, %178, %196      ; hx*nx, hy*ny
        mulsr16   %214, %236, %195      ; hz*nz
        addv %200, %200, %202
        addv %204, %204, %186
        add  %206, %206, %207
        add  %208, %208, %237
        addv %200, %200, %204           ; X Y
        add  %206, %206, %208           ; w
        seedsr %215, %206, #8           ; 1/w, 22 cijfers achter de komma
        add  %209, %209, %210
        add  %212, %212, %213
        add  %209, %209, %211           ; n.l
        mulsr16 %207, %206, %215        ; één Newton-stap
        add  %212, %212, %214           ; n.h
        max  %209, %209, #0
        sub  %207, %240, %207
        max  %212, %212, #0
        mulsr24 %215, %215, %207        ; 1/w, 20 cijfers achter de komma
        mulsr16 %209, %209, %239
        mulsr16 %212, %212, %212        ; glans: (n.h)^16
        mulsr16vs %200, %200, %215      ; schermplaats
        add  %209, %209, %238           ; licht
        mulsr16 %212, %212, %212
        mul  %214, %215, %241
        getra %216, %198                ; rood
        mulsr16 %212, %212, %212
        getgb %218, %198                ; groen, blauw
        addv %200, %200, %244
        mulsr16 %212, %212, %212
        mulsr16 %216, %216, %209
        mulsr16vs %218, %218, %209
        mul  %212, %212, #200
        sub  %220, %242, %214           ; z
        andvs %200, %200, %246
        add  %221, %216, %212
        addvs %218, %218, %212
        sv   0(%225), %200
        sv   1(%225), %220
        sv   2(%225), %218
        sub  %226, %226, #1
        add  %224, %224, #32
        bnez %226, Punt
        add  %225, %225, #32

        ; ---- achtergrond kopiëren en Z-buffer wissen
        lui  %176, #7
        spri spr0, %176
        sprii spr1, #0x10
        sprii spr5, #0xC
        lui  %177, #320
        stepv xy %178, zero, zero
        step u  %178, zer1, zero
        step cnt %178, %177, zero
        add  %185, zero, zero
        add  %186, zero, zero
        add  %187, zero, zero
        add  %188, zero, zero
        add  %189, if1_0, zero
        li   %190, #240
Achter: step v %185, %185, if1_0
        sub  %190, %190, #1
        bnez %190, Achter
        rdrawpxy %186, %186, %188
        li   a0, #4                     ; vullen per 4 bytes, alles 0xFFFF = oneindig ver
        add  a1, minus1, zero
        add  a2, minus1, zero
        li   a3, #0
        lui  %176, #0xA
        li   %177, #160                 ; 160 x 4 bytes per regel
        li   %178, #640
        li   %179, #0
        li   %190, #240
ZWis:   sub  %190, %190, #1
        bnez %190, ZWis
        fill %176, %176, %178

        ; ---- driehoeken
        lui  %176, #0x11
        li   %177, #0x100C              ; Z vergelijken (kleiner) en schrijven, dithering
        add  %176, %176, %177
        spri spr5, %176
        sprii spr1, #0
        li   drawctl, #0x11B            ; V2000-stand, Z en kleur itereren
        lui  %224, #3
Hoek:   lv   %234, 0(%224)              ; adressen van de drie hoekpunten
        lw   %236, 2(%224)
        sub  %229, %229, #1
        lv   %176, 0(%234)              ; x y
        lv   %192, 0(%235)
        lv   %208, 0(%236)
        subv %230, %192, %176
        subv %232, %208, %176
        mulsr16 %238, %230, %233        ; oppervlak x 2
        mulsr16 %239, %231, %232
        nop
        sub  %238, %238, %239
        blez %238, Weg                  ; achterkant of leeg
        add  %224, %224, #16
        sort %209, %193, %177           ; s0, s1, s2 = boven, midden, onder
        lv   %178, 1(%234)              ; z r
        lv   %180, 2(%234)              ; g b
        lv   %194, 1(%235)
        lv   %196, 2(%235)
        lv   %210, 1(%236)
        lv   %212, 2(%236)
        subv %230, s2[0], s0[0]         ; lange rand
        subv %232, s1[0], s0[0]         ; bovenste rand
        subv %234, s2[0], s1[0]         ; onderste rand
        seedsr %238, %231, #10          ; 1/dy, 24 cijfers achter de komma
        seedsr %239, %233, #10
        seedsr %236, %235, #10
        subv %182, s2[2], s0[2]         ; z r langs de lange rand
        mulsr24 a14, %230, %238         ; dx/dy van de drie randen
        mulsr24 a30, %232, %239
        mulsr24 q14, %234, %236
        mulsr16 %237, a14, %233
        subv %184, s2[4], s0[4]         ; g b langs de lange rand
        sub  %237, %232, %237           ; breedte bij het middelste hoekpunt
        mulsr24 q2, %182, %238          ; dz/dy
        and  q0, %237, msb              ; negatief: lange rand rechts
        abs  %237, %237
        max  %237, %237, %248
        mulsr24 q4, %183, %238          ; dr/dy
        seedsr %237, %237, #10          ; 1/breedte
        mulsr24vs q6, %184, %238        ; dg/dy, db/dy
        subv %186, s1[2], s0[2]
        subv %188, s1[4], s0[4]
        mulsr16 %190, q2, %233
        mulsr16 %191, q4, %233
        mulsr16vs %198, q6, %233
        subv %186, %186, %190
        subv %188, %188, %198
        mulsr24 a18, %186, %237         ; dz/dx
        mulsr24 a20, %187, %237         ; dr/dx
        mulsr24vs a22, %188, %237       ; dg/dx, db/dx
        addv a0, s0[0], zero            ; beginwaarden
        addv a16, s1[0], zero
        add  q1, s2[1], zero
        add  a2, s0[2], zero
        add  a4, s0[3], zero
        bnez %229, Hoek
        tri  a6, s0[4], zero            ; g b en starten
        rjmp Klaar
        nop
Weg:    bnez %229, Hoek
        nop
Klaar:  li   drawctl, #0
        rjmp Beeld
        nop
