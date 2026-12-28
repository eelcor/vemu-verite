; Fill Engine: fill en mblt (transparante mono-blit uit a8..a15), 16 bpp
        .org 0x100
        li   a0, #2            ; 2 bytes per pixel
        add  a1, allfs, zero   ; schrijfmasker
        li   a2, #0xF800       ; kleur (rood in 565), herhaald over 32 bits
        lui  %180, #0xF800
        or   a2, a2, %180
        li   a3, #0            ; pixeloffset
        li   %176, #0x2000     ; adres
        li   %177, #4          ; lengte 4 pixels
        li   %178, #8          ; adresverschuiving
        fill %176, %176, %178  ; 4 pixels op 0x2000, daarna %176 = 0x2008
        lui  a8, #0xA000       ; bits 1010...
        li   a2, #0x07E0       ; groen
        lui  %180, #0x07E0
        or   a2, a2, %180
        li   %177, #4
        mblt %176, %176, %178  ; pixels 0 en 2 op 0x2008 worden groen
        halt #9
