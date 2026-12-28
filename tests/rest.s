; PMask bij rdrawp, Pick, mono en de schaduwregisters van tri.
        .org 0x100
        sprii spr14, #0x7FF
        sprii spr15, #0x7FF
        sprii spr3, #0x4000    ; doelstride 128
        sprii spr5, #0xC
        ; --- 0x4000: rdrawp in 565 met PMask 0F0F over A0A0
        sprii spr6, #4
        sprii spr4, #0x4000
        li   %160, #0x4000
        li   %161, #0xA0A0
        sh   0(%160), %161
        sh   1(%160), %161
        sh   2(%160), %161
        spri spr19, minus1
        lui  %162, #0x0F0F
        li   %163, #0x0F0F
        add  %162, %162, %163
        spri spr7, %162
        lui  %150, #2
        stepv xy zero, zero, zero
        step cnt zero, %150, zero
        nop
        rdrawp zero, zero, zero
        ; --- Pick: PickHit pas bij een zichtbare pixel, ook als PMask alles tegenhoudt
        spri spr7, zero
        spri spr28, if1_0
        add  %190, flag, zero
        lui  %164, #0x7FF      ; x = 2047 valt buiten de scissor
        li   %165, #0
        stepv xy %164, %164, zero
        lui  %150, #1
        step cnt zero, %150, zero
        nop
        rdrawp zero, zero, zero
        add  %191, flag, zero
        lui  %164, #2
        stepv xy %164, %164, zero
        step cnt zero, %150, zero
        nop
        rdrawp zero, zero, zero
        add  %192, flag, zero
        spri spr28, zero
        add  %193, flag, zero
        spri spr7, minus1
        ; --- 0x4400: mono met helling in 8888; alleen R en dG/dx geschreven
        sprii spr6, #0xC
        sprii spr4, #0x4400
        lui  %166, #0xFF00
        spri spr19, %166
        li   drawctl, #0x410B
        li   a0, #0
        li   a1, #0
        lui  a16, #4
        li   a17, #0
        li   q0, #0
        lui  q1, #1
        li   a14, #0
        li   q14, #0
        li   q4, #0
        lui  a4, #16
        lui  a22, #16
        tri  %176, %176, zero
        ; --- 0x4800: beginkleur uit spr FGColor; a16 met schaduwen uit heeft geen gevolg
        sprii spr4, #0x4800
        lui  %167, #0xFF01
        li   %168, #0x0203
        add  %167, %167, %168
        spri spr19, %167
        li   drawctl, #0
        lui  a16, #1
        li   drawctl, #0x010B
        tri  %176, %176, zero
        li   drawctl, #0
        add  %128, %190, zero
        add  %129, %191, zero
        add  %130, %192, zero
        add  %131, %193, zero
        halt #20
