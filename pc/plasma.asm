; plasma.asm - VGA-demo voor DOS: 320x200 met 256 kleuren (stand 13h), elke punt per beeld opnieuw berekend. Vertalen: yasm -f bin -o PLASMA.COM pc/plasma.asm
; Een toets stopt hem; daarna staat het aantal beelden per seconde op het scherm.
cpu 386
bits 16
org 100h
begin:  cld
        ; sinustabel van 256 bytes: s'' = -s in vaste komma
        mov di, sinus
        xor eax, eax                        ; s
        mov ebx, 0C90FDBh/4                 ; ds, zo gekozen dat 256 stappen een omwenteling zijn
        mov cx, 256
.sin:   mov edx, eax
        sar edx, 16
        add dl, 64
        mov [di], dl
        inc di
        mov edx, ebx
        imul edx, edx, 25
        sar edx, 10
        add eax, edx
        mov edx, eax
        imul edx, edx, 25
        sar edx, 10
        sub ebx, edx
        loop .sin
        mov ax, 13h
        int 10h
        ; kleuren: drie golven die 85 van elkaar verschillen
        mov dx, 3C8h
        xor al, al
        out dx, al
        inc dx
        xor bx, bx
.kl:    mov al, [sinus+bx]
        shr al, 1
        out dx, al
        lea si, [bx+85]
        and si, 255
        mov al, [sinus+si]
        shr al, 1
        out dx, al
        lea si, [bx+170]
        and si, 255
        mov al, [sinus+si]
        shr al, 1
        out dx, al
        inc bl
        jnz .kl
        xor ax, ax
        mov fs, ax
        mov ax, 0A000h
        mov es, ax
        mov eax, [fs:46Ch]
        mov [t0], eax
.beeld: xor di, di
        xor bp, bp                          ; y
.rij:   mov bx, bp
        add bl, [tijd]
        mov dl, [sinus+bx]                  ; golf over y
        mov bx, bp
        shl bl, 1
        sub bl, [tijd2]
        add dl, [sinus+bx]
        mov cx, 80
        mov dh, [tijd2]                     ; loopt met x mee
        mov si, sinus
.x:     xor bx, bx
%assign k 0
%rep 4
        mov bl, dh
        mov al, [si+bx]
        add bl, dl
        add al, [si+bx]
        add al, dl
        inc dh
        ror eax, 8
%assign k k+1
%endrep
        stosd
        dec cx
        jnz .x
        inc bp
        cmp bp, 200
        jb .rij
        add byte [tijd], 2
        inc byte [tijd2]
        inc dword [beelden]
        mov ah, 1
        int 16h
        jz .beeld
        xor ah, ah
        int 16h
        mov eax, [fs:46Ch]
        sub eax, [t0]
        jnz .ok
        inc eax
.ok:    mov ecx, eax
        mov ax, 3
        int 10h
        mov eax, [beelden]                  ; 18,2065 tikken per seconde; een cijfer achter de komma
        mov ebx, 182
        mul ebx
        div ecx
        xor edx, edx
        mov ebx, 10
        div ebx
        push dx
        call getal
        mov dl, ','
        mov ah, 2
        int 21h
        pop dx
        add dl, '0'
        mov ah, 2
        int 21h
        mov dx, tekst
        mov ah, 9
        int 21h
        mov ax, 4C00h
        int 21h
getal:  mov ebx, 10
        xor cx, cx
.l:     xor edx, edx
        div ebx
        push dx
        inc cx
        or eax, eax
        jnz .l
.p:     pop dx
        add dl, '0'
        mov ah, 2
        int 21h
        loop .p
        ret
tekst   db ' beelden per seconde (320x200, 256 kleuren)', 13, 10, '$'
tijd    db 0
tijd2   db 0
t0      dd 0
beelden dd 0
sinus:
