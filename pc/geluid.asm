; geluid.asm - ROM van 64 KB die de Sound Blaster 16 van onze pc toetst (pc/geluid.sv): DSP, menger, DMA met 8 en 16 bits, interrupt 5, OPL3 en de luidspreker.
; Meldt per onderdeel een regel op poort 402 en vanaf B9000, sluit af met KLAAR. Draait ook in QEMU (isapc, sb16 en adlib); zo is het programma zelf getoetst.
; Wat er te horen hoort te zijn, met stilte ertussen (tests/geluid_test.py kijkt het na):
;   1. 1024 monsters van 8 bits mono op 22050 Hz: i, met 128 als laatste    2. 16 bits stereo op 44100 Hz: links 64 * n, rechts het omgekeerde, 3072 paren
;   3. OPL: toon van 309,5 Hz    4. luidspreker: blok van 1000 Hz
;   yasm -f bin -o geluid.rom geluid.asm
        bits 16
        cpu  486
        org  0
AANTAL  equ 0x600                       ; interrupts
TELLER  equ 0x602                       ; volgende paar
PLEK    equ 0x604
SB      equ 0x220

%macro toets 1                          ; ZF = 1 is goed
        call meld
        db   %1, 13, 10, 0
%endmacro
%macro dsp 1
        mov  al, %1
        call dsp_uit
%endmacro
%macro zetp 2                           ; poort, waarde
        mov  al, %2
        out  %1, al
%endmacro
%macro opl 2                            ; register, waarde
        mov  ax, %1 << 8 | %2
        call opl_uit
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
        mov  [PLEK], ax
        mov  [AANTAL], ax
        mov  [TELLER], ax
        mov  word [0x0D * 4], irq5
        mov  word [0x0D * 4 + 2], cs
        zetp 0x20, 0x11
        zetp 0x21, 0x08
        zetp 0x21, 0x04
        zetp 0x21, 0x01
        zetp 0x21, 0xDF                 ; alleen IRQ5 open

; ---- DSP
        mov  dx, SB + 6
        mov  al, 1
        out  dx, al
        mov  cx, 200
.w:     in   al, dx
        loop .w
        xor  al, al
        out  dx, al
        call dsp_in
        cmp  al, 0xAA
        jne  .d
        dsp  0xE1
        call dsp_in
        cmp  al, 4
        pushf
        call dsp_in
        popf
.d:     toets "DSP: herstart en versie 4"

; ---- de OPL3 stil: een herstart wist zijn registers, maar niet de sterkte van een klinkende noot, en die sterft
; dan nooit uit (vrtbios.asm doet dit ook)
        mov  dx, 388h
.O1:    mov ax, 0F80h                   ; 80-95: uitsterven op 15
.O2:    call oplz
        inc al
        cmp al, 96h
        jb .O2
        mov ax, 00B0h                   ; B0-B8: toets los; en A0-A8: toonhoogte 0, dan staat ook het restje van -2 stil
.O3:    call oplz
        sub al, 10h
        call oplz
        add al, 11h
        cmp al, 0B9h
        jb .O3
        add dx, 2                       ; en de tweede helft
        cmp dx, 38Ah
        je .O1

; ---- menger: IRQ5, DMA 1 en 5, volume op vol
        mov  dx, SB + 4
        mov  al, 0x80
        out  dx, al
        inc  dx
        mov  al, 2
        out  dx, al
        in   al, dx
        and  al, 0x0F
        cmp  al, 2
        jne  .m
        dec  dx
        mov  al, 0x81
        out  dx, al
        inc  dx
        mov  al, 0x22
        out  dx, al
        in   al, dx
        and  al, 0xEB
        cmp  al, 0x22
        jne  .m
        mov  bx, 0x30
.v:     mov  dx, SB + 4
        mov  al, bl
        out  dx, al
        inc  dx
        mov  al, 0xF8
        out  dx, al
        in   al, dx
        cmp  al, 0xF8
        jne  .m
        inc  bx
        cmp  bl, 0x36
        jb   .v
        cmp  ax, ax
.m:     toets "menger: IRQ 5, DMA 1 en 5, volume"

