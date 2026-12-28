; vrtbios.asm - ROM voor de Vérité in de kleine pc: PCI-BIOS (INT 1Ah B1h), VBE (INT 10h 4Fh) en de eigen functies van Rendition (15h).
; Bouwen: python3 tools/vrtbios.py uit.rom. Komt op C8000 (of een andere plek van 2 KB) en wordt door de BIOS gestart.
; Eigen werk. Wat Speedy3D verwacht staat in ronde 28 van SPEC_NOTES.md. 1582h, 1583h en 1584h zijn afgeleid uit gelijkwaardige
; routines in vQuake [M]: vasthouden, starten op dx:cx, en van VGA naar het eigen beeld. De andere melden alleen "goed" [A].
        bits 16
        org 0
ROM_BLOKKEN equ 8
REG_CTL  equ 84h
        db 55h, 0AAh, ROM_BLOKKEN
        jmp near begin

; ------------------------------------------------------------------ installeren
begin:  pushad
        push ds
        push es
        xor ax, ax
        mov ds, ax
        mov eax, [10h*4]
        ; oude INT 10h en 1Ah bewaren in twee ongebruikte vectoren (de ROM zelf is niet te beschrijven)
        cli
        mov [OUD10*4], eax
        mov eax, [1Ah*4]
        mov [OUD1A*4], eax
        mov word [10h*4], int10
        mov [10h*4+2], cs
        mov word [1Ah*4], int1a
        mov [1Ah*4+2], cs
        mov dword [STAND*4], 0
        ; Onze eigen pc heeft een BIOS zonder PCI: dan krijgt de kaart hier zijn adressen. Heeft hij ze al, dan blijft dat zo.
        xor bx, bx
.p1:    xor di, di
        call cfg_a
        call cfg_r
        cmp ax, 1163h
        je .p2
        add bx, 8
        cmp bx, 100h
        jb .p1
        jmp .p9
.p2:    mov di, 10h
        call cfg_a
        call cfg_r
        test eax, 0FFFFFFF0h
        jnz .p9
        mov ecx, 0E0000000h             ; geheugen, 16 MB
        call cfg_w
        mov di, 14h
        mov ecx, 0D000h                 ; poorten
        call cfg_w
        mov di, 18h
        mov ecx, 0E1000000h             ; FIFO en registers, 256 KB
        call cfg_w
        mov di, 4
        mov ecx, 3                      ; geheugen en poorten aan
        call cfg_w
        call wis                        ; alleen hier: een BIOS met PCI kan boven in het geheugen al tabellen hebben gezet
.p9:    ; Een Voodoo ernaast (121A:0001, of 0002: een Voodoo 2) krijgt E2000000, 16 MB; ook alleen als hij nog geen adres heeft.
        xor bx, bx
.d1:    xor di, di
        call cfg_a
        call cfg_r
        cmp eax, 0001121Ah
        je .d2
        cmp eax, 0002121Ah
        je .d2
        add bx, 8
        cmp bx, 100h
        jb .d1
        jmp .d9
.d2:    mov di, 10h
        call cfg_a
        call cfg_r
        test eax, 0FFFFFFF0h
        jnz .d9
        mov ecx, 0E2000000h
        call cfg_w
        mov di, 4
        mov ecx, 2
        call cfg_w
.d9:
        sti
        ; De OPL3 van de geluidskaart stil: een herstart wist zijn registers, maar niet de sterkte van een klinkende noot, en die sterft
        ; dan nooit uit. Alle toetsen los en de snelste uitsterftijd. Zonder geluidskaart doet dit niets.
        mov dx, 388h
.o1:    mov ax, 0F80h                   ; 80-95: uitsterven op 15
.o2:    call opl
        inc al
        cmp al, 96h
        jb .o2
        mov ax, 00B0h                   ; B0-B8: toets los; en A0-A8: toonhoogte 0, dan staat ook het restje van -2 stil
.o3:    call opl
        sub al, 10h
        call opl
        add al, 11h
        cmp al, 0B9h
        jb .o3
        add dx, 2                       ; en de tweede helft
        cmp dx, 38Ah
        je .o1
        pop es
        pop ds
        popad
        retf
