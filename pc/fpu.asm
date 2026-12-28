; fpu.asm - wat kosten kommagetallen de processor? Uitkomst: klokken van de processor per bewerking, in tienden.
; DOS: yasm -f bin -dCOM -o FPU.COM pc/fpu.asm      ROM voor de simulatie van pc/bouw_dos.sh: yasm -f bin -o fpu.bin pc/fpu.asm, met +bios= en +stop
; a optelketen, m maalketen, b de lus van BENCH (maal en plus om en om), A vier optellingen naast elkaar, M vier vermenigvuldigingen naast elkaar,
; k inproduct van 3 (9 bewerkingen, zoals Quake punten draait), g de transformatie van een punt met twaalf getallen (per punt), l fld en fstp van 32 bits, s opslaan en dezelfde plek
; teruglezen, d deelketen van 64 bits, e deelketen van 24 bits (stand van Quake), D deling met vier gewone opdrachten ernaast, w wortel van 24 bits,
; i fild, f fistp, c fcomp met fnstsw en test, x fxch, h fadd uit het geheugen (keten), n fldcw heen en terug (per paar)
        bits 16
        cpu 686
%ifdef COM
        org 0x100
%else
        org 0
%endif
BUF     equ 0x7000
start:  cli
        cld
%ifdef COM
        push cs
        pop ds
%else
        xor ax, ax
        mov ss, ax
        mov sp, 0x6000
        mov ds, ax
%endif
        push ds
        pop es
        mov di, BUF
        xor eax, eax
        mov cx, 1024
        rep stosd
        mov si, getallen                        ; twaalf getallen en een punt op BUF + 100h
        mov di, BUF + 0x100
        mov cx, 16
        cs rep movsd
        mov eax, cr0
        and eax, 0x9FFFFFF3                     ; caches aan, geen EM en TS
        or al, 0x22                             ; NE en MP
        mov cr0, eax

        mov si, tabel
.t:     cs lodsb
        test al, al
        jz .af
        call teken
        cs lodsd
        mov [BUF + 12], eax
        cs lodsw
        mov bp, ax
        cs lodsw
        mov [BUF + 16], ax                      ; stuurwoord: 037Fh 64 bits, 007Fh 24 bits
        push si
        mov cx, 4                               ; de laatste van vier keer telt: caches warm
.r:     push cx
        push bp
        fninit
        fldcw [BUF + 16]
        xor eax, eax
        cpuid
        rdtsc
        mov [BUF + 4], eax
        call bp
        xor eax, eax
        cpuid
        rdtsc
        sub eax, [BUF + 4]
        mov [BUF + 8], eax
        pop bp
        pop cx
        loop .r
        mov eax, [BUF + 8]
        mov edx, 10
        mul edx
        div dword [BUF + 12]
        call getal
        pop si
        jmp .t
.af:
%ifdef COM
        fninit
        sti
        mov ax, 0x4C00
        int 0x21
%else
        mov si, klaar
.m:     cs lodsb
        out 0x80, al
        call teken
        test al, al
        jnz .m
.h:     hlt
        jmp .h
%endif

M       equ BUF + 0x100                         ; matrix van 3 x 4, daarna het punt
P       equ BUF + 0x130
U       equ BUF + 0x200
%macro lus 2+                                   ; %1 keer de regels die volgen, acht keer uitgeschreven
        mov cx, %1
%%l:
%rep 8
        %2
%endrep
        dec cx
        jnz %%l
%endmacro
optel:  fldz
        fld1
        lus 128, fadd st0, st1
        ret
maal:   fld1
        fld1
        lus 128, fmul st0, st1
        ret
omenom: fld dword [P]
        fld1
        mov cx, 128
.l:
%rep 4
        fmul st0, st1
        fadd dword [P]
%endrep
        dec cx
        jnz .l
        ret
%macro vier 1                                   ; vier lopende totalen, fxch ertussen
        fld1
        fld1
        fld1
        fld1
        fld1
        mov cx, 128
%%l:
%rep 2
        %1 st0, st4
        fxch st1
        %1 st0, st4
        fxch st2
        %1 st0, st4
        fxch st3
        %1 st0, st4
        fxch st2
%endrep
        dec cx
        jnz %%l
        ret
%endmacro
optel4: vier fadd
maal4:  vier fmul
inprod: mov cx, 128
.l:     fld dword [P]
        fmul dword [M]
        fld dword [P + 4]
        fmul dword [M + 4]
        fld dword [P + 8]
        fmul dword [M + 8]
        fxch st2
        faddp st1, st0
        faddp st1, st0
        fstp dword [U]
        dec cx
        jnz .l
        ret
