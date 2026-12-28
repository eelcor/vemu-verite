; 16.16-vermenigvuldiging, f2i, schuiven, vergelijken, min/max
        .org 0x100
        lui  %130, #0x0001
        li   %140, #0x8000
        or   %130, %130, %140  ; 1.5
        lui  %131, #0x0002     ; 2.0
        mulsr16 %128, %130, %131   ; 3.0 = 0x30000
        lui  %132, #0x4030     ; float 2.75
        f2i  %129, %132, #4    ; floor(44.0) = 44
        lui  %133, #0xC020     ; float -2.5
        f2i  %134, %133, #0    ; floor(-2.5) = -3
        li   %135, #5
        slt  %136, %134, %135  ; -3 < 5 -> 1
        sltu %137, %134, %135  ; 0xFFFFFFFD < 5 unsigned -> 0
        max  %138, %134, %135  ; 5
        asr  %139, %134, #1    ; -2 (afronden naar -oneindig)
        halt #6
