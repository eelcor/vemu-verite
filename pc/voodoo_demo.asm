; voodoo_demo.asm - ROM van 64 KB: zoekt een Voodoo op de PCI-bus, zet hem aan en tekent er een driehoek met textuur mee, waar een gekleurde half achter zit.
; De processor maakt de textuur zelf; de registerwaarden komen uit tools/voodoo_demo.py (voodoo.inc), waar ook staat welk beeld eruit moet komen.
; Schrijft per stap een regel naar poort 402 en naar het geheugen op B9000 (voor de echte kaart) en sluit af met KLAAR.  python3 tools/voodoo_demo.py --tabel voodoo.inc; yasm -f bin -I <map> -o voodoo.rom voodoo_demo.asm
        bits 16
        cpu  586
        org  0
SCHRIJF equ 0x7000                      ; hier staat waar de volgende letter komt
VEN     equ 0xE2000000                  ; venster van 16 MB: registers, beeld op 4 MB, textuur op 8 MB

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
        mov  ss, ax
        mov  sp, 0x7000
        mov  word [SCHRIJF], 0
        mov  ax, 0xB900
        mov  es, ax
        cs   lgdt [gdt_p]               ; fs reikt hierna over 4 GB
        mov  eax, cr0
        or   al, 1
        mov  cr0, eax
        mov  bx, 8
        mov  fs, bx
        and  al, 0xFE
        mov  cr0, eax

; ---- alle 32 plaatsen op bus 0 langs
        mov  ebx, 0x80000000
.zoek:  xor  al, al
        call lees
        cmp  eax, 0x0002121A            ; een Voodoo 2 tekent dezelfde driehoek
        je   .ja
        cmp  eax, 0x0001121A
        je   .ja
        add  ebx, 0x800
        cmp  ebx, 0x80010000
        jb   .zoek
        or   al, 1
.ja:    toets "Voodoo gevonden op de PCI-bus"
        jnz  klaar
        mov  al, 0x10                   ; hoe groot is het venster
        mov  ecx, 0xFFFFFFFF
        call zet
        call lees
        and  al, 0xF0
        cmp  eax, 0xFF000000
        toets "venster van 16 MB"
        mov  al, 0x10
        mov  ecx, VEN
        call zet
        mov  al, 4
        mov  ecx, 2                     ; geheugen aan
        call zet
        mov  al, 0x40
        mov  ecx, 1                     ; fbiInit mag beschreven worden
        call zet
        mov  edi, VEN
        mov  dword [fs:edi + 0x144], 0x12345678
        cmp  dword [fs:edi + 0x144], 0x12345678
        toets "register schrijven en teruglezen"

        mov  si, tabel
        mov  cx, voor
        call stuur
; ---- textuur van 64 x 64 (LOD 2), twee punten per keer; elke rij begint 512 bytes verder
        xor  bh, bh                     ; bh = t
.rij:   movzx edi, bh
        shl  edi, 9
        add  edi, VEN + 0x840000
        xor  bl, bl                     ; bl = s
.pt:    call punt
        mov  cx, ax
        inc  bl
        call punt
        shl  eax, 16
        mov  ax, cx
        mov  [fs:edi], eax
        add  edi, 4
        inc  bl
        cmp  bl, 64
        jb   .pt
        inc  bh
        cmp  bh, 64
        jb   .rij
        mov  si, tabel + 8 * voor
        mov  cx, na
        call stuur
; ---- wachten tot alles getekend is en het beeld gewisseld
        mov  edi, VEN
        mov  ecx, 3000000
.w:     mov  eax, [fs:edi]
        test eax, 0x70000380
        jz   .w2
        dec  ecx
        jnz  .w
.w2:    test eax, 0x70000380
        toets "getekend en gewisseld"
        mov  eax, [fs:edi]
        and  eax, 0x0C00
        cmp  eax, 0x0400
        toets "het tweede beeld is te zien"
