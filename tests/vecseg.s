; vector-ALU en indirecte registers via Seg
        .org 0x100
        li   %130, #10
        li   %131, #20
        li   %132, #1
        li   %133, #2
        addv %128, %130, %132  ; %128=11, %129=22
        li   %134, #100
        addvs %136, %130, %134 ; %136=110, %137=120
        li   %140, #0x0002     ; Seg0 = 2  ->  s0[k] = %160+k
        add  seg, %140, #0
        nop
        nop
        nop
        li   s0[3], #0x77      ; schrijft %163
        add  %138, %163, #0
        halt #5
