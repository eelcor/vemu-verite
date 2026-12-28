; driehoek-parameters zetten en 'tri' uitvoeren
        .org 0x100
        li   drawctl, #0x000B  ; schaduwregisters aan (geen iteratie); moet vóór de parameters [S] 2.10
        lui  a0, #10           ; XTop = 10.0
        lui  a1, #5            ; YTop = 5.0
        lui  a16, #40          ; XMid
        lui  a17, #30          ; YMid
        lui  q1, #60           ; YBot
        tri  %176, %178, %180
        halt #7
