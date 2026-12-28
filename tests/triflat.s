; tri-rasterisatie zonder driver: vlakke driehoek (4,0)-(0,4)-(4,8), 565, stride 128 B
; lange rand 0->2 verticaal (dx/dy 0), korte kant links -> q0 bit 31 = 1
        .org 0x100
        sprii spr14, #0x7FF    ; scissor: hele breedte en hoogte
        sprii spr15, #0x7FF
        sprii spr4, #0x4000    ; doeladres
        sprii spr6, #4         ; formaat 565
        sprii spr3, #0x4000    ; DstStride1 = 4 -> 128 bytes per rij
        sprii spr5, #0xC       ; ALUMode = kopiëren
        sprii spr19, #0xFF00   ; voorgrondkleur groen -> 0x07E0
        li   drawctl, #0x0B    ; schaduwregisters aan; geen gouraud, textuur of Z
        lui  a0, #4            ; XTop = 4.0
        li   a1, #0            ; YTop = 0.0
        li   a16, #0           ; XMid = 0.0
        lui  a17, #4           ; YMid = 4.0
        lui  q1, #8            ; YBot = 8.0
        li   a14, #0           ; dx/dy lange rand = 0
        lui  a30, #0xFFFF      ; dx/dy rand 0->1 = -1.0
        lui  q14, #1           ; dx/dy rand 1->2 = +1.0
        lui  q0, #0x8000       ; stap naar links
        tri  %176, %178, %180
        ; reciproke 1/3.0 via seedsr en twee Newton-stappen x = x*(2 - a*x)
        lui  %130, #3          ; a = 3.0
        lui  %131, #2          ; 2.0
        seedsr %128, %130, #2  ; benadering 2^32/a = 1/a in 16.16
        mulsr16 %132, %130, %128
        sub  %132, %131, %132
        mulsr16 %129, %128, %132
        mulsr16 %132, %130, %129
        sub  %132, %131, %132
        mulsr16 %129, %129, %132
        halt #10
