; step r/v (0xD2): S1 oneven telt als step v; beide even is step r
        .org 0x100
        li   %162, #0x1234
        lui  %163, #7
        step v %163, %163, zer1
        .word 0xD2000001        ; step v zero, zero, zer1
        lui  %164, #0xFFE0
        li   %165, #0x0800
        add  %164, %164, %165
        lw   %128, 242(%164)    ; V  [S] tabel 10, index 121
        step v %163, %163, zer1
        step r %162, %162, zero
        lw   %129, 242(%164)
        halt #21