; Geheugen boven 16 MB (CMOS 34/35, stukken van 64 KB) een keer beschrijven: DDR4 begint met willekeurige inhoud en pariteit.
wis:    mov al, 35h
        out 70h, al
        in al, 71h
        mov ah, al
        mov al, 34h
        out 70h, al
        in al, 71h
        movzx ecx, ax
        jcxz .uit
        shl ecx, 14                     ; dubbelwoorden
        in al, 92h                      ; A20 open
        push ax
        or al, 2
        and al, 0FEh
        out 92h, al
        push es
        push dword 00CF9200h            ; tabel op de stapel: een vlakke selector 8
        push dword 0000FFFFh
        push dword 0
        push dword 0
        mov bp, sp
        xor eax, eax
        mov ax, ss
        shl eax, 4
        movzx edi, sp
        add eax, edi
        push eax
        push word 15
        mov di, sp
        lgdt [ss:di]
        mov eax, cr0
        or al, 1
        mov cr0, eax
        mov dx, 8
        mov es, dx
        and al, 0FEh
        mov cr0, eax
        xor ax, ax
        mov es, ax
        mov edi, 1000000h
        xor eax, eax
        cld
        a32 rep stosd
        add sp, 22
        pop es
        pop ax
        and al, 0FEh
        out 92h, al
.uit:   ret
OUD10   equ 0C0h                        ; [A] vrije vectoren; STAND bewaart de stand (woord) en de regelafstand (woord)
OUD1A   equ 0C1h
STAND   equ 0C2h

; ------------------------------------------------------------------ OPL-register al = ah, poorten dx en dx+1
opl:    push cx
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

; ------------------------------------------------------------------ PCI-configuratie: eax = CF8-adres
cfg_r:  push dx                         ; leest een dubbelwoord naar eax
        mov dx, 0CF8h
        and al, 0FCh
        out dx, eax
        mov dx, 0CFCh
        in eax, dx
        pop dx
        ret
; bx = apparaat, di = register, ecx = waarde
cfg_w:  push dx
        call cfg_a
        mov dx, 0CF8h
        out dx, eax
        mov dx, 0CFCh
        mov eax, ecx
        out dx, eax
        pop dx
        ret
; bx = bus/apparaat/functie, di = register -> eax = CF8-adres
cfg_a:  movzx eax, bx
        shl eax, 8
        or eax, 80000000h
        push di
        and di, 0FCh
        or ax, di
        pop di
        ret

int1a:  cmp ah, 0B1h
        je .pci
        push bp                         ; doorgeven aan de oude
        sub sp, 4
        push ds
        push eax
        xor ax, ax
        mov ds, ax
        mov eax, [OUD1A*4]
        mov bp, sp
        mov [bp+6], eax
        pop eax
        pop ds
        mov bp, sp
        mov bp, [bp+4]
        retf 2                          ; springt naar de oude; bp op de stapel is dan weg
.pci:   cmp al, 1
        je .aanwezig
        cmp al, 2
        je .zoek
        cmp al, 3
        je .klasse
        cmp al, 8
        jb .fout
        cmp al, 0Dh
        ja .fout
        jmp .config
.fout:  mov ah, 81h
.mis:   push bp
        mov bp, sp
        or byte [bp+6], 1
        pop bp
        iret
.goed:  mov ah, 0
        push bp
        mov bp, sp
        and byte [bp+6], 0FEh
        pop bp
        iret
.aanwezig:
        mov edx, 20494350h              ; "PCI "
        mov ax, 0001h                   ; mechanisme 1
        mov bx, 0210h
        mov cl, 0
        jmp .goed
; cx = apparaat, dx = maker, si = hoeveelste -> bx
.zoek:  push eax
        push edi
        push si
        push ecx
        shl ecx, 16
        mov cx, dx
        mov edi, ecx
        xor bx, bx
.z1:    push di
        xor di, di
        call cfg_a
        pop di
        call cfg_r
        cmp eax, edi
        jne .z2
        sub si, 1
        jc .z3
.z2:    add bx, 8
        cmp bx, 100h
        jb .z1
        pop ecx
        pop si
        pop edi
        pop eax
        mov ah, 86h
        jmp .mis
.z3:    pop ecx
        pop si
        pop edi
        pop eax
        jmp .goed
