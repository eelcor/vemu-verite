; demo.asm - x86-programma dat de Vérité een draaiende, belichte ring laat tekenen. Start meteen uit de ROM, zonder BIOS.
;
; De processor zoekt de kaart op de PCI-bus, laadt de microcode (microcode/tnl.s), rekent het model en de achtergrond uit en
; stuurt daarna per beeld alleen 23 woorden: aantallen, een matrix en een licht. De Vérité doet de rest: 512 hoekpunten
; draaien en belichten, en tot 1024 driehoeken tekenen.
;
; Bouwen, wat python3 tools/pc_demo.py ook doet:  yasm -f bin -o demo.rom demo.asm      met tnl.bin (big-endian) in de map
;   -DDROOG=n  zonder kaart: n beelden, met gewoon geheugen op de plek van de kaart; zo draait het in QEMU
;   -DBEELDEN=n  met kaart, maar stoppen na n beelden
; Geheugen: ROM op 0xF0000 (ook op 0xFFFF0000), werkgeheugen 0x8000-0xEFFF.

VENSTER equ 0xE0000000          ; hier komt het geheugen van de kaart, 16 MB
REGS    equ 0xE1000000          ; en hier de registers, 256 KB: FIFO op 0, de rest vanaf 0x20000
%ifdef DROOG
  %define BEELDEN DROOG
  VEN   equ 0x01000000
  REG   equ 0x02000000
%else
  VEN   equ VENSTER
  REG   equ REGS
%endif
R       equ REG + 0x20000
FIFOVRIJ equ R + 0x40           ; vrije plaatsen in de invoer-FIFO
MEMENDIAN equ R + 0x43
INTR    equ R + 0x44            ; bit 0 = beeldwissel; wissen door een 1 te schrijven
DEBUG   equ R + 0x48            ; 1 = SoftReset, 2 = HoldRISC, 4 = StepRISC
STATUS  equ R + 0x4A            ; bit 7 = Idle
STATEIX equ R + 0x60
STATEDATA equ R + 0x64
MODE    equ R + 0x72
FRAMEBASE equ R + 0x94          ; dit beeld is te zien vanaf de volgende beeldwissel

NU      equ 32                  ; stukken langs de ring
NV      equ 16                  ; en eromheen
PUNTEN  equ VEN + 0x10000       ; indeling van tnl.s
HOEKEN  equ VEN + 0x30000
UIT     equ 0x50000
ACHTER  equ VEN + 0x70000
KADERS  equ 0x100000
KADER   equ 320 * 240 * 2

        org 0xF0000
        bits 32
start:  mov  ax, 16
        mov  ds, ax
        mov  es, ax
        mov  ss, ax
        mov  esp, 0xF000
        cld
        fninit

; ---- de kaart zoeken en haar vensters een plaats geven
%ifndef DROOG
        mov  ebx, 0x80000000            ; bus 0, apparaat 0, register 0
.zoek:  mov  eax, ebx
        call pcilees
        cmp  eax, 0x20001163            ; Rendition Vérité V2x00
        je   .gevonden
        add  ebx, 0x800
        cmp  ebx, 0x80010000
        jb   .zoek
        jmp  stop
.gevonden:
        mov  ecx, VENSTER
        lea  eax, [ebx + 0x10]
        call pcischrijf
        mov  ecx, REGS
        lea  eax, [ebx + 0x18]
        call pcischrijf
        mov  ecx, 2                     ; luisteren naar geheugenadressen
        lea  eax, [ebx + 4]
        call pcischrijf
%endif

%ifdef WISSELTEST                       ; alleen voor pc/tb_pc.sv: twintig keer op een beeldwissel wachten, zonder de chip te gebruiken
        mov  ecx, 20
.toets: mov  [FRAMEBASE], ecx
        mov  byte [INTR], 1
.wacht: test byte [INTR], 1
        jz   .wacht
        loop .toets
        jmp  stop
%endif

; ---- de chip stilzetten en het geheugen vullen
        mov  byte [MODE], 0             ; uit de VGA-stand
        mov  byte [DEBUG], 3
        mov  ecx, 1000
.even:  loop .even
        mov  byte [DEBUG], 2

        mov  byte [MEMENDIAN], 1        ; de microcode is big-endian: bytes laten zoals ze staan
        mov  esi, microcode
        mov  edi, VEN + 0x100
        mov  ecx, (microeind - microcode) / 4
        rep  movsd
        mov  byte [MEMENDIAN], 0        ; vanaf hier hele woorden

        mov  edi, ACHTER                ; achtergrond: van donker- naar lichtblauw, twee pixels per keer
        xor  ebx, ebx
