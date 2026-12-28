; test_dos.asm - ROM van 64 KB die de pc van pc_dos.sv toetst: geheugen, A20, tijdklok, toetsenbord, CMOS, VGA-straal, schijf en herstart.
; Schrijft per onderdeel een regel naar poort 402 en achter elkaar naar B9000 (daar leest de host van de kaart ze), sluit af met KLAAR en stopt. Draait ook in QEMU (isapc); zo is de test zelf ook getoetst.
; Er moet een schijf zijn (sector 100 wordt overschreven) en er moet een A worden ingedrukt.  yasm -f bin -o test.rom test_dos.asm
        bits 16
        cpu  486
        org  0
BUF     equ 0x2000
TIKKEN  equ 0x600
CODE    equ 0x602
SCHIJF  equ 0x604
MERK    equ 0x7F00
PLEK    equ 0x7F04                      ; volgende byte op B9000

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
        cmp  dword [MERK], 0x1768D05A   ; tweede keer: na de herstart
        jne  .eerste
        mov  dword [MERK], 0
        in   al, 0x92
        or   al, 2
        out  0x92, al
        cmp  ax, ax
        toets "herstart via de 8042, het geheugen is bewaard"
; ---- VGA: stand 13h rechtstreeks via de registers, 256 kleuren, elk punt (x + 2y) mod 256. Blijft staan, zodat de host het beeld kan ophalen
        cld
        mov  dx, 0x3C2
        mov  al, 0x63
        out  dx, al
        mov  si, r_seq
        mov  dx, 0x3C4
        mov  cx, 5
        call rijtje
        mov  dx, 0x3D4
        mov  ax, 0x0E11                 ; CRTC 0-7 van het slot
        out  dx, ax
        mov  cx, 25
        call rijtje
        mov  dx, 0x3CE
        mov  cx, 9
        call rijtje
        mov  dx, 0x3DA
        in   al, dx
        mov  dx, 0x3C0
        xor  bx, bx
.att:   mov  al, bl
        out  dx, al
        cs   lodsb
        out  dx, al
        inc  bx
        cmp  bl, 21
        jb   .att
        mov  al, 0x20
        out  dx, al
        mov  dx, 0x3C6
        mov  al, 0xFF
        out  dx, al
        mov  dl, 0xC8
        xor  al, al
        out  dx, al
        inc  dx
        xor  bx, bx
.dac:   mov  al, bl                     ; drie driehoeken, elk 85 verder
        mov  cx, 3
.kleur:    mov  ah, al
        test al, al
        jns  .op
        not  al
.op:    shr  al, 1
        out  dx, al
        mov  al, ah
        add  al, 85
        loop .kleur
        inc  bl
        jnz  .dac
        mov  ax, 0xA000
        mov  es, ax
        xor  di, di
        xor  bx, bx
.rij:   mov  al, bl
        shl  al, 1
        mov  cx, 320
.pt:    stosb
        inc  al
        loop .pt
        inc  bx
        cmp  bx, 200
        jb   .rij
        xor  di, di                     ; teruglezen
        xor  bx, bx
.rij2:  mov  al, bl
        shl  al, 1
        mov  cx, 320
.pt2:   scasb
        jne  .uit
        inc  al
        loop .pt2
        inc  bx
        cmp  bx, 200
        jb   .rij2
        cmp  ax, ax
.uit:   toets "VGA: 320x200 met 256 kleuren"

; ---- de Vérité als PCI-kaart (tests met macro VRTPCI of -GVRT=1); is hij er niet, dan vervalt dit onderdeel
        mov  si, 0
        call pci
        in   eax, dx
        cmp  eax, 0x20001163
        jne  klaar
        mov  si, 0x10
        call pci
        mov  eax, 0xE0000000
        out  dx, eax
        mov  si, 0x14
        call pci
        mov  eax, 0xD000
        out  dx, eax
        mov  si, 0x18
        call pci
        mov  eax, 0xE1000000
        out  dx, eax
        mov  si, 4
        call pci
        mov  al, 3
        out  dx, al
        cs   lgdt [gdt_p]               ; fs reikt hierna over 4 GB
        mov  eax, cr0
        or   al, 1
        mov  cr0, eax
        mov  bx, 8
        mov  fs, bx
        and  al, 0xFE
        mov  cr0, eax
        mov  edi, 0xE0000100            ; chipprogramma: elk woord plus een
        mov  si, chip
        mov  cx, 4