; ecx = klasse (24 bits), si = hoeveelste -> bx
.klasse:
        push eax
        push edi
        push si
        push ecx
        and ecx, 0FFFFFFh
        xor bx, bx
.k1:    mov di, 8
        call cfg_a
        call cfg_r
        shr eax, 8
        cmp eax, ecx
        jne .k2
        sub si, 1
        jc .z3
.k2:    add bx, 8
        cmp bx, 100h
        jb .k1
        pop ecx
        pop si
        pop edi
        pop eax
        mov ah, 86h
        jmp .mis
; al = 8,9,A lezen (byte, woord, dubbelwoord), B,C,D schrijven; bx = apparaat, di = register, ecx = waarde
.config:
        push edx
        push eax
        call cfg_a
        mov dx, 0CF8h
        out dx, eax
        pop eax
        mov dx, di
        and dx, 3
        add dx, 0CFCh
        push eax
        cmp al, 8
        je .rb
        cmp al, 9
        je .rw
        cmp al, 0Ah
        je .rd
        cmp al, 0Bh
        je .wb
        cmp al, 0Ch
        je .ww
        mov eax, ecx
        out dx, eax
        jmp .ck
.wb:    mov al, cl
        out dx, al
        jmp .ck
.ww:    mov ax, cx
        out dx, ax
        jmp .ck
.rb:    in al, dx
        mov cl, al
        jmp .ck
.rw:    in ax, dx
        mov cx, ax
        jmp .ck
.rd:    in eax, dx
        mov ecx, eax
.ck:    pop eax
        pop edx
        jmp .goed

; ------------------------------------------------------------------ de Vérité zoeken -> dx = I/O-basis, of carry
kaart:  push eax
        push bx
        push di
        xor bx, bx
.1:     xor di, di
        call cfg_a
        call cfg_r
        cmp ax, 1163h
        je .2
        add bx, 8
        cmp bx, 100h
        jb .1
        stc
        jmp .3
.2:     mov di, 14h
        call cfg_a
        call cfg_r
        mov dx, ax
        and dx, 0FF00h
        clc
.3:     pop di
        pop bx
        pop eax
        ret

; ------------------------------------------------------------------ INT 10h
int10:  cmp ah, 4Fh
        je .vbe
        cmp ah, 15h
        je .rend
        cmp ah, 0
        jne .oud
        call naar_vga
.oud:   push bp
        sub sp, 4
        push ds
        push eax
        xor ax, ax
        mov ds, ax
        mov eax, [OUD10*4]
        mov bp, sp
        mov [bp+6], eax
        pop eax
        pop ds
        mov bp, sp
        mov bp, [bp+4]
        retf 2
.rend:  cmp al, 8Dh
        je .gegevens
        cmp al, 80h
        jb .oud
        cmp al, 8Ch
        ja .oud
        cmp al, 82h
        je .r82
        cmp al, 83h
        je .r83
        cmp al, 84h
        je .r84
.rgoed: mov ax, 0015h
        iret
.rfout: mov ax, 0115h
        iret
.r82:   push dx
        call kaart
        jc .r8f
        call hou_vast
        call zet_palet
        pop dx
        jmp .rgoed
.r8f:   pop dx
        jmp .rfout
.r83:   pushad
        mov bx, dx                      ; adres
        shl ebx, 16
        mov bx, cx
        call kaart
        jc .r83f
        call start
        popad
        jmp .rgoed
.r83f:  popad
        jmp .rfout
.r84:   push dx
        call kaart
        jc .r8f
        add dx, 72h
        in al, dx
        and al, 0FDh
        or al, 1
        out dx, al
        sub dx, 72h-48h
        in al, dx
        and al, 0FDh
        out dx, al
        pop dx
        jmp .rgoed
.gegevens:                              ; plaats van de kaartgegevens in dx:cx
        mov dx, cs
        mov cx, gegevens
        mov ax, 0015h
        iret
.vbe:   cmp al, 0
        je .info
        cmp al, 1
        je .stand
        cmp al, 2
        je .zet
        cmp al, 3
        je .welke
        cmp al, 6
        je .regel
        cmp al, 7
        je .begin
.nee:   mov ax, 014Fh
        iret