.regel: mov  eax, ebx
        shr  eax, 4                     ; groen, 0-14
        shl  eax, 5
        mov  edx, ebx
        shr  edx, 4
        add  eax, edx
        add  eax, 4                     ; blauw, 4-18
        mov  edx, eax
        shl  edx, 16
        or   eax, edx
        mov  ecx, 160
        rep  stosd
        inc  ebx
        cmp  ebx, 240
        jb   .regel

; ---- de ring: plaats, normaal en kleur per hoekpunt
        mov  edi, PUNTEN
        xor  esi, esi                   ; i, langs de ring
.i:     mov  [i], esi
        fild dword [i]
        fmul dword [stapu]
        fsincos
        fstp dword [cu]
        fstp dword [su]
        xor  ebx, ebx                   ; j, eromheen
.j:     mov  [j], ebx
        fild dword [j]
        fmul dword [stapv]
        fsincos
        fstp dword [cv]
        fstp dword [sv]
        fld  dword [cv]                 ; afstand tot het midden: 1 + straal * cos v
        fmul dword [straal]
        fadd dword [een]
        fld  st0
        fmul dword [cu]
        call vast                       ; x
        fmul dword [su]
        call vast                       ; y
        fld  dword [sv]
        fmul dword [straal]
        call vast                       ; z
        fld  dword [sv]
        call vast                       ; nz
        fld  dword [cv]
        fmul dword [cu]
        call vast                       ; nx
        fld  dword [cv]
        fmul dword [su]
        call vast                       ; ny
        mov  eax, esi                   ; acht banen, om en om licht en donker
        shr  eax, 2
        and  eax, 7
        mov  eax, [kleuren + eax * 4]
        test bl, 2
        jz   .licht
        shr  eax, 1
        and  eax, 0x7F7F7F
.licht: stosd
        xor  eax, eax
        stosd
        inc  ebx
        cmp  ebx, NV
        jb   .j
        inc  esi
        cmp  esi, NU
        jb   .i

; ---- twee driehoeken per vakje: (i,j) (i+1,j+1) (i+1,j) en (i,j) (i,j+1) (i+1,j+1), de voorkant naar buiten
        mov  edi, HOEKEN
        xor  esi, esi
.vi:    xor  ebx, ebx
.vj:
        lea  eax, [esi]
        lea  ecx, [ebx]
        call hoek
        lea  eax, [esi + 1]
        lea  ecx, [ebx + 1]
        call hoek
        lea  eax, [esi + 1]
        lea  ecx, [ebx]
        call hoek
        xor  eax, eax
        stosd
        lea  eax, [esi]
        lea  ecx, [ebx]
        call hoek
        lea  eax, [esi]
        lea  ecx, [ebx + 1]
        call hoek
        lea  eax, [esi + 1]
        lea  ecx, [ebx + 1]
        call hoek
        xor  eax, eax
        stosd
        inc  ebx
        cmp  ebx, NV
        jb   .vj
        inc  esi
        cmp  esi, NU
        jb   .vi

; ---- de chip laten beginnen op 0x100: een sprong in het decodeerregister zetten en stap voor stap uitvoeren
        mov  byte [STATEIX], 128
        mov  esi, sprong
        mov  ecx, 3
.stap:  lodsd
        mov  [STATEDATA], eax
        mov  byte [DEBUG], 2 + 4
        loop .stap
        mov  byte [DEBUG], 0            ; loslaten

; ---- elk beeld: matrix uitrekenen, 23 woorden sturen, wachten en laten zien
        xor  eax, eax
        mov  [beeld], eax
        mov  [telx], eax
        mov  [tely], eax
        mov  [ver], eax
        mov  [toets], eax
        mov  [rust], eax
        mov  al, 0x60                   ; het toetsenbord codes van set 1 laten geven, zoals een BIOS dat doet
        out  0x64, al
        mov  al, 0x40
        out  0x60, al
%ifdef TOETSTEST                        ; alleen voor de test: beginnen zodra er toetsen klaarstaan
.klaar: in   al, 0x64
        test al, 1
        jz   .klaar
