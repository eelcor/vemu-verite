; water.s - spiegelend water met een berekening per pixel ("pixelshader"). Eigen code, los van de Rendition-microcode.
;
; Beeld 320x240 in 565. Boven: lucht en ballon, door de Pixel Engine gekopieerd. Onder: water. Per waterpixel telt de RISC
; twee golfkaarten op die langs elkaar schuiven, en maakt daar U, V en mist van:
;   U = X + helling_x * schaal      V = spiegelrij + helling_z * schaal      mist = hoeveel spiegeling, hoeveel waterkleur
; De textuur is het zojuist getekende bovenste deel van hetzelfde beeld. Wat daar beweegt, spiegelt dus vanzelf mee.
;
; Per beeld vier FIFO-woorden: doeladres (deelbaar door 8), tijd (16.16, 0 tot 128 = één ronde), ballon (x << 16 | y),
; blok (0, 1 of 2 = één berekening per 1, 2 of 4 pixels).
; Geheugen, gevuld door de host:
;   0x1000   rijtabel, 120 x 32 bytes: x-begin, x-stap, schaal U, schaal V, diepte, spiegelrij, mist, -   (16.16)
;   0x10000  golfkaart 128 x 128, per punt helling_x << 16 | helling_z (beide met teken; twee opgeteld passen in 16 bits)
;   0x20000  lucht 320 x 120, 565          0x34000  ballon 64 x 48, 565, sleutelkleur F81F
        .org 0x100
        andn flag, flag, #8     ; instructiecache aan
        li   drawctl, #0x0154   ; draw2: (X, U) en (mist, V)
        sprii spr6, #4          ; 565
        sprii spr14, #320       ; scissor
        sprii spr15, #240
        lui  %176, #0xF81F
        li   %177, #0xF81F
        add  %176, %176, %177
        spri spr23, %176        ; ChromaColor
        spri spr26, minus1
        li   %177, #0x3038
        lui  %176, #0x0008      ; waterkleur (mist): 08 30 38
        add  %176, %176, %177
        spri spr21, %176
        lui  %176, #119         ; textuur 320 x 120, begrensd op de randen
        li   %177, #319
        add  %176, %176, %177
        spri spr2, %176
        lui  %238, #1           ; 0x10000 = golfkaart
        lui  %239, #1
        li   %234, #0x1FC       ; kolom * 4
        li   %235, #0xFE00      ; rij * 512
        li   %236, #4
        lui  %237, #320

Beeld:  add  %180, fifo, zero   ; doel
        add  %181, fifo, zero   ; tijd
        add  %182, fifo, zero   ; ballon
        add  %183, fifo, zero   ; blok
        spri spr4, %180

        ; ---- lucht: 120 regels kopiëren
        lui  %176, #2
        spri spr0, %176
        sprii spr1, #0x10
        sprii spr5, #0xC
        sprii spr3, #0x4242     ; bron en doel 640 bytes per regel
        lui  %177, #320
        stepv xy %178, zero, zero
        step u  %178, zer1, zero
        step cnt %178, %177, zero
        add  %185, zero, zero   ; V
        add  %186, zero, zero
        add  %187, zero, zero   ; Y
        add  %188, zero, zero
        add  %189, if1_0, zero
        li   %190, #120
Lucht:  step v %185, %185, if1_0
        sub  %190, %190, #1
        bnez %190, Lucht
        rdrawpxy %186, %186, %188

        ; ---- ballon: 48 regels met sleutelkleur
        lui  %176, #3
        li   %177, #0x4000
        add  %176, %176, %177
        spri spr0, %176
        sprii spr1, #0x810
        sprii spr3, #0x4240     ; bron 128 bytes per regel
        getxy %192, %182        ; %192 = X, %193 = Y
        step x %178, %192, zero
        lui  %177, #64
        step cnt %178, %177, zero
        add  %185, zero, zero
        add  %187, %193, zero
        li   %190, #48
Ballon: step v %185, %185, if1_0
        sub  %190, %190, #1
        bnez %190, Ballon
        rdrawpxy %186, %186, %188

        ; ---- water
        spri spr0, %180         ; de textuur is het beeld zelf
        lui  %176, #1
        li   %177, #0x8014      ; 565, vervangen, U en V begrensd
        add  %176, %176, %177
        spri spr1, %176
        lui  %176, #0x20
        add  %176, %176, #0xC   ; mist aan
        spri spr5, %176
        sprii spr3, #0x4242
        sl   %230, if1_0, %183  ; pixels per berekening
        add  %224, if1_0, zero  ; stappen binnen een blok: X en U + 1, mist en V gelijk
        add  %225, if1_0, zero
        add  %226, zero, zero
        add  %227, zero, zero
        li   %229, #320
        sr   %229, %229, %183   ; berekeningen per regel
        li   %231, #0x1000      ; rijtabel
        lui  %195, #120         ; Y
        li   %232, #120

