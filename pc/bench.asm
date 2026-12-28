; bench.asm - processorbenchmark voor DOS. Vertalen: yasm -f bin -o BENCH.COM pc/bench.asm
; Elke proef draait een vast aantal rondes en wordt met teller 0 van de PIT gemeten (1,193182 MHz), dus los van de klok van de processor.
; Uitkomst is steeds hoeveel er in een seconde ging. Interrupts blijven aan: zo meet hij wat een DOS-programma ook echt krijgt.
; BENCH K meet elke proef maar 17 ms, voor de simulatie. Teller 0 gaat zolang in stand 2 (telt per tik af) en na afloop terug naar stand 3.
; Een 386 is nodig; de proef met kommagetallen draait alleen als er een rekeneenheid is, de kloksnelheid alleen met RDTSC (CPUID bit 4).
cpu pentium
bits 16
org 100h
N_ZEEF equ 8190

begin:  cld
        mov al, [82h]                       ; eerste teken van de opdrachtregel
        and al, 0DFh
        cmp al, 'K'
        jne .lang
        mov dword [duur], 20000
.lang:  mov ax, cs
        add ax, 1000h
        mov [basis], ax
        mov al, 34h
        call zet_pit
        call nu
        mov [vorig], eax
        mov dx, kop
        call druk
        ; ---- processor: bestaat CPUID?
        pushfd
        pop eax
        mov ebx, eax
        xor eax, 200000h
        push eax
        popfd
        pushfd
        pop eax
        xor eax, ebx
        test eax, 200000h
        jz .geen
        mov dx, t_cpu
        call druk
        xor eax, eax
        cpuid
        mov [naam], ebx
        mov [naam+4], edx
        mov [naam+8], ecx
        mov dx, naam
        call druk
        mov eax, 1
        cpuid
        mov [kenmerk], edx
        mov byte [heeft_id], 1
        push eax
        mov dx, t_fam
        call druk
        pop eax
        push eax
        shr eax, 8
        and eax, 15
        call getal
        mov dl, '.'
        call teken
        pop eax
        shr eax, 4
        and eax, 15
        call getal
        call regel
.geen:  mov si, proeven
.proef: mov dx, [si]
        or dx, dx
        jz klaar
        test byte [si+8], 1                 ; heeft kommagetallen nodig
        jz .rtsc
        mov word [fpu], 5A5Ah
        fninit
        fnstsw [fpu]
        cmp word [fpu], 0
        jne .volgende
.rtsc:  test byte [si+8], 2                 ; heeft RDTSC nodig
        jz .doe
        test byte [heeft_id], 1
        jz .volgende
        test byte [kenmerk], 10h
        jz .volgende
.doe:   call druk
        push si
        call [si+2]                         ; een keer om de caches te vullen
        pop si
.opnieuw:
        mov dword [rondes], 0
        call nu
        mov [t0], eax
.keer:  push si
        call [si+2]
        pop si
        inc dword [rondes]
        call nu
        sub eax, [t0]
        js .opnieuw                         ; een tik te vroeg geteld aan het begin: deze meting telt niet
        cmp eax, [duur]
        jb .keer
        mov [tijd], eax
        mov eax, [extra]                    ; RDTSC: gemeten slagen, anders rondes maal het aantal per ronde
        test byte [si+8], 2
        jnz .deel
        mov eax, [rondes]
.deel:  mov ebx, [si+4]                     ; per ronde
        mul ebx
        mov ebx, 1193182                    ; (rondes * per ronde) * 1193182 / tijd, in 96 bits
        push edx
        mul ebx
        mov ecx, edx
        mov edi, eax
        pop eax
        mul ebx
        add eax, ecx
        adc edx, 0
        div dword [tijd]
        mov eax, edi
        div dword [tijd]
        mov ebx, [si+9]                     ; en delen voor de eenheid
        xor edx, edx
        div ebx
        cmp byte [si+15], 0                 ; met een cijfer achter de komma?
        je .heel
        xor edx, edx
        mov ebx, 10
        div ebx
        push dx
        call getal
        mov dl, ','
        call teken
        pop dx
        add dl, '0'
        call teken
        jmp .eenheid
.heel:  call getal
.eenheid:
        mov dx, [si+13]
        call druk