; ---- Wie is wie: de Vérité (als hij er is) op apparaat 9 moet nog gewoon antwoorden
        mov  ebx, 0x80004800
        xor  al, al
        call lees
        cmp  eax, 0xFFFFFFFF
        je   klaar
        cmp  eax, 0x20001163
        toets "de Verite antwoordt ernaast"
        mov  al, 0x10
        mov  ecx, 0xE0000000
        call zet
        mov  al, 4
        mov  ecx, 2
        call zet
        mov  edi, 0xE0001000
        mov  esi, VEN + 0x144
        mov  dword [fs:edi], 0xCAFE1234
        mov  dword [fs:esi], 0x0BADF00D
        cmp  dword [fs:edi], 0xCAFE1234
        jne  .nee
        cmp  dword [fs:esi], 0x0BADF00D
.nee:   toets "beide vensters houden hun eigen woord"
klaar:  mov  si, slot
        call druk
.stop:  hlt
        jmp  .stop

lees:   mov  dx, 0xCF8                  ; ebx = apparaat, al = register; antwoord in eax
        push ebx
        mov  bl, al
        mov  eax, ebx
        out  dx, eax
        pop  ebx
        mov  dl, 0xFC
        in   eax, dx
        ret
zet:    push ax                         ; en ecx = waarde
        mov  dx, 0xCF8
        push ebx
        mov  bl, al
        mov  eax, ebx
        out  dx, eax
        pop  ebx
        mov  dl, 0xFC
        mov  eax, ecx
        out  dx, eax
        pop  ax
        ret
stuur:  cs   lodsd                      ; cx paren register, waarde
        mov  edi, eax
        cs   lodsd
        mov  [fs:edi + VEN], eax
        loop stuur
        ret
; ax = kleur van punt (bl, bh): wit langs de rand, daarbinnen vakken van 8 met verloop
punt:   mov  ax, 0xFFFF
        test bl, bl
        jz   .r
        test bh, bh
        jz   .r
        cmp  bl, 63
        je   .r
        cmp  bh, 63
        je   .r
        push cx
        push dx
        mov  dl, bl
        shr  dl, 3
        mov  dh, bh
        shr  dh, 3
        add  dl, dh
        test dl, 1
        jz   .b
        movzx ax, bl                    ; rood s / 2, groen 8, blauw t / 2
        shr  ax, 1
        shl  ax, 11
        or   ax, 8 << 5
        movzx cx, bh
        shr  cx, 1
        or   ax, cx
        jmp  .k
.b:     movzx ax, bh                    ; rood t / 2, groen s, blauw 4
        shr  ax, 1
        shl  ax, 11
        movzx cx, bl
        shl  cx, 5
        or   ax, cx
        or   ax, 4
.k:     pop  dx
        pop  cx
.r:     ret

meld:   pushf                           ; tekst staat achter de aanroep; de vlaggen blijven
        mov  si, goed
        jz   .g
        mov  si, slecht
.g:     call druk
        popf
        pop  si
        pushf
        call druk
        popf
        jmp  si
druk:   push ax
        push dx
        push di
        mov  di, [SCHRIJF]
        mov  dx, 0x402
.d:     cs   lodsb
        test al, al
        jz   .e
        out  dx, al
        mov  [es:di], al
        inc  di
        mov  byte [es:di], 0
        jmp  .d
.e:     mov  [SCHRIJF], di
        pop  di
        pop  dx
        pop  ax
        ret
goed    db "OK    ", 0
slecht  db "FOUT  ", 0
slot    db "KLAAR", 13, 10, 0
        align 8
gdt:    dq   0, 0x00CF92000000FFFF
gdt_p:  dw   15
        dd   0xF0000 + gdt
%include "voodoo.inc"

        times 0xFFF0 - ($ - $$) db 0
        jmp  0xF000:start
        times 0x10000 - ($ - $$) db 0
