; Nagebootste omgeving voor microcode/snelblt.s (wordt er door run_tests.py voor geplakt); geen code van Rendition.
; FIFO: DstMode, PMask, ScissorX, ScissorY, PatMode, SrcMode, ingang, woorden<<16, x<<16, y<<16, (b<<16|h), pixels
        .org 0x100
        sprii spr6, #4          ; 565
        li   %227, #0x4000      ; DstBase
        li   %228, #0x3000      ; DstStride1 = 3: 64 bytes
        li   %231, #0x3000      ; regelbuffer
        li   %232, #2           ; bytes per pixel
        spri spr4, %227
        spri spr3, %228
        add  %161, fifo, zero
        spri spr7, fifo
        spri spr14, fifo
        spri spr15, fifo
        spri spr12, fifo
        spri spr1, fifo
        li   a0, #0x11          ; moeten na afloop terug zijn
        li   a1, #0x22
        li   a3, #0x33
        add  %200, fifo, zero
        add  %160, fifo, zero
        add  %192, fifo, zero
        add  %193, fifo, zero
        jmprl zero, (%200)
        nop
        .org 0x1000             ; hier zit normaal de opdrachtlus
        li   fifo, #0xFA57      ; snelle route
        halt #1
        .org 0x1EB4             ; hier zit normaal de pixelroute
        li   fifo, #0x510       ; terugval
        add  fifo, %194, zero   ; b << 16 en
        add  fifo, %195, zero   ; h moeten klaarstaan
        halt #2