.ja:    mov ax, 004Fh
        iret

.info:  push cx
        push si
        push di
        push ds
        push cs
        pop ds
        cld
        mov si, vbeinfo
        mov cx, vbeinfo_n
        rep movsb
        pop ds
        pop di
        pop si
        pop cx
        mov [es:di+6+2], cs             ; de verwijzingen wijzen naar deze ROM
        mov [es:di+0Eh+2], cs
        mov [es:di+16h+2], cs
        mov [es:di+1Ah+2], cs
        mov [es:di+1Eh+2], cs
        jmp .ja

.stand: push si                         ; cx = stand -> 256 bytes op es:di
        call vind
        jc .st1
        pushad
        mov dx, [cs:si+2]
        mov bp, [cs:si+4]
        push di
        xor ax, ax
        mov cx, 128
        cld
        rep stosw
        pop di
        mov word [es:di], 009Bh         ; aanwezig, kleur, grafisch, lineair
        mov byte [es:di+2], 7
        mov word [es:di+4], 64
        mov word [es:di+6], 64
        mov word [es:di+8], 0A000h
        mov [es:di+12h], dx
        mov [es:di+14h], bp
        add dx, dx
        mov [es:di+10h], dx
        mov word [es:di+16h], 1008h
        mov byte [es:di+18h], 1
        mov byte [es:di+19h], 16
        mov byte [es:di+1Ah], 1
        mov byte [es:di+1Bh], 6         ; rechtstreekse kleur
        mov byte [es:di+1Dh], 1
        mov byte [es:di+1Eh], 1
        mov dword [es:di+1Fh], 05060B05h ; rood 5 op 11, groen 6 op 5
        mov word [es:di+23h], 0005h     ; blauw 5 op 0
        call kaart
        jc .st2
        push di
        xor bx, bx
.st3:   xor di, di
        call cfg_a
        call cfg_r
        cmp ax, 1163h
        je .st4
        add bx, 8
        jmp .st3
.st4:   mov di, 10h
        call cfg_a
        call cfg_r
        pop di
        and al, 0F0h
        mov [es:di+28h], eax
.st2:   popad
        pop si
        jmp .ja
.st1:   pop si
        jmp .nee

.zet:   push si
        push cx
        mov cx, bx
        and cx, 3FFFh
        cmp cx, 7Fh
        je .eigen
        call vind
        jc .z1
        pushad
        call kaart
        jc .z2
        mov cx, [cs:si+2]               ; breedte
        push dx
        add dx, 72h
        mov ax, 1                       ; Mode: eigen beeld, geen VGA
        out dx, al
        pop dx
        push dx
        add dx, 88h
        movzx eax, cx
        shr eax, 3
        dec eax
        or eax, 00230400h               ; [A] randen; ze bepalen alleen de duur van een lijn
        out dx, eax
        add dx, 4
        movzx eax, word [cs:si+4]
        dec eax
        or eax, 00810000h
        out dx, eax
        pop dx
        push dx
        add dx, 94h
        xor eax, eax
        out dx, eax
        pop dx
        add cx, cx
        call regel                      ; regelafstand = breedte
        push dx
        add dx, REG_CTL
        mov eax, 00000704h              ; [A] beeld en synchronisatie aan, formaat 4 = 565
        out dx, eax
        pop dx
        push ds
        xor ax, ax
        mov ds, ax
        mov ax, [cs:si]
        mov [STAND*4], ax
        pop ds
        popad
        pop cx
        pop si
        jmp .ja
.z2:    popad
        pop cx
        pop si
        jmp .nee
.eigen: push dx                         ; [M] stand 7Fh van vQuake: wel het eigen beeld, maar geen afmetingen
        push ax
        call kaart
        jc .e1
        add dx, 72h
        mov al, 1
        out dx, al
        push ds
        xor ax, ax
        mov ds, ax
        mov word [STAND*4], 7Fh
        pop ds
        clc
.e1:    pop ax
        pop dx
        pop cx
        pop si
        jc .nee
        jmp .ja
.z1:    pop cx
        pop si
        call naar_vga
        mov ax, 4F02h
        jmp .oud

.welke: push ds
        xor bx, bx
        mov ds, bx
        mov bx, [STAND*4]
        pop ds
        or bx, bx
        jnz .ja
        mov bx, 3
        jmp .ja

