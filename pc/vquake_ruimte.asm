; vquake_ruimte.asm - snellere vorm van de routine in vQuake 1.06 (Speedy3D) die ruimte in de opdrachtbuffer reserveert. Zie tools/vquake_snel.py.
; De oude (op 6A800) doet er 38 opdrachten over en zet tussenstanden op de stapel; vQuake roept hem miljoenen keren per demo aan. De gewone weg gaat hier in 17.
; Past het niet, of moet de buffer op bladzijden van 4 KB letten, dan gaat het verder in de oude routine, die alles opnieuw nakijkt.
; Plaats: de melding over te weinig geheugen, die alleen onder 1,5 MB vrij verschijnt (en dan nu leeg is).
; Aanroep: wijzer naar de buffer (dubbel), aantal woorden. Terug in eax: het begin van de ruimte. ecx en edx zijn vrij, net als bij de oude.
; Buffer: 8 soort, 10h plek, 14h einde, 18h fysiek adres, 1Ch woorden sinds de vorige opdracht.
        bits 32
        cpu 586
        org 0x65918                             ; yasm wil een veelvoud van 4: de eerste byte knipt vquake_snel.py eraf
OUD     equ 0x6A800
        db 0x90
        db 0                                    ; op 65919: de melding is nu leeg
ruimte: mov eax, [esp + 4]
        push ebx
        mov ebx, [eax]
        mov edx, [esp + 12]
        mov eax, [ebx + 0x10]
        mov ecx, [ebx + 8]
        cmp dword [ecx + 0x10], 1
        lea ecx, [eax + edx * 4]
        jne .oud
        cmp ecx, [ebx + 0x14]
        ja .oud
        mov [ebx + 0x10], ecx
        add [ebx + 0x1C], edx
        shl edx, 2
        add [ebx + 0x18], edx
        pop ebx
        ret
.oud:   pop ebx                                 ; het begin van de oude routine, waar nu de sprong hierheen staat
        sub esp, 12
        push ebp
        push edi
        jmp OUD + 5
        times 131 - ($ - $$) db 0
