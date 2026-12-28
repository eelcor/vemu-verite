; draw1-5 / rdraw1-5 en de vormen van tri (lijn, span, dot, swapxy). 565, 128 bytes per rij.
        .org 0x100
        sprii spr14, #0x7FF    ; scissor
        sprii spr15, #0x7FF
        sprii spr6, #4         ; 565
        sprii spr3, #0x4000    ; doelstride 128 (stride van Z en bron = 0)
        sprii spr5, #0xC       ; kopieren
        ; --- 0x4000: rdraw3 met (X,Y) (Z,R) (G,B): (1,2) -> 6 pixels, dy = 0,5; rood 0, 40, 80...
        sprii spr4, #0x4000
        li   drawctl, #0x0192
        lui  %176, #1
        lui  %177, #2
        li   %178, #0
        li   %179, #0
        lui  %180, #255
        li   %181, #0
        lui  %192, #1
        li   %193, #0x8000
        li   %194, #0
        lui  %195, #40
        li   %196, #0
        li   %197, #0
        lui  %150, #6
        step cnt zero, %150, zero
        nop
        rdraw3 %176, %176, %192
        ; --- 0x4400: draw1 met (X,Y), Cnt = 2: de derde draw doet niets
        sprii spr4, #0x4400
        sprii spr19, #0xFF     ; blauw
        li   drawctl, #2
        lui  %200, #3
        lui  %201, #1
        lui  %202, #0xFFFF     ; dx = -1
        lui  %203, #2          ; dy = 2
        lui  %150, #2
        step cnt zero, %150, zero
        nop
        draw1 %200, %200, %202
        draw1 %200, %200, %202
        draw1 %200, %200, %202
        ; --- 0x4800: rdraw2 met Q: XShadow is de Y (pair1 = 15), (Q,U) (X,V), van onder naar boven
        sprii spr4, #0x4800
        sprii spr0, #0x3000    ; textuur: 8 texels op een rij
        sprii spr1, #0x14      ; 565, vervangen
        sprii spr2, #7         ; UMask 7, VMask 0
        li   %160, #0x3000
        li   %161, #0x1111
        sh   0(%160), %161
        li   %161, #0x2222
        sh   1(%160), %161
        li   %161, #0x3333
        sh   2(%160), %161
        li   %161, #0x4444
        sh   3(%160), %161
        li   drawctl, #0x008F
        lui  %204, #0x80       ; Q = 0,5
        li   %205, #0          ; U = 0
        lui  %206, #2          ; X = 2
        li   %207, #0          ; V = 0
        li   %208, #0
        li   %209, #0x8000     ; dU = 0,5: na deling door Q een hele texel
        li   %210, #0x8000     ; dX = 0,5
        li   %211, #0
        lui  %150, #5
        lui  %151, #0xFFFF
        step x zero, %150, %151       ; begint op y = 5, richting -1
        lui  %150, #4
        step cnt zero, %150, zero
        nop
        rdraw2 zero, %204, %208
        ; --- tri-vormen, drawctl = 0xB
        sprii spr1, #0
        sprii spr4, #0x4C00
        li   drawctl, #0xB
        sprii spr19, #0xFF00   ; groen
        lui  a0, #1            ; lijn (1; 0) naar beneden, dx/dy = 0,5
        li   a1, #0
        lui  q1, #6
        li   a14, #0x8000
        li   q0, #2
        tri  %176, %176, zero
        sprii spr4, #0x5000
        li   q0, #0x22         ; dezelfde lijn met swapxy
        tri  %176, %176, zero
        sprii spr4, #0x5400
        lui  a1, #6            ; aflopend: y = 6 .. 1
        li   q1, #0
        li   q0, #3
        tri  %176, %176, zero
        sprii spr4, #0x5800
        lui  a0, #2            ; span x = 2..6 op rij 3
        lui  a16, #7
        lui  a1, #3
        li   q0, #4
        tri  %176, %176, zero
        lui  a0, #4            ; dot: xTop + 1 = 5, rij 5
        lui  a1, #5
        li   q0, #6
        tri  %176, %176, zero
        add  %140, %176, zero  ; rdraw laat D staan
        add  %141, %200, zero  ; draw1: 3 - 2 = 1
        add  %142, %201, zero  ; 1 + 4 = 5
        halt #16