Rij:    lv   %200, 0(%231)      ; x-begin, x-stap
        lv   %202, 1(%231)      ; schaal U, schaal V
        lv   %204, 2(%231)      ; diepte, spiegelrij
        lv   %206, 3(%231)      ; mist
        step y %195, %195, if1_0
        add  %176, %204, %181   ; kaart 1: komt naar je toe
        asr  %177, %204, #2
        add  %177, %177, %204   ; kaart 2: 1,25 keer zo fijn, schuift opzij en van je af
        sub  %177, %177, %181
        sr   %176, %176, #7
        sr   %177, %177, #7
        andvs %176, %176, %235
        addv %208, %176, %238   ; begin van de twee kaartregels
        add  %210, %200, zero   ; x in kaart 1
        asr  %176, %200, #2
        add  %211, %176, %200
        add  %211, %211, %181   ; x in kaart 2
        asr  %176, %201, #2
        add  %213, %176, %201
        add  %212, %201, zero
        sl   %212, %212, %183
        sl   %213, %213, %183
        add  %220, zero, zero   ; X
        add  %233, %229, zero

        bnez %183, Pixel
        add  %207, %205, zero           ; spiegelrij naast mist, voor addv
        ; blok 0: elke pixel zijn eigen berekening, vier per lus
        step cnt %178, %237, zero
        li   %233, #80
Snel:
        mulsr16vs %214, %210, %236      ; kolom * 4 voor beide kaarten
        andvs %214, %214, %234
        addv %214, %214, %208
        lw   %216, 0(%214)
        lw   %217, 0(%215)
        addv %210, %210, %212
        add  %216, %216, %217           ; helling_x en helling_z in één optelling
        sl   %217, %216, #16
        mulsr16v %218, %216, %202
        add  %221, %220, %218           ; U
        asr  %218, %217, #7
        addv %222, %206, %218           ; mist en V samen
        draw2 %220, %220, %224          ; telt X op en Cnt af
        mulsr16vs %214, %210, %236      ; kolom * 4 voor beide kaarten
        andvs %214, %214, %234
        addv %214, %214, %208
        lw   %216, 0(%214)
        lw   %217, 0(%215)
        addv %210, %210, %212
        add  %216, %216, %217           ; helling_x en helling_z in één optelling
        sl   %217, %216, #16
        mulsr16v %218, %216, %202
        add  %221, %220, %218           ; U
        asr  %218, %217, #7
        addv %222, %206, %218           ; mist en V samen
        draw2 %220, %220, %224          ; telt X op en Cnt af
        mulsr16vs %214, %210, %236      ; kolom * 4 voor beide kaarten
        andvs %214, %214, %234
        addv %214, %214, %208
        lw   %216, 0(%214)
        lw   %217, 0(%215)
        addv %210, %210, %212
        add  %216, %216, %217           ; helling_x en helling_z in één optelling
        sl   %217, %216, #16
        mulsr16v %218, %216, %202
        add  %221, %220, %218           ; U
        asr  %218, %217, #7
        addv %222, %206, %218           ; mist en V samen
        draw2 %220, %220, %224          ; telt X op en Cnt af
        mulsr16vs %214, %210, %236      ; kolom * 4 voor beide kaarten
        andvs %214, %214, %234
        addv %214, %214, %208
        lw   %216, 0(%214)
        lw   %217, 0(%215)
        addv %210, %210, %212
        add  %216, %216, %217           ; helling_x en helling_z in één optelling
        sl   %217, %216, #16
        mulsr16v %218, %216, %202
        add  %221, %220, %218           ; U
        asr  %218, %217, #7
        addv %222, %206, %218           ; mist en V samen
        draw2 %220, %220, %224          ; telt X op en Cnt af
        sub  %233, %233, #1
        bnez %233, Snel
        nop
        rjmp RijKlaar
        nop

        ; blok 1 en 2: twee of vier pixels per berekening
Pixel:  mulsr16vs %214, %210, %236      ; kolom * 4 voor beide kaarten
        andvs %214, %214, %234
        addv %214, %214, %208
        addv %210, %210, %212
        lw   %216, 0(%214)
        lw   %217, 0(%215)
        sub  %233, %233, #1
        step cnt %178, %230, zero
        add  %216, %216, %217           ; helling_x en helling_z in één optelling; een overdracht van 1 valt niet op
        sl   %217, %216, #16
        mulsr16v %218, %216, %202
        asr  %222, %217, #7
        add  %221, %220, %218           ; U
        add  %223, %205, %219           ; V
        add  %222, %206, %222           ; mist
        rdraw2 %220, %220, %224
        bnez %233, Pixel
        add  %220, %220, %230

RijKlaar:
        sub  %232, %232, #1
        bnez %232, Rij
        add  %231, %231, #32
        rjmp Beeld
        nop
