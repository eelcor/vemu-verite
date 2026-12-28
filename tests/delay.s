; delay slot wordt uitgevoerd, instructie erna niet
        .org 0x100
        li   %128, #1
        rjmp doel
        li   %128, #2          ; delay slot
        li   %128, #3          ; overgeslagen
doel:   halt #2
