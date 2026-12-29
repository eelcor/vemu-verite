; tel.s - eigen microcode voor de proeven, op de plaats van V2000GL.UC: telt alle woorden uit de FIFO op en stuurt de som na elk paar 8, 6 (zo begint gv_wissel).
; %140 = som, %130 = vorig woord
        .org 0x100
        li   %140, #0
        li   %130, #0
lus:    add  %128, fifo, zero
        add  %140, %140, %128
        sub  %131, %130, #8             ; was het vorige woord een 8,
        sub  %129, %128, #6             ; en dit een 6?
        add  %130, %128, zero
        bnez %129, lus
        nop
        bnez %131, lus
        nop
        rjmp lus
        add  fifo, %140, #0
