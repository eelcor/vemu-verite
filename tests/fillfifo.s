; Fill Engine: cbltf (langer dan de FIFO, met chroma-key), cbrush8 en schrijfmasker
        .org 0x100
        li   a0, #0x82             ; 16 bpp, chroma-key aan
        add  a1, allfs, zero
        lui  a2, #0xBEEF           ; key, herhaald
        li   %180, #0xBEEF
        or   a2, a2, %180
        li   a3, #1                ; eerste pixel overslaan
        li   %176, #0x2000
        li   %177, #79
        nop
        cbltf %176, %176, zero     ; (1 + 79) pixels = 40 woorden
        li   a0, #2
        li   a3, #3
        lui  a8, #0x0001
        or   a8, a8, if1_0
        li   %180, #2
        or   a8, a8, %180          ; pixels 1, 2
        lui  a9, #3
        li   %180, #4
        or   a9, a9, %180          ; 3, 4
        lui  a10, #5
        li   %180, #6
        or   a10, a10, %180
        lui  a11, #7
        li   %180, #8
        or   a11, a11, %180
        li   %176, #0x2100
        li   %177, #8
        cbrush8 %176, %176, zero   ; begint bij pixel 3: 4 5 6 7 8 1 2 3
        lui  a1, #0x00FF
        li   %180, #0x00FF
        or   a1, a1, %180
        add  a2, allfs, zero
        li   %176, #0x2110
        li   %177, #2
        fill %176, %176, zero      ; alleen de lage byte van elke pixel
        halt #15