%endif
lus:    fild dword [telx]              ; draaien om de x-as
        fmul dword [stapa]
        fsincos
        fstp dword [ca]
        fstp dword [sa]
        fild dword [tely]               ; en om de y-as
        fmul dword [stapb]
        fsincos
        fstp dword [cb]
        fstp dword [sb]

        mov  esi, [cb]                  ; m = |  cb     0   sb    |
        mov  [m + 0], esi               ;     |  sa*sb  ca -sa*cb |
        mov  dword [m + 4], 0           ;     | -ca*sb  sa  ca*cb |
        mov  esi, [sb]
        mov  [m + 8], esi
        fld  dword [sa]
        fmul dword [sb]
        fstp dword [m + 12]
        mov  esi, [ca]
        mov  [m + 16], esi
        fld  dword [sa]
        fmul dword [cb]
        fchs
        fstp dword [m + 20]
        fld  dword [ca]
        fmul dword [sb]
        fchs
        fstp dword [m + 24]
        mov  esi, [sa]
        mov  [m + 28], esi
        fld  dword [ca]
        fmul dword [cb]
        fstp dword [m + 32]

        mov  edi, woorden
        mov  eax, [beeld]               ; twee beelden om en om
        and  eax, 1
        imul eax, KADER
        add  eax, KADERS
        mov  [doel], eax
        stosd
        mov  eax, NU * NV
        stosd
        mov  eax, NU * NV * 2
        stosd
        xor  ebx, ebx                   ; rij 0 en 1 per kolom, maal de brandpuntsafstand
.kolom: fld  dword [m + ebx * 4]
        fmul dword [brand]
        call vast
        fld  dword [m + 12 + ebx * 4]
        fmul dword [brand]
        call vast
        inc  ebx
        cmp  ebx, 3
        jb   .kolom
        xor  eax, eax                   ; midden van het beeld
        stosd
        stosd
        fld  dword [m + 24]
        call vast
        fld  dword [m + 28]
        call vast
        fld  dword [m + 32]
        call vast
        fild dword [ver]                ; S en W: verder weg en terug
        fmul dword [stapz]
        fadd dword [afstand]
        call vast
        mov  esi, licht                 ; licht en glans terugdraaien naar de assen van het model
        call terug
        mov  esi, glans
        call terug
        mov  eax, 0x3852                ; omgevingslicht 0,22
        stosd
        mov  eax, 0xD99A                ; sterkte 0,85
        stosd

%ifndef DROOG
.vol:   movzx eax, byte [FIFOVRIJ]
        cmp  eax, 23
        jb   .vol
%endif
        mov  esi, woorden
        mov  edi, REG                   ; de FIFO beslaat 32 KB, dus dit kan met rep movsd
%ifdef DROOG
        imul eax, [beeld], 92           ; alle beelden achter elkaar bewaren
        add  edi, eax
%endif
        mov  ecx, 23
        rep  movsd
%ifndef DROOG
.leeg:  cmp  byte [FIFOVRIJ], 32        ; alles opgehaald?
        jne  .leeg
.bezig: test byte [STATUS], 0x80        ; en klaar?
        jz   .bezig
%endif
        mov  eax, [doel]
        mov  [FRAMEBASE], eax
%ifndef DROOG
        mov  byte [INTR], 1             ; wachten tot het vorige beeld niet meer getoond wordt
.wissel: test byte [INTR], 1
        jz   .wissel
%endif
        inc  dword [beeld]

; ---- toetsen: pijltjes draaien, S en W verder weg en dichterbij; na 8 seconden zonder toets draait hij vanzelf verder
.lees:  in   al, 0x64
        test al, 1
        jz   .op
        in   al, 0x60
        mov  ah, al                     ; bit 7 = losgelaten
        and  al, 0x7F
        mov  ecx, 6
.zoek:  cmp  al, [codes + ecx - 1]
        je   .deze
        dec  ecx
        jnz  .zoek
        jmp  .lees                      ; onbekend, of E0 voor een pijltje
.deze:  dec  ecx
        mov  edx, 1
        shl  edx, cl
        test ah, 0x80
        jnz  .los
        or   [toets], edx
        jmp  .lees
.los:   not  edx
        and  [toets], edx
        jmp  .lees
.op:    mov  eax, [toets]
        test eax, eax
        jz   .geen
        mov  dword [rust], 480
.geen:  cmp  dword [rust], 0
        jne  .hand
        inc  dword [telx]
        inc  dword [tely]
        jmp  .verder
.hand:  dec  dword [rust]
        test al, 1
        jz   .n1
        dec  dword [telx]
.n1:    test al, 2
        jz   .n2
        inc  dword [telx]
.n2:    test al, 4
        jz   .n3
        sub  dword [tely], 2
