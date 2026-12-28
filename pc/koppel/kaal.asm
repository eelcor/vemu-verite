; kaal.asm - KOP zonder DOS: een ROM van 64 KB die het programma (kop.bin, uit koppel.c met -DKAAL) naar 10000 kopieert en in 32-bits modus start. Voor de simulatie.
        bits 16
        org  0
        incbin "kop.bin"
        times 0xFE00-($-$$) db 0
start:  cli
        cld
        mov  eax, cr0                   ; caches aan
        and  eax, 0x9FFFFFFF
        mov  cr0, eax
        cs   lgdt [gdt_p]
        mov  eax, cr0
        or   al, 1
        mov  cr0, eax
        jmp  dword 8:0xF0000 + vlak
        bits 32
vlak:   mov  ax, 16
        mov  ds, ax
        mov  es, ax
        mov  ss, ax
        mov  esp, 0x9F000
        mov  esi, 0xF0000
        mov  edi, 0x10000
        mov  ecx, 0xFE00 / 4
        rep  movsd
        xor  eax, eax                   ; de rest is leeg geheugen
        mov  ecx, (0x90000 - 0x1FE00) / 4
        rep  stosd
        fninit
        mov  eax, 0x10000
        call eax
        hlt
        jmp  $
        align 8
gdt:    dq   0, 0x00CF9A000000FFFF, 0x00CF92000000FFFF
gdt_p:  dw   23
        dd   0xF0000 + gdt
        times 0xFFF0-($-$$) db 0
        bits 16
        jmp  0xF000:start
        times 0x10000-($-$$) db 0
