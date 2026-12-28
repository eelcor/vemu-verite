; rom_proef.asm - ROM van 64 KB die onze eigen ROM (pc/vrtbios.asm op C8000) aanroept zoals een BIOS dat doet, en nakijkt wat hij achterlaat:
; adressen voor de Vérité (E0000000, E1000000) en de Voodoo (E2000000), een antwoord op E2000000, en leeg geheugen boven 16 MB als CMOS 34/35 dat meldt.
; Uitslag naar poort 402. Alleen voor onze pc met -GVDX=1:  yasm -f bin -o rom_proef.rom rom_proef.asm;  draai +bios=rom_proef.rom +rom=vrtbios.rom +stop
        bits 16
        cpu  586
        org  0
; De laatste regel noemt hoeveel MB hij vond (hexadecimaal), zodat overgeslagen geheugen opvalt.
%macro toets 1                          ; ZF = 1 is goed
        call meld
        db   %1, 13, 10, 0
%endmacro
start:  cli
        cld
        mov  eax, cr0                   ; caches aan
        and  eax, 0x9FFFFFFF
        mov  cr0, eax
        xor  ax, ax
        mov  ds, ax
        mov  es, ax
        mov  ss, ax
        mov  sp, 0x7000
        call hoog
        mov  dword [dword fs:0xFFFFFC], 0x12345678        ; net onder de grens: moet blijven
        cmp  ebp, 0x1000000
        je   .r
        mov  edi, 0x1000000             ; elke MB een woord vooraan en achteraan
.v:     mov  [fs:edi], edi
        mov  [fs:edi + 0xFFFFC], edi
        add  edi, 0x100000
        cmp  edi, ebp
        jb   .v
.r:
        call 0xC800:3
        cli
        xor  ax, ax
        mov  ds, ax
        cmp  sp, 0x7000
        toets "ROM komt terug met dezelfde stapel"
        mov  edx, 0x20001163            ; Vérité: elk apparaatnummer van 1163
        call zoek
        mov  di, 0x10
        call lees
        and  eax, 0xFFFFFFF0
        cmp  eax, 0xE0000000
        toets "Verite: geheugen op E0000000"
        mov  edx, 0x0001121A
        call zoek
        mov  di, 0x10
        call lees
        and  eax, 0xFFFFFFF0
        cmp  eax, 0xE2000000
        toets "Voodoo: geheugen op E2000000"
        mov  di, 4
        call lees
        and  al, 2
        cmp  al, 2
        toets "Voodoo: het geheugen staat aan"
        call hoog
        mov  eax, [dword fs:0xE2000000]       ; statusregister: FIFO leeg, dus zeker niet alles nul of een
        inc  eax
        cmp  eax, 2
        seta al
        cmp  al, 1
        toets "Voodoo: antwoordt op E2000000"
        cmp  dword [dword fs:0xFFFFFC], 0x12345678
        toets "geheugen onder 16 MB blijft staan"
        mov  edi, 0x1000000
.w:     cmp  edi, ebp
        jae  .goed
        cmp  dword [fs:edi], 0
        jne  .k
        cmp  dword [fs:edi + 0xFFFFC], 0
        jne  .k
        add  edi, 0x100000
        jmp  .w
.goed:  cmp  al, al
.k:     toets "geheugen boven 16 MB is leeg"
        mov  dx, 0x402
        shr  ebp, 24
        mov  al, '0'                    ; stukken van 16 MB
        add  ax, bp
        out  dx, al
        mov  al, '0'
        out  dx, al
        push cs
        pop  ds
        mov  si, klaar
        call druk
        cli
        hlt
zoek:   xor  bx, bx                     ; edx = apparaat:maker -> bx; makers 1163 en 121A zonder op het apparaat te letten
.a:     xor  di, di
        call lees
        cmp  eax, edx
        je   .b
        cmp  dx, 0x1163
        je   .m
        cmp  dx, 0x121A
        jne  .c
.m:        cmp  ax, dx
        je   .b
.c:     add  bx, 8
        cmp  bx, 0x100
        jb   .a
.b:     ret
lees:   push dx
        movzx eax, bx
        shl  eax, 8
        or   eax, 0x80000000
        or   ax, di
        mov  dx, 0xCF8
        out  dx, eax
        mov  dx, 0xCFC
        in   eax, dx
        pop  dx
        ret
hoog:   in   al, 0x92                   ; A20 open, fs over 4 GB, ebp = het eind van het geheugen
        or   al, 2
        and  al, 0xFE
        out  0x92, al
        cs   lgdt [gdt_p]
        mov  eax, cr0
        or   al, 1
        mov  cr0, eax
        mov  bx, 8
        mov  fs, bx
        and  al, 0xFE
        mov  cr0, eax
        mov  al, 0x35
        out  0x70, al
        in   al, 0x71
        movzx ebp, al
        inc  ebp
        shl  ebp, 24
        ret
meld:   push cs
        pop  ds
        mov  si, goed
        je   .1
        mov  si, slecht
.1:     call druk
        pop  si
        call druk
        push si
        xor  ax, ax
        mov  ds, ax
        ret
druk:   mov  dx, 0x402
.1:     cs   lodsb
        test al, al
        jz   .2
        out  dx, al
        jmp  .1
.2:     ret
goed    db "OK    ", 0
slecht  db "FOUT  ", 0
klaar   db " MB (hex)", 13, 10, "KLAAR", 13, 10, 0
        align 8
gdt:    dq   0, 0x00CF92000000FFFF
gdt_p:  dw   15
        dd   0xF0000 + gdt
        times 0xFFF0 - ($ - $$) db 0
        jmp  0xF000:start
        times 0x10000 - ($ - $$) db 0
