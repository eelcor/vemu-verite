; snellijn.s - snellere binnenlus voor gladde lijnen (opdracht 20 en polylijnen) in de OpenGL-microcode. Eigen code.
;
; Een gladde lijn zet per stap twee buurpixels, met alfa (255-f)*A en f*A; f = de breuk van de positie. De originele
; lus start daarvoor twee keer tri met één pixel. Deze lus start één tri van twee pixels en laat alfa itereren
; (drawctl b9) met dA/dx = f*A - (255-f)*A. Beide pixels krijgen zo exact dezelfde waarde als eerst.
; Het rekenwerk zonder schaduwregisters staat vlak na tri: dat loopt door terwijl de driehoeksengine tekent.
;
; Bij binnenkomst: s0[0]/s0[1] = positie van de eerste stap (hoofdrichting in s0[1]), %176/%177 = stap per rij,
; %178 dZ, %180 dR, %182/%183 dG/dB, %184 = A, %185 dmist, %188/%189 dU/dV, %202 = aantal stappen (geheel getal > 0).
; Na de lus tekent de originele code het eindpunt en zet daarbij alle kleuren opnieuw; alleen s0[0]/s0[1] telt nog.
; Vrije hulpregisters: %187, %218, %219, %240, %241.
        .org 0x84B4             ; begin van de originele binnenlus XYZ
        rjmp FL_XYZ
        li   drawctl, #0x020B   ; schaduw aan, alfa itereert
        .org 0x86EC             ; begin van de originele binnenlus KXYZ
        rjmp FL_KXYZ
        li   drawctl, #0x020B   ; schaduw aan, alfa itereert
        .org 0x8CDC             ; begin van de originele binnenlus KaXYZ
        rjmp FL_KaXYZ
        li   drawctl, #0x020B   ; schaduw aan, alfa itereert
        .org 0x94E0             ; begin van de originele binnenlus KFXYZ
        rjmp FL_KFXYZ
        li   drawctl, #0x020B   ; schaduw aan, alfa itereert
        .org 0x9CF0             ; begin van de originele binnenlus KaFXYZ
        rjmp FL_KaFXYZ
        li   drawctl, #0x020B   ; schaduw aan, alfa itereert
        .org 0xA51C             ; begin van de originele binnenlus KaFXYZUVQ
        rjmp FL_KaFXYZUVQ
        li   drawctl, #0x020B   ; schaduw aan, alfa itereert

        .org 0x12280            ; ongebruikte ruimte achteraan het codeblok
FL_XYZ:
        add  %218, bit17, zero  ; (2, 0): breedte van het blokje
        add  %219, zero, zero
        subv s0[0], s0[0], %176 ; een stap terug: de lus telt eerst op
        sub  %130, %130, %178
FL_XYZ_Lus:
        addv s0[0], s0[0], %176
        sl   %240, s0[0], #8
        and  %240, %240, b1msk  ; f
        sub  %202, %202, if1_0
        sub  %133, b1msk, %240  ; alfa eerste pixel
        add  %130, %130, %178
        sub  %149, %240, %133   ; dA/dx
        at   %128, s0[0], zero
        add  %129, s0[1], zero
        addv %144, %128, %218
        add  %161, %129, if0_5
        bgz  %202, FL_XYZ_Lus
        tri  zero, zero, zero
        rjmp 0x84F8
        addv s0[0], s0[0], %176

FL_KXYZ:
        add  %218, bit17, zero  ; (2, 0): breedte van het blokje
        add  %219, zero, zero
        subv s0[0], s0[0], %176 ; een stap terug: de lus telt eerst op
        sub  %130, %130, %178
        sub  %132, %132, %180
        subv %134, %134, %182
FL_KXYZ_Lus:
        addv s0[0], s0[0], %176
        sl   %240, s0[0], #8
        and  %240, %240, b1msk  ; f
        sub  %202, %202, if1_0
        sub  %133, b1msk, %240  ; alfa eerste pixel
        add  %130, %130, %178
        add  %132, %132, %180
        sub  %149, %240, %133   ; dA/dx
        at   %128, s0[0], zero
        add  %129, s0[1], zero
        addv %144, %128, %218
        add  %161, %129, if0_5
        bgz  %202, FL_KXYZ_Lus
        tri  %134, %134, %182   ; telt eerst dG/dB op
        rjmp 0x8738
        addv s0[0], s0[0], %176

FL_KaXYZ:
        add  %218, bit17, zero  ; (2, 0): breedte van het blokje
        add  %219, zero, zero
        subv s0[0], s0[0], %176 ; een stap terug: de lus telt eerst op
        sub  %130, %130, %178
        sub  %132, %132, %180
        subv %134, %134, %182