.pp:    cs   lodsd
        mov  [fs:edi], eax
        add  edi, 4
        loop .pp
        mov  dx, 0xD060                 ; sprong erheen via StateData en StepRISC, dan loslaten
        mov  al, 0x80
        out  dx, al
        mov  eax, 0x6C000000 | 0x100 >> 2
        call stap
        xor  eax, eax
        call stap
        mov  dl, 0x48
        xor  al, al
        out  dx, al
        mov  dl, 0
        mov  eax, 0x11223344
        out  dx, eax
        mov  dl, 0x41
        mov  cx, 2000
.pf:    in   al, dx
        test al, 0x0F
        loopz .pf
        mov  dl, 0
        in   eax, dx
        cmp  eax, 0x11223345
        toets "PCI: de chip voert ons programma uit"
        mov  dx, 0xD043                 ; beeld van 128 x 64 in 565 op 20000, met woorden zoals vQuake
        mov  al, 3
        out  dx, al
        mov  edi, 0xE0020000
        xor  bx, bx                     ; bl = x, bh = y
.pb:    call kleur                      ; twee punten; het linker in de lage helft
        mov  si, ax
        inc  bx
        call kleur
        inc  bx
        shl  eax, 16
        mov  ax, si
        mov  [fs:edi], eax
        add  edi, 4
        cmp  bl, 128
        jb   .pb
        mov  bl, 0
        inc  bh
        cmp  bh, 64
        jb   .pb
        mov  si, beeld
        mov  cx, 5
.pr:    cs   lodsw
        mov  dx, ax
        cs   lodsd
        out  dx, eax
        loop .pr
        mov  dx, 0xD084
        mov  ecx, 2000000               ; FrameSwitched: de beeldwissel
.ps:    in   eax, dx
        test eax, 0x40000
        jnz  .pj
        dec  ecx
        jnz  .ps
.pj:    test eax, 0x40000
        setz al
        test al, al
        toets "PCI: beeldregisters en beeldwissel"
        jmp  klaar
.eerste:
        mov  word [PLEK], 0
        mov  di, 0x500                  ; gegevens leegmaken
        mov  cx, 0x200
        rep  stosb
        in   al, 0x92
        or   al, 2
        out  0x92, al

; ---- geheugen: 64 KB vullen met een rij die van het adres afhangt; groter dan de eerste cache
        mov  ax, 0x3000
        mov  es, ax
        xor  di, di
        mov  ax, 0x1234
        mov  cx, 0x8000
.vul:   stosw
        imul ax, ax, 25173
        add  ax, 13849
        loop .vul
        mov  ds, ax                     ; (alleen om ds te veranderen)
        mov  ax, 0x3000
        mov  ds, ax
        xor  si, si
        mov  bx, 0x1234
        mov  cx, 0x8000
.lees:  lodsw
        cmp  ax, bx
        jne  .m
        imul bx, bx, 25173
        add  bx, 13849
        loop .lees
        xor  ax, ax
.m:     toets "geheugen onder 1 MB"
        mov  dx, 0x3C2                  ; VGA in tekststand: geheugen op B8000, even en oneven bytes om en om
        mov  al, 0x67
        out  dx, al
        mov  dx, 0x3C4
        mov  ax, 0x0302
        out  dx, ax
        mov  ax, 0x0204
        out  dx, ax
        mov  dx, 0x3CE
        mov  ax, 0x1005
        out  dx, ax
        mov  ax, 0x0E06
        out  dx, ax
        mov  ax, 0xFF08                 ; bitmasker: alles schrijven
        out  dx, ax
        mov  ax, 0xB800                 ; tekstscherm: losse bytes en woorden
        mov  ds, ax
        mov  dword [0], 0x07420741
        mov  byte [2], 'C'
        mov  word [161], 0x4455
        cmp  dword [0], 0x07430741
        jne  .t
        cmp  word [161], 0x4455
.t:     toets "tekstgeheugen op B8000"

