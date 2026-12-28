; vquake_fifo.asm - snellere FIFO-routine voor vQuake 1.06, op de plaats van een melding die met -nodma nooit verschijnt. Zie tools/vquake_snel.py.
; De oude routine stuurt elk woord met `rep outsd` naar een I/O-poort: 36,7 klokken per woord op onze pc. De FIFO ligt ook in het geheugen
; ([S] tabel 5.1, venster van 256 KB): dat kost er zo'n 5 (pc/kosten.asm). De eerste keer zoekt hij het venster op in de PCI-configuratie:
; van de kaart op bus 0 waarvan de I/O-poorten kloppen.
; Aanroep als de oude: poort, afstand van de poort tot FIFOInFree, bron, aantal woorden. Poortbits 3:2 zijn de bytevolgorde; in het geheugen is dat 16:15.
        bits 32
        cpu 586
        org 0x65998                             ; yasm wil een veelvoud van 4: de eerste drie bytes knipt vquake_snel.py eraf
KAART   equ 0x67B9C                             ; van vQuake: (fysiek adres, lengte) -> wijzer, of 0
        times 3 db 0x90
        db 0                                    ; op 6599B: de melding is nu leeg
begin:  push ebx
        push esi
        push edi
        mov ebx, [plek]
        test ebx, ebx
        jnz .weet
        mov ecx, 0x80000014                     ; apparaat 0, venster met de poorten
.zoek:  call .lees
        dec eax                                 ; bit 0 = I/O
        xor eax, [esp + 16]
        and eax, 0xFFFFFF00
        jz .kaart
        add ecx, 0x800
        jmp .zoek
.lees:  mov eax, ecx
        mov edx, 0xCF8
        out dx, eax
        mov dl, 0xFC
        in eax, dx
        ret
.kaart: add ecx, 4                              ; het venster met de registers
        call .lees
        and al, 0xF0
        push dword 0x40000
        push eax
        call KAART
        add esp, 8
        test eax, eax
        jz .weet                                ; mislukt: dan stopt vQuake hier met een paginafout, dat valt op
        mov [plek], eax
        mov ebx, eax
.weet:  mov edx, [esp + 16]
        and edx, 12
        shl edx, 13
        add edx, ebx                            ; hier de woorden heen
        mov esi, [esp + 24]
        mov edi, [esp + 28]
        test edi, edi
        jz .uit
.vraag: movzx ecx, byte [ebx + 0x20040]         ; FIFOInFree; lezen wacht op alles wat ervoor geschreven is
        test ecx, ecx
        jz .vraag
        cmp ecx, edi
        jbe .past
        mov ecx, edi
.past:  sub edi, ecx
.woord: mov eax, [esi]
        add esi, 4
        mov [edx], eax
        dec ecx
        jnz .woord
        test edi, edi
        jnz .vraag
.uit:   pop edi
        pop esi
        pop ebx
        ret
plek:   dd 0
        times 205 - ($ - $$) db 0
