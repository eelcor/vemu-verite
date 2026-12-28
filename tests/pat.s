; Patroonregister [S] 4.7: Pat, IPat, PatMode en PatOffset bij rdrawp, rdraw1 en tri. 565, 128 bytes per rij.
        .org 0x100
        lui  %160, #2          ; scissor links = 2, rechts = 0x7FF
        li   %161, #0x7FF
        add  %160, %160, %161
        spri spr14, %160
        sprii spr15, #0x7FF
        sprii spr6, #4         ; 565
        sprii spr3, #0x4000    ; doelstride 128
        sprii spr5, #0xC       ; kopieren
        lui  %162, #0x07E0     ; groen, herhaald over 32 bits
        li   %163, #0x07E0
        add  %162, %162, %163
        lui  %164, #0x001F     ; blauw, herhaald
        li   %165, #0x001F
        add  %164, %164, %165
        spri spr19, %162
        spri spr20, %164
        ; --- 0x4000: doorzichtig, 8 breed, 1011 1000; pixel x = 1 valt buiten de scissor maar telt mee
        sprii spr4, #0x4000
        lui  %166, #0xB800
        spri spr8, %166
        lui  %167, #1          ; PatEnable
        li   %168, #7
        add  %168, %168, %167
        spri spr12, %168
        lui  %170, #1          ; x
        lui  %171, #1          ; y
        stepv xy %170, %170, zero
        lui  %150, #7
        step cnt zero, %150, zero
        nop
        rdrawp zero, zero, zero
        ; --- 0x4400: ondoorzichtig, 4 breed, 1001, PatOffset 1; de tweede rij gaat verder waar de eerste stopte
        sprii spr4, #0x4400
        sprii spr14, #0x7FF
        lui  %166, #0x9000
        spri spr8, %166
        sprii spr13, #1
        lui  %167, #3          ; PatEnable en PatOpaque
        li   %169, #3
        add  %169, %169, %167
        spri spr12, %169
        li   %170, #0
        stepv xy %170, %170, zero
        lui  %150, #6
        step cnt zero, %150, zero
        nop
        rdrawp zero, zero, zero
        lui  %171, #2
        stepv xy %170, %170, zero
        step cnt zero, %150, zero
        nop
        rdrawp zero, zero, zero
        ; --- 0x4800: IPat vanaf een oneven byteadres; zet ook PatOffset op 0
        sprii spr4, #0x4800
        lui  %172, #0x11A0
        li   %173, #0x3000
        sw   0(%173), %172
        sw   1(%173), zero
        sprii spr13, #5
        li   %173, #0x3001
        spri spr10, %173
        spri spr12, %168       ; weer doorzichtig, 8 breed
        stepv xy %170, %170, zero
        step cnt zero, %150, zero
        nop
        rdrawp zero, zero, zero
        ; --- 0x4C00: rdraw1, elke derde pixel van een diagonaal
        sprii spr4, #0x4C00
        sprii spr19, #0xFF00   ; groen als 8888
        sprii spr20, #0xFF     ; blauw als 8888
        lui  %166, #0x8000
        spri spr8, %166
        li   %174, #2
        lui  %167, #1
        add  %174, %174, %167
        spri spr12, %174
        li   drawctl, #2
        li   %176, #0
        li   %177, #0
        lui  %178, #1
        lui  %179, #1
        lui  %150, #8
        step cnt zero, %150, zero
        nop
        rdraw1 %176, %176, %178
        ; --- 0x5000: tri als span, ondoorzichtig, 1000 0000: naar rechts (rij 3) en naar links (rij 5)
        sprii spr4, #0x5000
        spri spr8, %166
        lui  %167, #2
        add  %168, %168, %167
        spri spr12, %168
        li   drawctl, #0xB
        lui  a0, #2
        lui  a16, #7
        lui  a1, #3
        li   q0, #4
        tri  %176, %176, zero
        spri spr8, %166
        lui  a0, #7
        lui  a16, #2
        lui  a1, #5
        lui  %180, #0x8000
        add  q0, q0, %180      ; bit 31: stapt naar links
        tri  %176, %176, zero
        halt #17
