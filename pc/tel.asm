; tel.asm - de twee prestatietellers van de z86 (zoals de Pentium Pro) onder DOS. Vertalen: yasm -f bin -o TEL.COM pc/tel.asm
; TEL C0 45    zet teller 0 op gebeurtenis C0 en teller 1 op 45 (hex), op nul; daarna het te meten programma starten
; TEL          laat teller 0, teller 1 en de klokteller zien (hex; de tellers zijn 40 bits, hier de onderste 32)
; Gebeurtenissen: 79 klokken, C0 opdrachten, 43 geheugenacties, 45 missers in L1, 24 missers in L2, 14 klokken met een deling, C5 verkeerd voorspelde sprongen
; (de hele lijst: rtl/perf.sv van de z86). Alleen zonder geheugenbeheerder: de tellers zijn alleen op niveau 0 te bereiken.
        bits 16
        cpu 686
        org 0x100
        mov si, 0x81
        call hex                                ; bl = gebeurtenis, cy = er staat niets
        jc toon
        mov [ev0], bl
        call hex
        jc toon
        mov [ev1], bl
        mov ecx, 0x187
        mov al, [ev1]
        call zet
        mov ecx, 0x186
        mov al, [ev0]
        call zet
        mov ecx, 0xC1
        xor eax, eax
        xor edx, edx
        wrmsr
        inc cx
        wrmsr
        ret
zet:    movzx eax, al
        or eax, 0x430000                        ; aan, op alle niveaus
        xor edx, edx
        wrmsr
        ret
toon:   mov ecx, 0xC1
        rdmsr
        push eax
        inc cx
        rdmsr
        push eax
        rdtsc
        mov esi, eax
        mov ebp, edx
        pop edi
        pop eax
        call druk
        mov eax, edi
        call druk
        mov eax, ebp
        call druk
        mov eax, esi
druk:   mov cx, 8
.d:     rol eax, 4
        push eax
        and al, 15
        cmp al, 10
        sbb al, 0x69
        das
        mov dl, al
        mov ah, 2
        int 0x21
        pop eax
        loop .d
        mov dl, ' '
        push eax
        mov ah, 2
        int 0x21
        pop eax
        ret
hex:    lodsb                                   ; twee hexcijfers na spaties
        cmp al, ' '
        je hex
        cmp al, 13
        je .niets
        call .c
        mov bl, al
        lodsb
        call .c
        shl bl, 4
        or bl, al
        clc
        ret
.niets: dec si
        stc
        ret
.c:     and al, 0xDF
        test al, 0x40
        jz .n
        sub al, 'A' - 10 - 0x10
.n:     sub al, 0x10
        ret
ev0:    db 0
ev1:    db 0