.regel: push dx                         ; bl: 0 = in pixels, 1 = vraag, 2 = in bytes
        call kaart
        jc .r9
        cmp bl, 1
        je .r1
        cmp bl, 2
        je .r2
        add cx, cx
.r2:    add cx, 7
        and cl, 0F8h
        call regel
.r1:    push ds
        push ax
        xor ax, ax
        mov ds, ax
        mov bx, [STAND*4+2]
        pop ax
        pop ds
        pop dx
        mov cx, bx
        shr cx, 1
        mov dx, 1024
        jmp .ja
.r9:    pop dx
        jmp .nee

.begin: cmp bl, 1                       ; begin van het beeld: cx = pixel, dx = lijn; vraag geeft 0
        je .b1
        pushad
        mov si, dx
        call kaart
        jc .b2
        push ds
        xor ax, ax
        mov ds, ax
        movzx eax, word [STAND*4+2]
        pop ds
        movzx esi, si
        imul eax, esi
        movzx ecx, cx
        lea eax, [eax+ecx*2]
        add dx, 94h
        out dx, eax
.b2:    popad
        jmp .ja
.b1:    xor cx, cx
        xor dx, dx
        mov bh, 0
        jmp .ja

; dx = I/O-basis: eigen stand aan, kern vast
hou_vast:
        push ax
        push dx
        add dx, 72h
        in al, dx
        or al, 1
        out dx, al
        sub dx, 72h-48h
        in al, dx
        or al, 2
        out dx, al
.1:     add dx, 2                       ; Status bit 1: de kern staat stil
        in al, dx
        sub dx, 2
        test al, 2
        jz .1
        pop dx
        pop ax
        ret

; eax = instructie: laat de vastgehouden kern hem uitvoeren
voer:   push eax
        push cx
        push dx
        push eax
        add dx, 60h
        mov eax, 80h                    ; het decodeerregister
        out dx, eax
        pop eax
        add dx, 4
        out dx, eax
        sub dx, 64h-48h
        in al, dx
        or al, 6                        ; HoldRISC en StepRISC
        out dx, al
        mov cx, 0FFFFh
.1:     in al, dx
        test al, 4
        loopnz .1
        pop dx
        pop cx
        pop eax
        ret

; Zet het chipprogramma `palet` op PALET in het geheugen van de kaart, door de vastgehouden kern de woorden te laten schrijven
zet_palet:
        pushad
        mov si, palet
        mov ebx, 76A10000h + PALET      ; li %161, adres
.1:     mov ecx, [cs:si]
        movzx eax, cx
        or eax, 76A00000h               ; li %160, laag
        call voer
        mov eax, ecx
        shr eax, 16
        or eax, 77A10000h               ; lui %161, hoog
        call voer
        mov eax, 15A0A0A1h              ; or %160, %160, %161
        call voer
        mov eax, ebx
        call voer
        mov eax, 7A00A0A1h              ; sw 0(%161), %160
        call voer
        add ebx, 4
        add si, 4
        cmp si, palet.eind
        jb .1
        popad
        ret

; Kleurentabel laden. De microcode van Speedy3D roept dit aan bij opdracht 21h [M]: %128 = eerste kleur; in de FIFO het aantal en de kleuren.
; [A] rood staat in bits 23:16. Alleen %160-%163 worden gebruikt.
PALET   equ 800h                        ; in de eerste 4 KB, die volgens de kaartgegevens bezet zijn
palet:  dd 10A02100h                    ; add %160, fifo, zero
        dd 77A1FFE0h                    ; lui %161, 0xffe0
        dd 76A20580h                    ; li %162, 0x0580
        dd 15A1A1A2h                    ; or %161, %161, %162
        dd 7A0080A1h                    ; sw 0(%161), %128       schrijfindex
        dd 10A22100h                    ; add %162, fifo, zero   lus
        dd 47A3A210h                    ; sr %163, %162, 16
        dd 7A02A3A1h                    ; sw 2(%161), %163       rood
        dd 47A3A208h                    ; sr %163, %162, 8
        dd 7A02A3A1h                    ; sw 2(%161), %163       groen
        dd 01A0A001h                    ; sub %160, %160, 1
        dd 64FFF9A0h                    ; bgz %160, lus
        dd 7A02A2A1h                    ; sw 2(%161), %162       blauw
        dd 6F0000FEh                    ; jmprl zero, (ra)
        dd 0
