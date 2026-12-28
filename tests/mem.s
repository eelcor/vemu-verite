; big-endian geheugen en geschaalde offsets
        .org 0x100
        li   %131, #0x1000
        lui  %129, #0x1122
        li   %130, #0x3344
        or   %129, %129, %130
        sw   0(%131), %129
        lb   %132, 0(%131)     ; 0x11
        lb   %133, 3(%131)     ; 0x44
        lh   %134, 1(%131)     ; adres 0x1002 -> 0x3344
        lw   %135, 0(%131)
        li   %136, #0xAB
        sb   1(%131), %136     ; byte 0x1001 wordt 0xAB
        lw   %137, 0(%131)     ; 0x11AB3344
        halt #3