; ---- DMA-regelaar onthoudt adres en lengte; pagina 0 (poort 87) ook
        zetp 0x0D, 0                    ; zoals een BIOS: leeg beginnen en kanaal 4 open, want daar lopen 0 tot 3 doorheen
        zetp 0xDA, 0
        zetp 0xD6, 0xC0
        zetp 0xD4, 0
        zetp 0x0A, 5
        zetp 0x0C, 0
        zetp 0x02, 0x34
        zetp 0x02, 0x92
        zetp 0x03, 0x78
        zetp 0x03, 0x56
        zetp 0x0C, 0
        in   al, 0x02
        mov  bl, al
        in   al, 0x02
        mov  bh, al
        cmp  bx, 0x9234
        jne  .r
        in   al, 0x03
        mov  bl, al
        in   al, 0x03
        mov  bh, al
        cmp  bx, 0x5678
.r:     toets "DMA-regelaar: adres en lengte teruglezen"

; ---- 8 bits, een keer, 22050 Hz
        mov  ax, 0x2000
        mov  es, ax
        xor  di, di
        xor  ax, ax
.a:     stosb
        inc  ax
        cmp  ax, 1024
        jb   .a
        mov  byte [es:1023], 128
        sti
        zetp 0x0A, 5
        zetp 0x0C, 0
        zetp 0x0B, 0x49                 ; kanaal 1, lezen, los
        zetp 0x83, 0x02
        zetp 0x02, 0
        zetp 0x02, 0
        zetp 0x03, 1023 & 255
        zetp 0x03, 1023 >> 8
        zetp 0x0A, 1
        dsp  0x41
        dsp  22050 >> 8
        dsp  22050 & 255
        dsp  0xC0                       ; 8 bits, los, mono, zonder teken
        dsp  0
        dsp  1023 & 255
        dsp  1023 >> 8
        mov  bx, 1
        call wacht
        toets "8 bits via DMA 1, met interrupt 5"
        call stil

; ---- 16 bits stereo, doorlopend: de helft die net gespeeld is krijgt telkens nieuwe getallen
        mov  word [AANTAL], 0
        mov  ax, 0x3000
        mov  es, ax
        xor  di, di
        call vul
        call vul
        zetp 0xD4, 5
        zetp 0xD8, 0
        zetp 0xD6, 0x59                 ; kanaal 5, lezen, herhalen
        zetp 0x8B, 0x03
        zetp 0xC4, 0
        zetp 0xC4, 0x80
        zetp 0xC6, 2047 & 255
        zetp 0xC6, 2047 >> 8
        zetp 0xD4, 1
        dsp  0x41
        dsp  44100 >> 8
        dsp  44100 & 255
        dsp  0xB6                       ; 16 bits, doorlopend, stereo, met teken
        dsp  0x30
        dsp  1023 & 255
        dsp  1023 >> 8
        mov  bx, 5
        call wacht
        jne  .f
        dsp  0xD9                       ; ophouden na dit blok
        mov  bx, 6
        call wacht
.f:     toets "16 bits stereo via DMA 5, steeds nieuwe gegevens"
        dsp  0x10                       ; een los monster: stil
        dsp  128
        call stil

; ---- OPL: de timer telt, dan een toon
        opl  0x04, 0x60
        opl  0x04, 0x80
        mov  dx, 0x388
        in   al, dx
        test al, 0xE0
        jne  .o
        opl  0x02, 0xFF
        opl  0x04, 0x21
        mov  cx, 60000
.p:     in   al, dx
        and  al, 0xE0
        cmp  al, 0xC0
        loopne .p
        pushf
        opl  0x04, 0x60
        opl  0x04, 0x80
        popf
.o:     toets "OPL: timer 1"
        opl  0x20, 0x21
        opl  0x40, 0x3F
        opl  0x60, 0xF0
        opl  0x80, 0x0F
        opl  0x23, 0x21
        opl  0x43, 0x00
        opl  0x63, 0xF0
        opl  0x83, 0x0F
        opl  0xC0, 0x30
        opl  0xA0, 0x98
        opl  0xB0, 0x31
        mov  cx, 10
        call pauze
        opl  0xB0, 0x11
        call stil

; ---- luidspreker
        zetp 0x43, 0xB6
        zetp 0x42, 1193 & 255
        zetp 0x42, 1193 >> 8
        in   al, 0x61
        or   al, 3
        out  0x61, al
        mov  cx, 4
        call pauze
        in   al, 0x61
        and  al, 0xFC
        out  0x61, al
        call stil
        mov  si, t_klaar
        call druk
.uit:   cli
        hlt
        jmp  .uit
t_klaar db   "KLAAR", 13, 10, 0

stil:   mov  cx, 2
; CX keer 5 ms, met teller 0 van de PIT; laat de vlaggen staan
pauze:  pushf
        push ax
        push bx
.k:     zetp 0x43, 0x30
        zetp 0x40, 5966 & 255
        zetp 0x40, 5966 >> 8
.l:     zetp 0x43, 0
        in   al, 0x40
        mov  bl, al
        in   al, 0x40
        mov  bh, al
        cmp  bx, 5966                   ; voorbij nul telt hij door vanaf FFFF
        jbe  .l
        loop .k
        pop  bx
        pop  ax
        popf
        ret

; wacht tot er BX interrupts zijn; ZF = gelukt
wacht:  mov  ecx, 3000000
.l:     cmp  [AANTAL], bx
        jae  .j
        in   al, 0x61
        dec  ecx
        jnz  .l
        test sp, sp
        ret
.j:     cmp  ax, ax
        ret

; 512 paren vanaf ES:DI
vul:    push ax
        push cx
        mov  cx, 512
.l:     mov  ax, [TELLER]
        inc  word [TELLER]
        shl  ax, 6
        stosw
        not  ax
        stosw
        loop .l
        pop  cx
        pop  ax
        and  di, 0x0FFF
        ret

irq5:   push ax
        push dx
        mov  dx, SB + 14                ; bevestigen, 8 en 16 bits
        in   al, dx
        inc  dx
        in   al, dx
        inc  word [AANTAL]
        cmp  word [TELLER], 0           ; alleen in het tweede deel
        je   .g
        call vul
.g:     mov  al, 0x20
        out  0x20, al
        pop  dx
        pop  ax
        iret

dsp_uit:
        push cx
        push ax
        mov  dx, SB + 12
        mov  cx, 60000
.l:     in   al, dx
        test al, 0x80
        loopnz .l
        pop  ax
        out  dx, al
        pop  cx
        ret
dsp_in: mov  dx, SB + 14
        mov  cx, 60000
.l:     in   al, dx
        test al, 0x80
        loopz .l
        mov  dx, SB + 10
        in   al, dx
        ret
; AH register, AL waarde; laat DX op 388 staan
opl_uit:
        push cx
        mov  dx, 0x388
        xchg al, ah
        out  dx, al
        mov  cx, 6
.a:     in   al, dx
        loop .a
        inc  dx
        mov  al, ah
        out  dx, al
        dec  dx
        mov  cx, 36
.b:     in   al, dx
        loop .b
        pop  cx
        ret

meld:   mov  si, t_goed                 ; tekst achter de aanroep
        jz   .g
        mov  si, t_fout
.g:     call druk
        pop  si
        call druk
        jmp  si
; ------------------------------------------------------------------ OPL-register al = ah, poorten dx en dx+1
oplz:   push cx
        out dx, al
        xchg al, ah
        inc dx
        out dx, al
        dec dx
        xchg al, ah
        push ax
        mov cx, 35                      ; zo lang wacht iedereen: 23 us op een echte kaart
.w:     in al, dx
        loop .w
        pop ax
        pop cx
        ret

druk:   push es
        mov  ax, 0xB900
        mov  es, ax
        mov  di, [PLEK]
        mov  dx, 0x402
.l:     cs   lodsb
        test al, al
        jz   .k
        out  dx, al
        stosb
        jmp  .l
.k:     mov  [es:di], al
        mov  [PLEK], di
        pop  es
        ret
t_goed  db   "OK    ", 0
t_fout  db   "FOUT  ", 0

        times 0xFFF0 - ($ - $$) db 0
        jmp  0xF000:start
        times 0x10000 - ($ - $$) db 0