FL_KaXYZ_Lus:
        addv s0[0], s0[0], %176
        sl   %240, s0[0], #8
        and  %240, %240, b1msk  ; f
        sub  %187, b1msk, %240
        mulsr24 %241, %240, %184 ; alfa tweede pixel
        sub  %202, %202, if1_0
        mulsr24 %133, %187, %184 ; alfa eerste pixel
        add  %130, %130, %178
        add  %132, %132, %180
        sub  %149, %241, %133   ; dA/dx
        at   %128, s0[0], zero
        add  %129, s0[1], zero
        addv %144, %128, %218
        add  %161, %129, if0_5
        bgz  %202, FL_KaXYZ_Lus
        tri  %134, %134, %182   ; telt eerst dG/dB op
        rjmp 0x8D2C
        addv s0[0], s0[0], %176

FL_KFXYZ:
        add  %218, bit17, zero  ; (2, 0): breedte van het blokje
        add  %219, zero, zero
        subv s0[0], s0[0], %176 ; een stap terug: de lus telt eerst op
        sub  %130, %130, %178
        sub  %137, %137, %185
        sub  %132, %132, %180
        subv %134, %134, %182
FL_KFXYZ_Lus:
        addv s0[0], s0[0], %176
        sl   %240, s0[0], #8
        and  %240, %240, b1msk  ; f
        sub  %202, %202, if1_0
        sub  %133, b1msk, %240  ; alfa eerste pixel
        add  %130, %130, %178
        add  %137, %137, %185
        add  %132, %132, %180
        sub  %149, %240, %133   ; dA/dx
        at   %128, s0[0], zero
        add  %129, s0[1], zero
        addv %144, %128, %218
        add  %161, %129, if0_5
        bgz  %202, FL_KFXYZ_Lus
        tri  %134, %134, %182   ; telt eerst dG/dB op
        rjmp 0x9530
        addv s0[0], s0[0], %176

FL_KaFXYZ:
        add  %218, bit17, zero  ; (2, 0): breedte van het blokje
        add  %219, zero, zero
        subv s0[0], s0[0], %176 ; een stap terug: de lus telt eerst op
        sub  %130, %130, %178
        sub  %137, %137, %185
        sub  %132, %132, %180
        subv %134, %134, %182
FL_KaFXYZ_Lus:
        addv s0[0], s0[0], %176
        sl   %240, s0[0], #8
        and  %240, %240, b1msk  ; f
        sub  %187, b1msk, %240
        mulsr24 %241, %240, %184 ; alfa tweede pixel
        sub  %202, %202, if1_0
        mulsr24 %133, %187, %184 ; alfa eerste pixel
        add  %130, %130, %178
        add  %137, %137, %185
        add  %132, %132, %180
        sub  %149, %241, %133   ; dA/dx
        at   %128, s0[0], zero
        add  %129, s0[1], zero
        addv %144, %128, %218
        add  %161, %129, if0_5
        bgz  %202, FL_KaFXYZ_Lus
        tri  %134, %134, %182   ; telt eerst dG/dB op
        rjmp 0x9D44
        addv s0[0], s0[0], %176

FL_KaFXYZUVQ:
        add  %218, bit17, zero  ; (2, 0): breedte van het blokje
        add  %219, zero, zero
        subv s0[0], s0[0], %176 ; een stap terug: de lus telt eerst op
        subv %130, %130, %178
        subv %140, %140, %188
        sub  %137, %137, %185
        sub  %132, %132, %180
        subv %134, %134, %182
FL_KaFXYZUVQ_Lus:
        addv s0[0], s0[0], %176
        sl   %240, s0[0], #8
        and  %240, %240, b1msk  ; f
        sub  %187, b1msk, %240
        mulsr24 %241, %240, %184 ; alfa tweede pixel
        sub  %202, %202, if1_0
        mulsr24 %133, %187, %184 ; alfa eerste pixel
        addv %130, %130, %178
        addv %140, %140, %188
        add  %137, %137, %185
        add  %132, %132, %180
        sub  %149, %241, %133   ; dA/dx
        at   %128, s0[0], zero
        add  %129, s0[1], zero
        addv %144, %128, %218
        add  %161, %129, if0_5
        bgz  %202, FL_KaFXYZUVQ_Lus
        tri  %134, %134, %182   ; telt eerst dG/dB op
        rjmp 0xA574
        addv s0[0], s0[0], %176

