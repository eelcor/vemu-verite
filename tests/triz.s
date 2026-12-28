; Z-buffer: drie driehoeken over elkaar, 565, stride 128 B voor beeld en Z
        .org 0x100
        sprii spr14, #0x7FF    ; scissor: hele breedte en hoogte
        sprii spr15, #0x7FF
        sprii spr4, #0x4000    ; doeladres
        sprii spr16, #0x5000   ; ZBase
        sprii spr6, #4
        sprii spr3, #0x4000    ; DstStride1 = 4 -> 128
        lui  %180, #0x0040
        spri spr60, %180       ; bitveld ZStride: ZStride1 = 4 -> 128; DstStride moet blijven staan
        li   drawctl, #0x1B    ; V2000-modus, Z itereert
        lui  a0, #4            ; vorm als in triflat.s: (4,0)-(0,4)-(4,8), lange rand rechts
        li   a1, #0
        li   a16, #0
        lui  a17, #4
        lui  q1, #8
        li   a14, #0
        lui  a30, #0xFFFF
        lui  q14, #1
        lui  q0, #0x8000
        ; 1: rood, altijd vervangen, Z = 100 + 10 per pixel vanaf de lange rand
        lui  %180, #0x0001
        or   %180, %180, #0xC
        spri spr5, %180        ; ZBufMode 0, ZBufWrMode 1, ALU kopiëren
        lui  %181, #0x00FF
        spri spr19, %181
        lui  a2, #3
        or   a2, a2, %190      ; %190 = 0
        li   %182, #0x2000
        or   a2, a2, %182      ; 100 << 11 = 0x32000
        li   a18, #0x5000      ; 10 << 11
        li   %162, #0          ; dZ/dy
        tri  %176, %190, %190
        ; 2: blauw, NewZ < OldZ, vaste Z = 115 via het schaduwregister
        li   drawctl, #0x0B
        li   %180, #0x1000
        spri spr67, %180       ; bitveld ZBufMode = 1; ZBufWrMode moet blijven staan
        li   %181, #0xFF
        spri spr19, %181
        lui  a2, #3
        li   %182, #0x9800
        or   a2, a2, %182      ; 115 << 11 = 0x39800
        tri  %176, %190, %190
        ; 3: groen, zelfde Z: niets mag veranderen
        li   %181, #0xFF00
        spri spr19, %181
        tri  %176, %190, %190
        halt #12
