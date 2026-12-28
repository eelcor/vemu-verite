; Kleurpijplijn: blending, mist, dithering en textuur; zelfde driehoek, telkens een ander doelgebied
        .org 0x100
        sprii spr14, #0x7FF    ; scissor: hele breedte en hoogte
        sprii spr15, #0x7FF
        sprii spr3, #0x4000    ; doel 128 B per rij
        li   drawctl, #0x0B
        lui  a0, #4            ; vorm als in triflat.s: (4,0)-(0,4)-(4,8), lange rand rechts
        li   a1, #0
        li   a16, #0
        lui  a17, #4
        lui  q1, #8
        li   a14, #0
        lui  a30, #0xFFFF
        lui  q14, #1
        lui  q0, #0x8000
        ; A: blending SrcAlpha / 1-SrcAlpha over een effen ondergrond, 8888, op 0x4000
        sprii spr4, #0x4000
        sprii spr6, #0xC
        lui  %180, #0x0
        li   %183, #0xC
        or   %180, %180, %183
        spri spr5, %180
        lui  %180, #0x20
        li   %183, #0x4060
        or   %180, %180, %183
        spri spr19, %180
        tri  %176, %190, %190
        lui  %180, #0x8
        li   %183, #0x32C
        or   %180, %180, %183
        spri spr5, %180
        lui  %180, #0x80FF
        li   %183, #0x0
        or   %180, %180, %183
        spri spr19, %180
        tri  %176, %190, %190
        ; B: mist met f = 64 op 0x4400
        sprii spr4, #0x4400
        lui  %180, #0x20
        li   %183, #0xC
        or   %180, %180, %183
        spri spr5, %180
        lui  %180, #0x0
        li   %183, #0xFF
        or   %180, %180, %183
        spri spr21, %180
        lui  %180, #0xFFFF
        li   %183, #0x0
        or   %180, %180, %183
        spri spr19, %180
        lui  a9, #64
        tri  %176, %190, %190
        ; C: dithering naar 565 op 0x4800
        sprii spr4, #0x4800
        sprii spr6, #4
        lui  %180, #0x10
        li   %183, #0xC
        or   %180, %180, %183
        spri spr5, %180
        lui  %180, #0xFF84
        li   %183, #0x8484
        or   %180, %180, %183
        spri spr19, %180
        tri  %176, %190, %190
        ; D: textuur 2x2, 565, vervangen, U = 5 en V = 1 (herhalen via de maskers) op 0x4C00
        sprii spr4, #0x4C00
        sprii spr0, #0x3000
        lui  %180, #0x0
        li   %183, #0xC
        or   %180, %180, %183
        spri spr5, %180
        sprii spr48, #4        ; SrcFmt 565
        sprii spr49, #0x10     ; SrcFunc vervangen
        sprii spr58, #0x10     ; SrcStride1 = 1 -> 16 B
        lui  %180, #0x1
        li   %183, #0x1
        or   %180, %180, %183
        spri spr2, %180
        li   %182, #0x3012     ; texel (1,1)
        li   %183, #0x1234
        sh   0(%182), %183
        lui  a12, #5
        lui  a13, #1
        tri  %176, %190, %190
        halt #13