punt:   mov cx, 128
.l:
%assign r 0
%rep 3
        fld dword [P]
        fmul dword [M + r]
        fld dword [P + 4]
        fmul dword [M + r + 4]
        fld dword [P + 8]
        fmul dword [M + r + 8]
        fxch st2
        faddp st1, st0
        faddp st1, st0
        fadd dword [M + r + 12]
        fstp dword [U + r]
%assign r r + 16
%endrep
        dec cx
        jnz .l
        ret
laadop: mov cx, 128
.l:
%assign r 0
%rep 8
        fld dword [M + r]
        fstp dword [U + r]
%assign r r + 4
%endrep
        dec cx
        jnz .l
        ret
terug:  fld1
        mov cx, 128
.l:
%rep 8
        fstp dword [U]
        fld dword [U]
%endrep
        dec cx
        jnz .l
        ret
deel:   fld dword [P]
        fld dword [P + 4]
        lus 16, fdiv st0, st1
        ret
deelmet: fld dword [P]
        fld dword [P + 4]
        mov dx, 128
.l:     fdiv st0, st1
        add eax, ebx
        add ecx, ebx
        add esi, ebx
        add edi, ebx
        dec dx
        jnz .l
        ret
wortel: fld dword [P]
        lus 16, fsqrt
        ret
heel:   mov cx, 128
.l:
%rep 8
        fild dword [U + 0x40]
        fstp st0
%endrep
        dec cx
        jnz .l
        ret
rond:   fld1
        lus 128, fist dword [U]
        ret
vergel: fld1
        mov cx, 128
.l:
%rep 4
        fcom dword [U + 0x40]
        fnstsw ax
        test ah, 1
        jnz .n                                  ; nooit
%endrep
        dec cx
        jnz .l
.n:     ret
wissel: fld1
        fld1
        lus 128, fxch st1
        ret
optelg: fld1
        lus 128, fadd dword [P]
        ret
stuur:  mov cx, 32
.l:
%rep 8
        fldcw [cs:sw24]
        fldcw [cs:sw64]
%endrep
        dec cx
        jnz .l
        ret

getal:  mov ebx, 10                             ; eax in tienden, met een punt
        xor cx, cx
.d:     xor edx, edx
        div ebx
        push dx
        inc cx
        test eax, eax
        jnz .d
        cmp cx, 1
        ja .s
        push word 0
        inc cx
.s:     cmp cx, 1
        jne .c
        mov al, '.'
        call teken
.c:     pop ax
        add al, '0'
        call teken
        loop .s
        mov al, ' '
teken:  pusha
%ifdef COM
        mov dl, al
        mov ah, 2
        int 0x21
        cli
%else
        mov dx, 0x402
        out dx, al
%endif
        popa
        ret

%macro proef 4
        db %1
        dd %2
        dw %3, %4
%endmacro
tabel:  proef 'a', 1024, optel, 0x37F
        proef 'm', 1024, maal, 0x37F
        proef 'b', 1024, omenom, 0x37F
        proef 'A', 1024, optel4, 0x37F
        proef 'M', 1024, maal4, 0x37F
        proef 'k', 128, inprod, 0x07F
        proef 'g', 128, punt, 0x07F
        proef 'l', 1024, laadop, 0x07F
        proef 's', 1024, terug, 0x07F
        proef 'd', 128, deel, 0x37F
        proef 'e', 128, deel, 0x07F
        proef 'D', 128, deelmet, 0x07F
        proef 'w', 128, wortel, 0x07F
        proef 'i', 1024, heel, 0x37F
        proef 'f', 1024, rond, 0x37F
        proef 'c', 512, vergel, 0x37F
        proef 'x', 1024, wissel, 0x37F
        proef 'h', 1024, optelg, 0x37F
        proef 'n', 256, stuur, 0x37F
        db 0
sw24    dw 0x07F
sw64    dw 0x37F
        align 4
getallen: dd 0.96, 0.11, -0.25, 12.5, -0.08, 0.99, 0.13, -7.25, 0.26, -0.10, 0.96, 33.0, 101.5, -47.25, 18.75, 1.0
%ifndef COM
klaar:  db "KLAAR", 0
        times 0xFFF0 - ($ - $$) db 0
        jmp 0xF000:start
        times 0x10000 - ($ - $$) db 0
%endif
