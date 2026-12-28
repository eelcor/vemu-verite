; Regels uit hoofdstuk 2 en 3 die eerder verkeerd waren aangenomen
        .org 0x100
        li   %180, #0x2000
        li   %181, #0x5A5A
        sw   200(%180), %181       ; offset zonder teken: 0x2000 + 800
        li   %182, #0x2320
        lw   %128, 0(%182)         ; 0x5A5A
        li   %183, #5
        clip %183, #3              ; 1
        clip %183, #7              ; 0
        clip %183, #1              ; 1
        nop
        add  %129, clip, zero      ; 101 in b4:b2 = 0x14
        lui  %193, #5              ; 5.25, 5.5 en 5.75: tussen twee beeldregels
        or   %193, %193, e000
        lui  %209, #5
        or   %209, %209, if0_5
        lui  %177, #5
        or   %177, %177, c000
        sort %193, %209, %177
        nop
        nop
        nop
        add  %130, winclip, zero   ; vier enen: 0x3C
        lui  %193, #2
        lui  %209, #1
        lui  %177, #2
        sort %193, %209, %177      ; kleinste %209, dan bij gelijke waarden S1 (%177), dan S3
        nop
        nop
        nop
        add  %131, seg, zero       ; seed-index 0, 0x8000 | 0xC<<8 | 0xB<<4 | 0xD
        add  %132, winclip, zero   ; vier nullen
        li   %184, #8
        seedsr %185, %184, #0
        nop
        nop
        add  %133, scale, zero     ; plaats + 1 = 4
        add  %134, seed, zero      ; 2^31
        addv %136, swfifo, zero    ; één woord: even omgedraaid, oneven niet
        and  %135, flag, msb       ; FIFOInRdy: er staat nog een woord
        add  %138, fifo, zero
        and  %139, flag, msb       ; nu leeg
        halt #14