; ---- A20: FFFF:0510 is 100500 of 000500
        xor  ax, ax
        mov  ds, ax
        dec  ax
        mov  es, ax
        mov  word [0x500], 0x1111
        mov  word [es:0x510], 0x2222
        cmp  word [0x500], 0x1111
        jne  .a
        in   al, 0x92
        and  al, 0xFC
        out  0x92, al
        call kb_leeg
        mov  al, 0xDD                   ; ook de 8042 heeft er een
        out  0x64, al
        call kb_leeg
        cmp  word [es:0x510], 0x1111
        pushf
        mov  al, 0xDF
        out  0x64, al
        call kb_leeg
        popf
        jne  .a
        cmp  word [es:0x510], 0x2222
.a:     toets "A20 dicht en open"

; ---- interrupts: 8259's op 08 en 70, PIT op 1000 Hz
        mov  word [0x08 * 4], irq0
        mov  word [0x09 * 4], irq1
        mov  word [0x76 * 4], irq14
        mov  ax, cs
        mov  [0x08 * 4 + 2], ax
        mov  [0x09 * 4 + 2], ax
        mov  [0x76 * 4 + 2], ax
        mov  al, 0x11
        out  0x20, al
        out  0xA0, al
        mov  al, 0x08
        out  0x21, al
        mov  al, 0x70
        out  0xA1, al
        mov  al, 4
        out  0x21, al
        mov  al, 2
        out  0xA1, al
        mov  al, 1
        out  0x21, al
        out  0xA1, al
        mov  al, 0xF8                   ; 0, 1 en 2 open
        out  0x21, al
        mov  al, 0xBF                   ; 14 open
        out  0xA1, al
        mov  al, 0x34
        out  0x43, al
        mov  al, 1193 & 255
        out  0x40, al
        mov  al, 1193 >> 8
        out  0x40, al
        sti
        hlt                             ; de tijdklok maakt hem wakker
        hlt
        hlt
        cmp  word [TIKKEN], 3
        jb   .p
        xor  ax, ax
.p:     toets "tijdklok: IRQ0 maakt de processor wakker"

; ---- toetsenbord
        mov  al, 0x60                   ; tijdens de zelftest geen interrupt: anders leest irq1 het antwoord weg
        out  0x64, al
        call kb_leeg
        mov  al, 0x54
        out  0x60, al
        call kb_leeg
.kl:    in   al, 0x64                   ; oude toetsen weg: een byte van voor het instellen van de 8259 geeft geen interrupt meer
        test al, 1
        jz   .kz
        in   al, 0x60
        jmp  .kl
.kz:    mov  al, 0xAA
        out  0x64, al
        call kb_lees
        cmp  al, 0x55
        jne  .k
        mov  al, 0x60                   ; opdrachtbyte: interrupt en vertaling aan
        out  0x64, al
        call kb_leeg
        mov  al, 0x45
        out  0x60, al
        call kb_leeg
        mov  byte [CODE], 0
        mov  word [TIKKEN], 0
.tw:    mov  al, [CODE]
        cmp  al, 0x1E
        je   .k
        cmp  word [TIKKEN], 8000
        jb   .tw
        test sp, sp
.k:     toets "toetsenbord: zelftest en een A via IRQ1"

; ---- CMOS en beeldstraal
        mov  al, 0x12
        out  0x70, al
        in   al, 0x71
        cmp  al, 0xF0
        jne  .c
        mov  al, 0x18                   ; 15 MB boven de eerste
        out  0x70, al
        in   al, 0x71
        mov  ah, al
        cmp  al, 0x3C
        je   .g0
        cmp  al, 0x7C                   ; 32 MB, 64 MB, en 128 MB of meer; dan moet 35 ook iets melden
        je   .g0
        cmp  al, 0xFC
        je   .g0
        cmp  al, 0xFF
        jne  .c
.g0:    mov  al, 0x35                   ; geheugen boven 16 MB, in stukken van 16 MB: elke MB een eigen woord, alles op dezelfde plek in de caches
        out  0x70, al
        in   al, 0x71
        cmp  al, 0
        jne  .g3
        cmp  ah, 0x3C
        jmp  .c
.g3:    movzx ebp, al
        inc  ebp
        shl  ebp, 24                    ; het eind
        cli
        cs   lgdt [gdt_p]
        mov  eax, cr0
        or   al, 1
        mov  cr0, eax
        mov  bx, 8
        mov  fs, bx
        and  al, 0xFE
        mov  cr0, eax
        sti
        mov  edi, 0x112340
