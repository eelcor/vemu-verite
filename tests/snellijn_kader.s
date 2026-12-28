; Nagebootste omgeving voor microcode/snellijn.s (wordt er door run_tests.py voor geplakt); geen code van Rendition.
; FIFO: ingang, x, y, dx, dy, aantal<<16, q0. Doel 8888, regel 64 bytes, vanaf 0x4000.
        .org 0x100
        sprii spr6, #0xC
        sprii spr4, #0x4000
        sprii spr3, #0x3000     ; DstStride1 = 3: 64 bytes
        sprii spr5, #0xC
        spri spr7, minus1
        sprii spr14, #16
        sprii spr15, #16
        li   seg, #0x0004       ; s0 = %192..%207
        li   drawctl, #0x000B
        li   a14, #0
        li   q14, #0
        lui  a2, #5
        lui  a4, #10
        lui  a6, #20
        lui  a7, #30
        lui  a9, #255
        lui  %178, #1
        lui  %180, #2           ; dR
        lui  %182, #3           ; dG
        lui  %183, #4           ; dB
        lui  %184, #128         ; A
        li   %185, #0
        li   %188, #0
        li   %189, #0
        add  %210, fifo, zero
        add  s0[0], fifo, zero
        add  s0[1], fifo, zero
        add  %176, fifo, zero
        add  %177, fifo, zero
        add  %202, fifo, zero
        add  q0, fifo, zero
        jmprl zero, (%210)
        nop
Klaar:  add  %140, s0[0], zero
        add  %141, s0[1], zero
        halt #0x22
        .org 0x84F8
        rjmp Klaar
        nop
        .org 0x8738
        rjmp Klaar
        nop
        .org 0x8D2C
        rjmp Klaar
        nop
        .org 0x9530
        rjmp Klaar
        nop
        .org 0x9D44
        rjmp Klaar
        nop
        .org 0xA574
        rjmp Klaar
        nop