.eind:

; ebx = begin van de microcode, dx = I/O-basis. Volgorde als in vQuake
start:  call hou_vast
        mov eax, 05252508h              ; ICacheOff aan
        call .drie
        mov ecx, 6C000000h              ; met sprongen de instructiecache leegmaken
.1:     mov eax, ecx
        call voer
        xor eax, eax
        call voer
        add ecx, 8
        test cx, 200h
        jz .1
        mov eax, 02252508h              ; ICacheOff uit
        call .drie
        mov eax, ebx
        shr eax, 2
        and eax, 0FFFFFFh
        or eax, 6C000000h
        call voer
        xor eax, eax
        call voer
        add dx, 48h
        in al, dx
        and al, 0FDh
        out dx, al
        ret
.drie:  call voer
        xor eax, eax
        call voer
        call voer
        jmp voer

; cx = stand -> si = regel in de tabel, of carry
vind:   mov si, standen
.1:     cmp word [cs:si], 0FFFFh
        je .2
        cmp [cs:si], cx
        je .3
        add si, 6
        jmp .1
.2:     stc
.3:     ret

; cx = regelafstand in bytes, dx = I/O-basis: CRTCOffset zoals vQuake het rekent (FIFO van 64 bytes, begin op een veelvoud van 8)
regel:  pushad
        push ds
        xor ax, ax
        mov ds, ax
        mov [STAND*4+2], cx
        pop ds
        push dx
        add dx, 88h
        in eax, dx
        pop dx
        and eax, 0FFh
        inc eax
        shl eax, 4                      ; breedte in bytes bij 16 bits
        movzx ebx, cx
        sub ebx, eax
        and eax, 63
        jnz .1
        mov eax, 64
.1:     add eax, ebx
        add dx, 98h
        out dx, eax
        popad
        ret

naar_vga:
        push dx
        push ax
        push ds
        call kaart
        jc .1
        add dx, 72h
        mov al, 2
        out dx, al
.1:     xor ax, ax
        mov ds, ax
        mov word [STAND*4], 0
        pop ds
        pop ax
        pop dx
        ret

; ------------------------------------------------------------------ gegevens
gegevens:                               ; lijst zoals in een PCI-ROM: 90h, lengte, sleutel "ZC", lengte 16
        db 90h
        dw 19
        db 'Z', 'C', 16
        db 0C0h                         ; I/O-basis en geheugenbasis: alleen niet nul, vQuake haalt de echte uit de configuratieruimte
        db 0E0h
        db 11                           ; interrupt
        dw 0080h                        ; 8 MB
        dw 0080h                        ; [A] eerste 4 KB en laatste 0 bytes bezet
        dw 0
        dd PALET                        ; chipprogramma voor de kleurentabel; vQuake geeft dit als eerste woord aan de microcode [M]
        dw 0
        db 0                            ; soort microcode: bits 3:2 moeten 0 zijn
        db 79h, 0
vbeinfo:
        db 'VESA'
        dw 0200h
        dw merk, 0
        dd 1
        dw lijst, 0
        dw 128                          ; 8 MB in stukken van 64 KB
        dw 0100h
        dw merk, 0
        dw merk, 0
        dw merk, 0
vbeinfo_n equ $ - vbeinfo
merk:   db 'Verite 1768', 0
%macro STANDEN 1
        %1 10Eh, 320, 200
        %1 130h, 320, 240
        %1 131h, 400, 300
        %1 132h, 512, 384
        %1 133h, 640, 400
        %1 111h, 640, 480
        %1 114h, 800, 600
%endmacro
%macro NUMMER 3
        dw %1
%endmacro
%macro REGEL 3
        dw %1, %2, %3
%endmacro
lijst:  STANDEN NUMMER
        dw 0FFFFh
standen: STANDEN REGEL
        dw 0FFFFh
        times ROM_BLOKKEN*512-1-($-$$) db 0
        db 0                            ; controlegetal, ingevuld door tools/vrtbios.py