.g1:    mov  [fs:edi], edi
        add  edi, 0x100000
        cmp  edi, ebp
        jb   .g1
        mov  edi, 0x112340
.g2:    cmp  [fs:edi], edi
        jne  .c
        add  edi, 0x100000
        cmp  edi, ebp
        jb   .g2
        cmp  al, al
.c:     toets "CMOS: schijf en geheugen"
        mov  dx, 0x3DA
        mov  bx, 2
.v:     mov  word [TIKKEN], 0
.v1:    cmp  word [TIKKEN], 100
        jae  .vf
        in   al, dx
        test al, 8
        jz   .v1
.v2:    cmp  word [TIKKEN], 100
        jae  .vf
        in   al, dx
        test al, 8
        jnz  .v2
        dec  bx
        jnz  .v
.vf:    test bx, bx
        toets "VGA: de beeldstraal loopt"

; ---- schijf
        mov  dx, 0x3F6
        xor  al, al
        out  dx, al
        mov  dx, 0x1F6
        mov  al, 0xA0
        out  dx, al
        mov  byte [SCHIJF], 0
        inc  dx
        mov  al, 0xEC
        out  dx, al
        call ide_wacht
        jnz  .i
        xor  ax, ax
        mov  es, ax
        mov  di, BUF
        mov  dx, 0x1F0
        mov  cx, 256
        rep  insw
        cmp  word [BUF + 12], 63        ; sectoren per spoor
        jne  .i
        cmp  dword [BUF + 120], 5000    ; genoeg sectoren
        jb   .i
        xor  ax, ax
.i:     toets "schijf: gegevens opvragen met IRQ14"
        mov  si, BUF                    ; twee sectoren schrijven vanaf 100 en teruglezen
        mov  cx, 512
        mov  ax, 0x5A17
.b:     mov  [si], ax
        add  si, 2
        imul ax, ax, 25173
        add  ax, 13849
        loop .b
        mov  al, 0x30
        call ide_opdracht
        mov  dx, 0x1F7                  ; de eerste sector komt zonder interrupt
.dq:    in   al, dx
        test al, 0x80
        jnz  .dq
        test al, 8
        jz   .dq
        mov  si, BUF
        mov  dx, 0x1F0
        mov  cx, 256
        rep  outsw
        call ide_wacht
        jnz  .s
        mov  dx, 0x1F0
        mov  cx, 128
        rep  outsd
        call ide_wacht
        jnz  .s
        mov  al, 0x20
        call ide_opdracht
        mov  di, BUF + 0x400
        mov  bx, 2
.r:     call ide_wacht
        jnz  .s
        mov  dx, 0x1F0
        mov  cx, 128
        rep  insd
        dec  bx
        jnz  .r
        mov  si, BUF
        mov  di, BUF + 0x400
        mov  cx, 256
        rep  cmpsd
.s:     toets "schijf: twee sectoren schrijven en teruglezen"

        mov  dword [MERK], 0x1768D05A   ; staat nu alleen nog in de cache
        call kb_leeg
        mov  al, 0xFE
        out  0x64, al
.w:     hlt
        jmp  .w
klaar:  mov  si, slot
        call druk
        cli
.stop:  hlt
        jmp  .stop
slot    db "KLAAR", 13, 10, 0

pci:    mov  dx, 0xCF8                  ; si = register van apparaat 9; daarna dx = de gegevenspoort
        mov  eax, 0x80004800
        or   ax, si
        out  dx, eax
        mov  dl, 0xFC
        ret
stap:   mov  dl, 0x64
        out  dx, eax
        mov  dl, 0x48
        mov  al, 6
        out  dx, al
.w:     in   al, dx
        test al, 4
        jnz  .w
        ret
; ax = kleur van punt (bl, bh): rood x / 4, groen (x + y) / 4, blauw y / 2
kleur:  push cx
        push dx
        movzx cx, bl
        movzx dx, bh
        mov  ax, cx
        shr  ax, 2
        shl  ax, 11
        add  cx, dx
        shr  cx, 2
        shl  cx, 5
        or   ax, cx
        shr  dx, 1
        or   ax, dx
        pop  dx
        pop  cx
        ret
        align 8
