; ChromaKey [S] 4.14 bij rdrawp, rdraw1 en een schalende tri. 565, 128 bytes per rij; sleutel F81F.
        .org 0x100
        sprii spr14, #0x7FF
        sprii spr15, #0x7FF
        sprii spr6, #4
        sprii spr3, #0x4010    ; doelstride 128, bronstride 16
        sprii spr5, #0xC
        sprii spr0, #0x3000
        spri spr2, minus1
        sprii spr29, #0x80     ; AlphaThres
        lui  %164, #0xF81F
        li   %165, #0xF81F
        add  %164, %164, %165
        spri spr23, %164       ; ChromaColor
        spri spr26, minus1     ; ChromaMask
        li   %160, #0x3000     ; bron: rij 0 = 1111 F81F 2222 F800, rij 1 = 3333 4444
        li   %161, #0x1111
        sh   0(%160), %161
        li   %161, #0xF81F
        sh   1(%160), %161
        li   %161, #0x2222
        sh   2(%160), %161
        li   %161, #0xF800
        sh   3(%160), %161
        li   %161, #0x3333
        sh   8(%160), %161
        li   %161, #0x4444
        sh   9(%160), %161
        li   %161, #0x5555     ; doel vooraf vullen waar de sleutel valt
        li   %160, #0x4000
        sh   1(%160), %161
        sh   3(%160), %161
        li   %160, #0x4400
        sh   1(%160), %161
        sh   3(%160), %161
        li   %160, #0x4800
        sh   1(%160), %161
        sh   3(%160), %161
        li   %160, #0x4C00
        sh   1(%160), %161
        ; --- 0x4000: rdrawp, volledig masker
        li   %170, #0x0810     ; Replace + ChromaKey
        spri spr1, %170
        sprii spr4, #0x4000
        stepv xy zero, zero, zero
        lui  %150, #4
        step cnt zero, %150, zero
        nop
        rdrawp zero, zero, zero
        ; --- 0x4400: rdrawp, masker alleen op rood: F800 past nu ook
        lui  %171, #0xF800
        li   %172, #0xF800
        add  %171, %171, %172
        spri spr26, %171
        sprii spr4, #0x4400
        stepv xy zero, zero, zero
        lui  %150, #4
        step cnt zero, %150, zero
        nop
        rdrawp zero, zero, zero
        ; --- 0x4800: rdraw1 (X,U) zonder TranspReject: de sleutel wordt zwart
        spri spr26, minus1
        sprii spr4, #0x4800
        li   drawctl, #4
        li   %176, #0
        li   %177, #0
        lui  %178, #1
        lui  %179, #1
        stepv xy zero, zero, zero
        lui  %150, #4
        step cnt zero, %150, zero
        nop
        rdraw1 zero, %176, %178
        ; --- 0x4C00: idem met TranspReject: het doel blijft staan
        lui  %173, #0x0200
        li   %174, #0xC
        add  %173, %173, %174
        spri spr5, %173
        sprii spr4, #0x4C00
        stepv xy zero, zero, zero
        lui  %150, #4
        step cnt zero, %150, zero
        nop
        rdraw1 zero, %176, %178
        ; --- 0x5000: ChromaBlackYUV: (r, g, b) = (128, 16, 128)
        sprii spr5, #0xC
        li   %170, #0x4810
        spri spr1, %170
        sprii spr4, #0x5000
        stepv xy zero, zero, zero
        lui  %150, #4
        step cnt zero, %150, zero
        nop
        rdraw1 zero, %176, %178
        ; --- 0x5400: tri schaalt 2x2 texels naar 4x4 pixels (zoals StretchBlt), met klem en TranspReject
        spri spr5, %173
        lui  %170, #1
        li   %175, #0x8810
        add  %170, %170, %175  ; Replace, ChromaKey, UClamp, VClamp
        spri spr1, %170
        lui  %171, #1
        li   %172, #1
        add  %171, %171, %172
        spri spr2, %171
        sprii spr4, #0x5400
        li   drawctl, #0xCB
        li   a0, #0
        li   a1, #0
        lui  a16, #4
        li   a17, #0
        li   q0, #0
        lui  q1, #4
        li   a12, #0
        li   a13, #0
        li   a14, #0
        li   a28, #0x8000      ; dU/dx = 0,5
        li   a29, #0
        li   q12, #0
        li   q13, #0x8000      ; dV/dy = 0,5
        li   q14, #0
        tri  %176, %176, zero
        halt #18
