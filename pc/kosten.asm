; kosten.asm - wat kost het de processor om met de Vérité en het geheugen te praten? Uitkomst: klokken van de processor per stuk, in tienden.
; DOS: yasm -f bin -dCOM -o KOSTEN.COM pc/kosten.asm      ROM voor de simulatie van pc/bouw_dos.sh (-GVRT=1): yasm -f bin -o kosten.bin pc/kosten.asm, met +bios= en +stop
; Volgorde: O rep outsd naar een kaartpoort, zoals vQuake de FIFO vult; o losse out; M schrijven in het geheugenvenster van de registers;
; V rep movsd naar het kaartgeheugen; i in al van FIFOInFree; m lezen uit dat venster; een ketting van ladingen door 8 KB (1), 128 KB (2) en 1 MB (3);
; F: vrije plaatsen in de FIFO na 20 woorden naar hetzelfde adres, hoort 12.0 te zijn (niets samengevoegd).
; O en o schrijven steeds 0 naar CF8: zelfde weg als de FIFO, maar zonder gevolgen. Als DOS-programma alleen zonder geheugenbeheerder (EMM386) en met de Vérité aan.
        bits 16
        cpu 586
KAART   equ 0xE0000000                          ; kaartgeheugen
REG     equ 0xE1020000                          ; registers in het geheugen, zoals pc/vrtbios.asm ze neerzet
%ifdef COM
        org 0x100
VAK     equ 0x800000                            ; 1 MB boven DOS
%else
        org 0
VAK     equ 0x200000
%endif
BUF     equ 0x7000                              ; 16 KB nullen, in segment 0 (ROM) of in ons eigen segment
start:  cli
        cld
%ifdef COM
        push cs
        pop ds
        xor eax, eax
        mov ax, cs
        shl eax, 4
        add [gdtr + 2], eax
        lgdt [gdtr]
%else
        xor ax, ax
        mov ss, ax
        mov sp, 0x6000
        mov ds, ax
        lgdt [cs:gdtr]
%endif
        mov eax, cr0                            ; fs krijgt een grens van 4 GB
        and eax, 0x9FFFFFFF
        mov ebx, eax
        or al, 1
        mov cr0, eax
        jmp $ + 2
        mov cx, 8
        mov fs, cx
        mov cr0, ebx
        jmp $ + 2
        xor cx, cx
        mov fs, cx
%ifndef COM
        mov si, pci                             ; geen BIOS: zelf de vensters neerzetten
        mov cx, 4
.p:     mov eax, [cs:si]
        mov dx, 0xCF8
        out dx, eax
        mov eax, [cs:si + 4]
        mov dl, 0xFC
        out dx, eax
        add si, 8
        loop .p
%endif
        push ds
        pop es
        mov di, BUF
        xor eax, eax
        mov cx, 4096
        rep stosd

        mov si, tabel
.t:     cs lodsb                                ; letter, aantal, routine, begin van de ketting en lengte
        test al, al
        jz .af
        call teken
        cs lodsd
        mov [BUF - 12], eax
        cs lodsw
        mov bp, ax
        cs lodsd
        mov [BUF - 16], eax                     ; lengte van de ketting in regels, 0 = geen
        push si
        call ketting
        mov cx, 4                               ; de laatste van vier keer telt: caches warm
.r:     push cx
        push bp
        xor eax, eax
        cpuid
        rdtsc
        mov [BUF - 4], eax
        call bp
        xor eax, eax
        cpuid
        rdtsc
        sub eax, [BUF - 4]
        mov [BUF - 8], eax
        pop bp
        pop cx
        loop .r
        mov eax, [BUF - 8]                      ; tienden per stuk
        mov edx, 10
        mul edx
        div dword [BUF - 12]
        call getal
        pop si
        jmp .t
.af:    mov ebx, REG
        mov byte [fs:ebx + 0x48], 3               ; SoftReset en HoldRISC: lege FIFO die niemand leest
        mov byte [fs:ebx + 0x48], 2
        mov eax, [fs:ebx + 0x48]
        mov cx, 5