.volgende:
        add si, 16
        jmp .proef
klaar:  mov al, 36h
        call zet_pit
        mov dx, slot
        cmp byte [mis], 0
        je .goed
        mov dx, slot_mis
.goed:  call druk
        mov ax, 4C00h
        int 21h

; ------------------------------------------------------------ tijd in tikken van de PIT: 65536 * tikken van de BIOS + de stand van teller 0
zet_pit:
        cli
        out 43h, al
        xor al, al
        out 40h, al
        out 40h, al
        sti
        ret
nu:     push es
        push bx
        push cx
        xor ax, ax
        mov es, ax
        cli
        xor al, al                          ; stand vasthouden
        out 43h, al
        in al, 40h
        mov cl, al
        in al, 40h
        mov ch, al
        mov ebx, [es:46Ch]
        sti
        neg cx                              ; hij telt af
        movzx eax, cx
        shl ebx, 16
        add eax, ebx
        mov ebx, eax                        ; loopt hij terug, dan is de teller rond maar de tik nog niet geteld
        sub ebx, [vorig]
        cmp ebx, -32768
        jge .vooruit
        add eax, 10000h
.vooruit:
        mov [vorig], eax
        pop cx
        pop bx
        pop es
        ret

; ------------------------------------------------------------ proeven
; 1000 keer 10 gewone instructies: optellen, schuiven, vergelijken, laden, opslaan en een sprong
p_heel: mov cx, 1000
        mov bx, buf
.l:     mov eax, [bx]
        add eax, ecx
        mov edx, eax
        shr edx, 3
        xor eax, edx
        mov [bx], eax
        lea edi, [eax+edx*4]
        and edi, 0FFFh
        dec cx
        jnz .l
        ret
; 1000 vermenigvuldigingen die op elkaar wachten
p_maal: mov cx, 250
        mov eax, 12345
        mov ebx, 69069
.l:     imul eax, ebx
        imul eax, ebx
        imul eax, ebx
        imul eax, ebx
        dec cx
        jnz .l
        ret
p_deel: mov cx, 250
        mov ebx, 1237
.l:     mov eax, 987654321
        xor edx, edx
        div ebx
        dec cx
        jnz .l
        ret
; sprongen die van toeval afhangen
p_spr:  mov cx, 1000
        mov eax, 0ACE1h
        xor dx, dx
.l:     shr eax, 1
        jnc .nee
        xor eax, 0B400h
        inc dx
.nee:   dec cx
        jnz .l
        ret
; zeef van Eratosthenes tot 16384, zoals in het blad Byte
p_zeef: push es
        push ds
        pop es
        mov di, buf
        mov cx, (N_ZEEF+2)/2
        mov ax, 0101h
        rep stosw
        xor bx, bx
        xor bp, bp
.l:     cmp byte [buf+bx], 0
        je .n
        lea dx, [bx+3]
        add dx, bx                          ; priemgetal = 2i + 3
        inc bp
        mov di, bx
.s:     add di, dx
        cmp di, N_ZEEF
        ja .n
        mov byte [buf+di], 0
        jmp .s
.n:     inc bx
        cmp bx, N_ZEEF
        jbe .l
        pop es
        cmp bp, 1899                        ; zoveel horen het er te zijn
        je .goed
        mov byte [mis], 1
.goed:  ret
; 32 KB verplaatsen, binnen de cache en ver erbuiten
p_kop:  mov ax, ds
        jmp kopie
kopie:  push es
        mov es, ax
        mov bx, 8
.l:     mov si, buf
        mov di, buf+4096
        mov cx, 1024
        rep movsd
        dec bx
        jnz .l
        pop es
        ret
p_ram:  push es                             ; 64 KB achter elkaar over 256 KB heen, telkens een ander stuk
        push ds
        add byte [blok], 10h
        and byte [blok], 30h
        mov ah, [blok]
        xor al, al
        mov bx, ax
        xor bh, 20h                         ; de bron ligt er 128 KB vandaan
        add ax, [basis]
        add bx, [basis]
        mov es, ax
        mov ds, bx
        xor si, si
        xor di, di
        mov cx, 16384
        rep movsd
        pop ds
        pop es
        ret
; kommagetallen: 1000 keer maal en plus
p_fpu:  fninit
        fld qword [f_a]
        fld1
        mov cx, 500
