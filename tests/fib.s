; iteratieve Fibonacci in registers; delay slot na de sprong
        .org 0x100
        li   %128, #0          ; a
        li   %129, #1          ; b
        li   %130, #20         ; teller
loop:   add  %131, %128, %129
        add  %128, %129, #0
        sub  %130, %130, #1
        bnez %130, loop
        add  %129, %131, #0    ; delay slot: wordt altijd uitgevoerd
        halt #1
