; vrtbios_boot.asm - opstartsector die pc/vrtbios.asm toetst op de Vérité-kaart in QEMU (tests/vrtbios_test.py) en in RTL (pc/tb_dos.sv, zie pc/README.md). Zonder bestanden van derden.
; Schrijft per toets een regel "naam=hex" naar COM1 en stopt QEMU via isa-debug-exit (poort F4h).
        bits 16
        org 7C00h
        xor ax, ax
        mov ds, ax
        mov es, ax
        mov ss, ax
        mov sp, 7C00h
        mov ax, 0B101h
        int 1Ah
        mov eax, edx
        mov bp, t_pci
        call toon                       ; 'PCI '
        mov ax, 0B102h
        mov cx, 2000h
        mov dx, 1163h
        xor si, si
        int 1Ah
        movzx eax, ah
        mov bp, t_zoek
        call toon                       ; 0 = kaart gevonden
        mov ax, 0B10Ah                  ; configuratie lezen: BAR1 = I/O-basis
        mov di, 14h
        int 1Ah
        and cl, 0FCh
        mov [io], cx
        mov ax, 4F02h
        mov bx, 10Eh                    ; 320x200, 565
        int 10h
        movzx eax, ax
        mov bp, t_stand
        call toon                       ; 4F
        mov dx, [io]
        add dx, 88h
        in eax, dx
        and eax, 0FFh
        mov bp, t_breed
        call toon                       ; 320 / 8 - 1
        mov ax, 158Dh
        int 10h
        movzx eax, dx                   ; dx:cx = lijst; adres van het kleurentabelprogramma op +13h (na de kop van 6 bytes en 9 bytes)
        mov es, ax
        mov bx, cx
        mov eax, [es:bx+15]
        mov [prog], eax
        mov bp, t_prog
        call toon
        mov ax, 1582h                   ; vasthouden, zet ook het programma klaar
        int 10h
        movzx eax, ax
        mov bp, t_hou
        call toon                       ; 15
        mov dx, [io]                    ; twee kleuren in de FIFO, dan starten op het programma zelf
        mov eax, 2
        out dx, eax
        mov eax, 112233h
        out dx, eax
        mov eax, 445566h
        out dx, eax
        mov cx, [prog]
        mov dx, [prog+2]
        mov ax, 1583h
        int 10h
        movzx eax, ax
        mov bp, t_start
        call toon                       ; 15
        mov dx, [io]
        add dx, 40h                     ; FIFOInFree: 32 = alles gelezen
wacht:     in al, dx
        and al, 3Fh
        cmp al, 32
        jne wacht
        mov dx, [io]
        add dx, 0B3h
        mov al, 1                       ; tweede kleur terug
        out dx, al
        mov dx, [io]
        add dx, 0B1h
        xor eax, eax
        in al, dx
        shl eax, 8
        in al, dx
        shl eax, 8
        in al, dx
        mov bp, t_kleur
        call toon
        mov si, t_af
.af:    lodsb
        test al, al
        jz .uit
        call teken
        jmp .af
.uit:   mov al, 0
        out 0F4h, al
        jmp $
toon:   pushad                          ; bp = naam, eax = waarde
        mov ebx, eax
.1:     mov al, [ds:bp]
        inc bp
        test al, al
        jz .2
        call teken
        jmp .1
.2:     mov cx, 8
.3:     rol ebx, 4
        mov al, bl
        and al, 15
        cmp al, 10
        sbb al, 69h
        das
        call teken
        loop .3
        mov al, 10
        call teken
        popad
        ret
teken:  push dx
        mov dx, 3F8h
        out dx, al
        mov dx, 402h                    ; onze eigen pc heeft geen COM1 maar wel deze poort
        out dx, al
        pop dx
        ret
t_pci   db 'pci=', 0
t_zoek  db 'zoek=', 0
t_stand db 'stand=', 0
t_breed db 'breed=', 0
t_prog  db 'prog=', 0
t_hou   db 'hou=', 0
t_start db 'start=', 0
t_kleur db 'kleur=', 0
t_af    db 'KLAAR', 0           ; tb_dos.sv stopt hierop
io      equ 7E00h
prog    equ 7E04h
        times 510-($-$$) db 0
        dw 0AA55h
