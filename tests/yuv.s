; YUV2RGB [S] 4.15, 4:2:2-bron (SrcFmt 0xD), SrcBGR en DstBGR.
        .org 0x100
        sprii spr14, #0x7FF
        sprii spr15, #0x7FF
        sprii spr3, #0x4010    ; doelstride 128, bronstride 16
        spri spr2, minus1
        lui  %160, #0x80       ; FogColor (128, 16, 128): YUVBlack 16; contrast blijft 41 van de reset
        li   %161, #0x1080
        add  %160, %160, %161
        spri spr21, %160
        li   %162, #0x3000     ; bron: Y0 Cr Y1 Cb = wit, zwart; daarna een rode kleurzweem
        lui  %163, #0xEB80
        li   %164, #0x1080
        add  %163, %163, %164
        sw   0(%162), %163
        lui  %163, #0x51F0
        li   %164, #0x295A
        add  %163, %163, %164
        sw   1(%162), %163
        li   %163, #0xF800
        sh   8(%162), %163
        li   drawctl, #4       ; (X, U)
        li   %176, #0
        li   %177, #0
        lui  %178, #1
        lui  %179, #1
        lui  %150, #4
        ; --- 0x4000: YUV2RGB naar 8888
        sprii spr6, #0xC
        sprii spr0, #0x3000
        lui  %170, #4          ; YUV2RGB
        li   %171, #0xC
        add  %170, %170, %171
        spri spr5, %170
        sprii spr1, #0x1D      ; 4:2:2, Replace
        sprii spr4, #0x4000
        stepv xy zero, zero, zero
        step cnt zero, %150, zero
        nop
        rdraw1 zero, %176, %178
        ; --- 0x4400: SrcBGR: Cr en Cb omgewisseld
        sprii spr1, #0x201D
        sprii spr4, #0x4400
        stepv xy zero, zero, zero
        step cnt zero, %150, zero
        nop
        rdraw1 zero, %176, %178
        ; --- 0x4800: 565-bron met SrcBGR: F800 is dan blauw
        sprii spr5, #0xC
        sprii spr1, #0x2014
        sprii spr0, #0x3010
        sprii spr4, #0x4800
        stepv xy zero, zero, zero
        step cnt zero, %150, zero
        nop
        rdraw1 zero, %176, %178
        ; --- DstBGR: rood in 565 (0x4C00) en 332 (0x5000)
        sprii spr1, #0
        lui  %172, #0x00FF
        spri spr19, %172
        lui  %170, #0x0100
        add  %170, %170, %171
        spri spr5, %170
        sprii spr6, #4
        sprii spr4, #0x4C00
        stepv xy zero, zero, zero
        step cnt zero, %150, zero
        nop
        rdraw1 zero, %176, %178
        sprii spr6, #1
        sprii spr4, #0x5000
        stepv xy zero, zero, zero
        step cnt zero, %150, zero
        nop
        rdraw1 zero, %176, %178
        halt #19
