; ROM die de fout in de z86 uitlokt die pc/z86_herstel.py herstelt: een deling op een verkeerd voorspelde weg, gevolgd door een ketting ladingen.
; De dode uitslag van de deling kan dan in de ketting belanden. Meldt het aantal foute kettingen: met fdiv, met div en met mul; hoort 0000 0000 0000 te zijn.
; yasm -f bin -o deling.bin pc/deling.asm ; geef hem als +bios= aan de simulatie van pc/bouw_dos.sh, met +stop
        bits 16
        cpu 586
        org 0
CEL     equ 0x2000
N       equ 40
start:  cli
        cld
        mov eax, cr0
        and eax, 0x9FFFFFF1                     ; caches aan, geen EM en TS
        mov cr0, eax
        xor ax, ax
        mov ds, ax
        mov es, ax
        mov ss, ax
        mov sp, 0x7000
        xor di, di                              ; geheugen vanaf 0 is nul: een ketting met adres 0 blijft daar hangen
        mov cx, 0x3000
        rep stosw
        mov di, CEL                             ; elke cel wijst naar de volgende
        mov eax, CEL + 8
        mov cx, N
.c:     mov [di], eax
        add di, 8
        add eax, 8
        loop .c
        fninit
        fld1
        fadd st0, st0                           ; 2
        fld1                                    ; st0 = 1, st1 = 2
        mov edi, 0x1234567
%macro proef 1
        mov word [0x7100], 0                    ; fouten
        mov word [0x7102], 0                    ; aantal vulopdrachten
%%v:    mov ax, %%nop + 64
        sub ax, [0x7102]
        mov [0x7104], ax
        mov si, 12                              ; keer per aantal
%%l:    mov eax, edi                            ; toevalsgetal (xorshift)
        shl eax, 13
        xor edi, eax
        mov eax, edi
        shr eax, 17
        xor edi, eax
        mov eax, edi
        shl eax, 5
        xor edi, eax
        mov ebx, CEL
        xor edx, edx
        mov eax, 1000
        mov ebp, 7
        mov ecx, edi
%rep 8
        imul ecx, ecx, 1                        ; de sprong valt laat
%endrep
        test cl, 1
        jnz %%k                                 ; de helft van de keren verkeerd voorspeld
%if %1 = 0
        fdiv st0, st1
        fmul st0, st1
%elif %1 = 1
        div ebp
%else
        mul ebp
%endif
%%k:    jmp [0x7104]
%%nop:  times 64 nop
%rep N
        mov ebx, [ebx]
%endrep
        cmp ebx, CEL + 8*N
        je %%g
        inc word [0x7100]
%%g:    dec si
        jnz %%l
        inc word [0x7102]
        cmp word [0x7102], 64
        jbe %%v
        mov ax, [0x7100]
        call hex
%endmacro
        proef 0
        proef 1
        proef 2
        mov si, klaar
.m:     cs lodsb
        mov dx, 0x402
        out dx, al
        test al, al
        jnz .m
.h:     hlt
        jmp .h
hex:    mov cx, 4
.h:     rol ax, 4
        push ax
        and al, 15
        add al, '0'
        cmp al, '9'
        jbe .z
        add al, 7
.z:     mov dx, 0x402
        out dx, al
        pop ax
        loop .h
        mov al, ' '
        mov dx, 0x402
        out dx, al
        ret
klaar:  db "KLAAR", 0
        times 0xFFF0 - ($ - $$) db 0
        jmp 0xF000:start
        times 0x10000 - ($ - $$) db 0