gdt:    dq   0, 0x00CF92000000FFFF
gdt_p:  dw   15
        dd   0xF0000 + gdt
chip    dd   0x10822100, 0x00218201, 0x68FFFFFD, 0x00000000
beeld   dw   0xD084
        dd   4                          ; 565
        dw   0xD088
        dd   0x0021030F                 ; 16 tekens
        dw   0xD08C
        dd   0x0021003F | 0x800         ; 64 lijnen
        dw   0xD098
        dd   64                         ; stap 256
        dw   0xD094
        dd   0x20000
ide_opdracht:                           ; al = opdracht, twee sectoren vanaf 100
        push ax
        mov  dx, 0x1F2
        mov  al, 2
        out  dx, al
        inc  dx
        mov  al, 100
        out  dx, al
        inc  dx
        xor  al, al
        out  dx, al
        inc  dx
        out  dx, al
        inc  dx
        mov  al, 0xE0
        out  dx, al
        inc  dx
        mov  byte [SCHIJF], 0
        pop  ax
        out  dx, al
        ret
ide_wacht:                              ; tot IRQ14; ZF = 1 is goed
        mov  word [TIKKEN], 0
.w:     cmp  byte [SCHIJF], 0
        jne  .ja
        cmp  word [TIKKEN], 2000
        jb   .w
        or   al, 1
        ret
.ja:    mov  byte [SCHIJF], 0
        cmp  byte [SCHIJF + 1], 0       ; fouten die de afhandeling zag
        ret

kb_leeg:in   al, 0x64
        test al, 2
        jnz  kb_leeg
        ret
kb_lees:in   al, 0x64
        test al, 1
        jz   kb_lees
        in   al, 0x60
        ret

irq0:   push ax
        push ds
        xor  ax, ax
        mov  ds, ax
        inc  word [TIKKEN]
        mov  al, 0x20
        out  0x20, al
        pop  ds
        pop  ax
        iret
irq1:   push ax
        push ds
        xor  ax, ax
        mov  ds, ax
        in   al, 0x60
        test al, 0x80
        jnz  .los
        mov  [CODE], al
.los:   mov  al, 0x20
        out  0x20, al
        pop  ds
        pop  ax
        iret
irq14:  push ax
        push dx
        push ds
        xor  ax, ax
        mov  ds, ax
        mov  dx, 0x1F7
        in   al, dx
        and  al, 0x81
        or   [SCHIJF + 1], al
        inc  byte [SCHIJF]
        mov  al, 0x20
        out  0xA0, al
        out  0x20, al
        pop  ds
        pop  dx
        pop  ax
        iret

meld:   push si                         ; tekst staat achter de aanroep
        mov  si, goed
        jz   .g
        mov  si, slecht
.g:     call druk
        pop  si
        pop  si
        call druk
        push si
        xor  ax, ax
        mov  ds, ax
        ret
druk:   push ax
        push dx
        push di
        push ds
        push es
        xor  ax, ax
        mov  ds, ax
        mov  ax, 0xB900
        mov  es, ax
        mov  di, [PLEK]
        mov  dx, 0x402
.d:     cs lodsb
        test al, al
        jz   .e
        out  dx, al
        stosb
        jmp  .d
.e:     mov  byte [es:di], 0
        mov  [PLEK], di
        pop  es
        pop  ds
        pop  di
        pop  dx
        pop  ax
        ret
rijtje: xor  bx, bx                     ; cx registers, waarden uit cs:si
.r:     mov  al, bl
        cs   lodsb
        mov  ah, al
        mov  al, bl
        out  dx, ax
        inc  bx
        loop .r
        ret
r_seq   db 3, 1, 15, 0, 14
        db 0x5F, 0x4F, 0x50, 0x82, 0x54, 0x80, 0xBF, 0x1F, 0, 0x41, 0, 0, 0, 0, 0, 0, 0x9C, 0x8E, 0x8F, 0x28, 0x40, 0x96, 0xB9, 0xA3, 0xFF
        db 0, 0, 0, 0, 0, 0x40, 5, 15, 0xFF
        db 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0x41, 0, 15, 0, 0
goed    db "OK    ", 0
slecht  db "FOUT  ", 0

        times 0xFFF0 - ($ - $$) db 0
        jmp  0xF000:start
        times 0x10000 - ($ - $$) db 0
