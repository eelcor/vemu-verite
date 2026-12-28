; drie woorden uit de invoer-FIFO, +1, naar de uitvoer-FIFO
        .org 0x100
        li   %130, #3
loop:   add  %128, fifo, #1
        add  fifo, %128, #0
        sub  %130, %130, #1
        bnez %130, loop
        nop
        add  %129, fifo, #0    ; vierde lezing: FIFO leeg -> RISC wacht
        halt #4