.l:     fmul st0, st1
        fadd qword [f_b]
        fmul st0, st1
        fadd qword [f_b]
        dec cx
        jnz .l
        fstp st0
        fstp st0
        ret
; schrijven naar het VGA-geheugen: 32 KB met 32 bits tegelijk, in het deel van B8000 dat niet te zien is
p_vga:  push es
        mov ax, 0B900h
        mov es, ax
        xor di, di
        mov eax, 07200720h
        mov cx, 4096
        rep stosd
        pop es
        ret
; kloksnelheid: hoe ver loopt RDTSC tussen het begin en het einde van de meting
p_mhz:  rdtsc
        cmp dword [rondes], 0
        jne .na
        mov [tsc], eax
.na:    sub eax, [tsc]
        mov [extra], eax
        ret

; ------------------------------------------------------------ afdrukken
druk:   push ax
        mov ah, 9
        int 21h
        pop ax
        ret
teken:  push ax
        mov ah, 2
        int 21h
        pop ax
        ret
regel:  mov dx, crlf
        jmp druk
getal:  pushad                              ; eax decimaal
        mov ebx, 10
        xor cx, cx
.l:     xor edx, edx
        div ebx
        push dx
        inc cx
        or eax, eax
        jnz .l
.p:     pop dx
        add dl, '0'
        call teken
        loop .p
        popad
        ret

kop     db 'BENCH voor de DOS-pc op de 1768', 13, 10, 13, 10, '$'
t_cpu   db 'Processor             $'
naam    times 12 db 0
        db '$'
t_fam   db ', type $'
crlf    db 13, 10, '$'
slot    db 13, 10, 'Klaar.', 13, 10, '$'
slot_mis db 13, 10, 'FOUT: de zeef vindt niet 1899 priemgetallen.', 13, 10, '$'
; tekst, routine, per ronde (32 bits), vlaggen (1 = FPU, 2 = RDTSC), deler (32 bits), eenheid, cijfer achter de komma
%macro proef 7
        dw %1, %2
        dd %3
        db %4
        dd %5
        dw %6
        db %7
%endmacro
proeven:
        proef n1, p_mhz, 1, 2, 100000, e_mhz, 1
        proef n2, p_heel, 10003, 0, 100000, e_mips, 1
        proef n3, p_maal, 1000, 0, 100000, e_mips, 1
        proef n4, p_deel, 250, 0, 1000, e_k, 0
        proef n5, p_spr, 1000, 0, 1000, e_k, 0
        proef n6, p_zeef, 1, 0, 1, e_s, 0
        proef n7, p_kop, 32, 0, 1, e_kb, 0
        proef n8, p_ram, 64, 0, 1, e_kb, 0
        proef n9, p_vga, 16, 0, 1, e_kb, 0
        proef n10, p_fpu, 2000, 1, 100000, e_fl, 1
        dw 0
n1      db 'Kloksnelheid          $'
n2      db 'Gewone instructies    $'
n3      db 'Vermenigvuldigen      $'
n4      db 'Delen                 $'
n5      db 'Sprongen (toeval)     $'
n6      db 'Zeef (Byte, 8190)     $'
n7      db 'Kopieren in de cache  $'
n8      db 'Kopieren in geheugen  $'
n9      db 'Schrijven naar VGA    $'
n10     db 'Kommagetallen         $'
e_mhz   db ' MHz', 13, 10, '$'
e_mips  db ' miljoen/s', 13, 10, '$'
e_k     db ' duizend/s', 13, 10, '$'
e_s     db ' keer/s', 13, 10, '$'
e_kb    db ' KB/s', 13, 10, '$'
e_fl    db ' miljoen/s', 13, 10, '$'
align 8
f_a     dq 0.999
f_b     dq 0.25
kenmerk dd 0
extra   dd 0
rondes  dd 0
t0      dd 0
tijd    dd 0
vorig   dd 0
tsc     dd 0
fpu     dw 0
blok    db 0
basis   dw 0
duur    dd 1193182                          ; een seconde per proef
mis     db 0
heeft_id db 0
align 16                                    ; de buffer ligt ver van het programma, anders kost elke schrijfactie de code in de cache
buf     equ 2000h