.n3:    test al, 8
        jz   .n4
        add  dword [tely], 2
.n4:    test al, 16
        jz   .n5
        cmp  dword [ver], 0             ; niet dichterbij dan het begin: dan past de ring niet meer in beeld
        je   .n5
        dec  dword [ver]
.n5:    test al, 32
        jz   .verder
        cmp  dword [ver], 120
        je   .verder
        inc  dword [ver]
.verder:
%ifdef BEELDEN
        cmp  dword [beeld], BEELDEN
        jb   lus
%else
        jmp  lus
%endif
stop:   cli
        hlt
        jmp  stop

; ---- hulpjes
vast:   fmul dword [f65536]             ; st0 als 16.16-getal naar [edi]
        fistp dword [getal]
        mov  eax, [getal]
        stosd
        ret

hoek:   and  eax, NU - 1                ; adres van het uitgerekende hoekpunt (eax, ecx)
        and  ecx, NV - 1
        imul eax, NV
        add  eax, ecx
        shl  eax, 5
        add  eax, UIT
        stosd
        ret

terug:  xor  ebx, ebx                   ; kolom ebx van m maal de richting op [esi]
.k:     fld  dword [m + ebx * 4]
        fmul dword [esi]
        fld  dword [m + 12 + ebx * 4]
        fmul dword [esi + 4]
        faddp st1, st0
        fld  dword [m + 24 + ebx * 4]
        fmul dword [esi + 8]
        faddp st1, st0
        call vast
        inc  ebx
        cmp  ebx, 3
        jb   .k
        ret

pcilees: mov dx, 0xCF8                  ; configuratieregister eax lezen
        out  dx, eax
        mov  dx, 0xCFC
        in   eax, dx
        ret
pcischrijf: mov dx, 0xCF8               ; ecx in configuratieregister eax
        out  dx, eax
        mov  dx, 0xCFC
        mov  eax, ecx
        out  dx, eax
        ret

; ---- gegevens
        align 4
een     dd 1.0
straal  dd 0.45
f65536  dd 65536.0
stapu   dd 0.19634954                   ; 2 pi / NU
stapv   dd 0.39269908                   ; 2 pi / NV
stapa   dd 0.0490873852                 ; 2 pi / 128 per beeld
stapb   dd 0.0245436926                 ; 2 pi / 256
brand   dd 18.125                       ; 290 / 16
afstand dd 4.0
stapz   dd 0.05
codes   db 0x48, 0x50, 0x4B, 0x4D, 0x11, 0x1F        ; omhoog, omlaag, links, rechts, W, S
        align 4
licht   dd -0.47352, -0.71027, -0.52087    ; lengte 1
glans   dd -0.27150, -0.40725, -0.87204    ; halverwege licht en kijker
kleuren dd 0xF04030, 0xF09030, 0xF0E040, 0x50D050, 0x40D0D0, 0x4070F0, 0x9050F0, 0xF050B0
sprong  dd 0x76960100, 0x6F000096, 0    ; li %150, #0x100; jmprl zero, (%150); nop
        align 8
gdt     dd 0, 0, 0xFFFF, 0xCF9A00, 0xFFFF, 0xCF9200      ; leeg, code en gegevens over 4 GB
gdtr    dw 23
        dd gdt
        align 4
microcode: incbin "tnl.bin"
microeind:

; ---- hier begint de processor, in 16 bits
        times 0xFF00 - ($ - $$) db 0
        bits 16
echt:   cli
        o32 lgdt [cs:gdtr - 0xF0000]
        mov  eax, cr0
        and  eax, 0x9FFFFFFF            ; caches aan
        or   al, 1
        mov  cr0, eax
        jmp  dword 8:start
        times 0xFFF0 - ($ - $$) db 0
        jmp  0xF000:echt - 0xF0000
        times 0x10000 - ($ - $$) db 0

        absolute 0x8000                 ; werkgeheugen
i       resd 1
j       resd 1
cu      resd 1
su      resd 1
cv      resd 1
sv      resd 1
ca      resd 1
sa      resd 1
cb      resd 1
sb      resd 1
getal   resd 1
beeld   resd 1
telx    resd 1                          ; stand om de x-as en de y-as, in stappen
tely    resd 1
ver     resd 1
toets   resd 1                          ; bit per ingedrukte toets, volgorde van codes
rust    resd 1                          ; zoveel beelden nog niet vanzelf draaien
doel    resd 1
m       resd 9
woorden resd 23
