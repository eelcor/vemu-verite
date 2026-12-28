; snelblt.s - snelle inlaadroute voor ColorSourceBlt (0x07) en DDColorSourceBlt (0x4E). Eigen code.
;
; De originele route kopieert elk woord met de RISC naar een regelbuffer en tekent die met de Pixel Engine
; (5 instructies per woord). Deze routine laat de Fill Engine de pixels met cbltf zelf uit de FIFO halen.
; cbltf kent geen scissor, ROP, patroon of chroma-key. Kan het beeld daardoor anders worden, dan gaat het
; werk terug naar de originele route. De toestand wordt teruggelezen uit de Pixel Engine [S] tabel 10.
;
; Binnenkomst: %160 = woorden per rij << 16, %161 = DstMode, %192/%193 = x/y << 16; in de FIFO staat (b<<16|h).
; Vast in de microcode: %227 = DstBase, %228 = Stride, %231 = regelbuffer, %232 = bytes per pixel.
; Gebruikt alleen registers die de originele route ook overschrijft; a0, a1 en a3 worden bewaard.

        .org 0x1DAC             ; DDColorSourceBlt: sprong naar de pixelroute; vertragingsslot (getxy) blijft staan
        rjmp FastColorBlt
        .org 0x1DC4             ; ColorSourceBlt: idem
        rjmp FastColorBlt

        .org 0x4ED8             ; ongebruikte ruimte achter de laatste routine
FastColorBlt:
        spri spr5, %161
        andvs %194, h0msk, fifo ; b << 16, h
        sub  fp, %161, #12      ; alleen kopiëren (ROP 0xC, verder niets aan)
        bnez fp, 0x1EB4
        lui  %166, #0xFFE0
        spri spr31, zero        ; wacht tot de Pixel Engine klaar is; de Fill Engine moet dat toch al
        li   %165, #0x0800
        add  %166, %166, %165   ; 0xFFE00800 = StateData
        nop
FCB_Wait:
        and  fp, flag, #2
        bnez fp, FCB_Wait
        nop
        ; --- toestand die nul verschil moet geven
        lw   %161, 2(%166)      ; SrcMode = 0x10 (kopie, geen chroma-key)
        lw   %162, 14(%166)     ; PMask = alles
        lw   %163, 24(%166)     ; PatMode = uit
        sub  %161, %161, #16
        sub  %162, %162, minus1
        or   %161, %161, %162
        or   %161, %161, %163
        mulsr16 %162, %194, %232 ; bytes per rij
        sr   %163, %160, #16
        add  %162, %162, #3
        sr   %162, %162, #2
        sub  %162, %162, %163   ; precies zoveel woorden als cbltf leest
        or   %161, %161, %162
        bnez %161, 0x1EB4
        ; --- rechthoek helemaal binnen de scissor: alle verschillen >= 0
        lw   %163, 28(%166)     ; ScissorX = L<<16 | R
        lw   %164, 30(%166)     ; ScissorY = T<<16 | B
        asr  %161, %192, #16    ; x
        asr  %162, %193, #16    ; y
        sr   %165, %194, #16    ; b
        sr   fp, %163, #16
        sub  fp, %161, fp       ; x - L
        add  %161, %161, %165
        andn %163, %163, msk12
        sub  %163, %163, %161   ; R - (x + b)
        or   fp, fp, %163
        sr   %163, %164, #16
        sub  %163, %162, %163   ; y - T
        or   fp, fp, %163
        add  %162, %162, %195
        andn %164, %164, msk12
        sub  %164, %164, %162   ; B - (y + h)
        or   fp, fp, %164
        li   %163, #2048        ; grens van het tekenvlak
        sub  %161, %163, %161
        sub  %162, %163, %162
        or   fp, fp, %161
        or   fp, fp, %162
        li   %163, #1984        ; langste regel voor cbltf
        sub  %163, %163, %165
        or   fp, fp, %163
        sub  %163, %165, #1     ; b en h minstens 1
        or   fp, fp, %163
        sub  %163, %195, #1
        or   fp, fp, %163
        blz  fp, 0x1EB4
        nop
        rjmp FCB_Launch
        lw   %162, 6(%166)      ; Stride

        .org 0x1DCC             ; de oude, nooit bereikte cbltf-route (tot 0x1EAC) maakt plaats voor de rest
FCB_Launch:
        lw   %196, 8(%166)      ; DstBase
        getpc %163              ; = adres van deze instructie + 8
        add  %163, %163, #124    ; FCB_Table
        sr   %161, %162, #8     ; DstStride0
        and  %161, %161, #7
        add  %161, %161, %161
        add  %161, %161, %163
        lh   %164, 0(%161)
        sr   %161, %162, #12    ; DstStride1
        and  %161, %161, #7
        add  %161, %161, %161
        add  %161, %161, %163
        lh   %161, 8(%161)
        add  %162, %164, %161   ; rijafstand in bytes
        mulsr16 %161, %193, %162
        mulsr16 %163, %192, %232
        addv %192, %128, zero   ; a0, a1 en a3 bewaren: MonoPatBlt vertrouwt op een eerder gezette a1
        add  %164, %196, %161
        add  %164, %164, %163   ; adres eerste pixel, %165 = breedte
        add  %163, %131, zero
        add  %128, %232, zero   ; formaat: bytes per pixel
        add  %129, minus1, zero ; schrijfmasker: alles
        add  %131, zero, zero   ; geen verschuiving
        spri spr0, %231         ; dezelfde eindtoestand als de originele route
        spri spr2, h1msk
        step v zer1, zer1, zer1
        spri spr4, %227
        spri spr3, %228
FCB_Row:
        sub  %195, %195, #1
        bgz  %195, FCB_Row
        cbltf %164, %164, %162
        addv %128, %192, zero   ; mag meteen terug: de Fill Engine heeft schaduwkopieën [S] 2.11
        rjmp 0x1000             ; volgende opdracht; de RISC wacht vanzelf op de FIFO
        add  %131, %163, zero
FCB_Table:                      ; DstStride0 en DstStride1 naar bytes [S] tabel 4.3a, per halfwoord
        .word 0x00000100
        .word 0x02000400
        .word 0x00040300
        .word 0x02400480
        .word 0x00000010
        .word 0x00200040
        .word 0x00800400
        .word 0x08001000
