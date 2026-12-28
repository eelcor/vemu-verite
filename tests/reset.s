; opstarten vanaf de resetvector in de BIOS-ROM
        .org 0xFFFFFFF0
        jmp  start
        nop
        .org 0x200
start:  li   %128, #0x55
        halt #8