.f:
%rep 4
        mov [fs:ebx - 0x20000], ecx
%endrep
        loop .f
        mov al, 'F'                             ; 20 woorden naar een adres: er horen er 12 vrij te blijven
        call teken
        movzx eax, byte [fs:ebx + 0x40]
        imul eax, eax, 10
        call getal
        mov ebx, REG
        mov byte [fs:ebx + 0x48], 3
        mov byte [fs:ebx + 0x48], 2
        mov dx, 0xCF8
        xor eax, eax
        out dx, eax
%ifdef COM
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

; elke regel van 32 bytes wijst naar regel (i * 1229 + 7) mod n: elke regel een keer, niet te voorspellen
ketting: mov ecx, [BUF - 16]
        jecxz .uit
        xor ebx, ebx
.k:     imul eax, ebx, 1229
        add eax, 7
        mov edx, [BUF - 16]
        dec edx
        and eax, edx
        shl eax, 5
        add eax, VAK
        mov edx, ebx
        shl edx, 5
        mov [fs:VAK + edx], eax
        inc ebx
        cmp ebx, [BUF - 16]
        jb .k
.uit:   ret

rep_out: mov si, BUF
        mov dx, 0xCF8
        mov cx, 4096
        rep outsd
        ret
los_out: mov dx, 0xCF8
        xor eax, eax
        mov cx, 512
.l:
%rep 8
        out dx, eax
%endrep
        dec cx
        jnz .l
        ret
mm_uit: xor eax, eax
        mov ebx, REG + 0x70                     ; Scratch
        mov ecx, [fs:ebx]
        mov eax, ecx
        mov cx, 512
.l:
%rep 8
        mov [fs:ebx], eax
%endrep
        dec cx
        jnz .l
        mov eax, [fs:ebx]                       ; wachten tot alles weg is
        ret
mm_rep: push es                                 ; es krijgt ook een grens van 4 GB
        mov eax, cr0
        mov ebx, eax
        or al, 1
        mov cr0, eax
        mov cx, 8
        mov es, cx
        mov cr0, ebx
        xor cx, cx
        mov es, cx
        mov esi, BUF
        mov edi, KAART + 0x700000
        mov ecx, 4096
        a32 rep movsd
        mov eax, [es:edi - 4]
        pop es
        ret
vrij_in: mov dx, 0xD040
        mov cx, 128
.l:
%rep 8
        in al, dx
%endrep
        dec cx
        jnz .l
        ret
mm_in:  mov ebx, REG + 0x44
        mov cx, 128
.l:
%rep 8
        mov eax, [fs:ebx]
%endrep
        dec cx
        jnz .l
        ret
loop_k: mov ebx, VAK
        mov cx, 1024
.l:
%rep 8
        mov ebx, [fs:ebx]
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
        dw %3
        dd %4
%endmacro
tabel:  proef 'O', 4096, rep_out, 0
        proef 'o', 4096, los_out, 0
        proef 'M', 4096, mm_uit, 0
        proef 'V', 4096, mm_rep, 0
        proef 'i', 1024, vrij_in, 0
        proef 'm', 1024, mm_in, 0
        proef '1', 8192, loop_k, 256
        proef '2', 8192, loop_k, 4096
        proef '3', 8192, loop_k, 32768
        db 0
        align 4
gdt:    dq 0, 0x008F93000000FFFF
gdtr:   dw 15
%ifdef COM
        dd gdt
%else
        dd 0xF0000 + gdt
pci:    dd 0x80004810, 0xE0000000, 0x80004814, 0x0000D000, 0x80004818, REG - 0x20000, 0x80004804, 3
klaar:  db "KLAAR", 0
        times 0xFFF0 - ($ - $$) db 0
        jmp 0xF000:start
        times 0x10000 - ($ - $$) db 0
%endif
