; muur.s - de Verite rekent de muren van GLQuake uit voor een Voodoo 2: bewaren, omrekenen, afknippen, projecteren, en er pakketten voor de CMDFIFO van maken. Eigen code.
; De processor (pc/quake/gl_voodoo2.c) zet de uitvoer ongewijzigd in de opdrachtenrij van de Voodoo; de chip daar rekent zelf de hellingen uit.
;
; Invoer (FIFO), kopwoord = nummer | getal << 8:
;   1 matrix    12 floats: xx yx  xy yy  xz yz  xt yt  wx wy  wz wt. x' en y' liggen in beeld als ze tussen -w en w liggen, w = afstand, voorste vlak op 4
;   2 beeld     halve breedte, halve hoogte (negatief), midden x en y: gehele getallen in 1/256 punt
;   3 door      getal woorden die ongewijzigd naar de uitvoer gaan
;   4 bewaar    getal hoekpunten; dan het adres (veelvoud van 8, vanaf 0x6000) en per punt 7 floats: x y z, s t voor TMU1 en s t voor TMU0, in 1/256 textuur
;   5 teken     getal = adres van een bewaarde muur
; Uitvoer: per muur die te zien is een of meer pakketten van soort 3 (waaier) met per punt X Y W S0 T0 S1 T1 als floats; W = 4/w, S en T al maal W.
;
; In het geheugen: aantal, 0, en per punt vier paren: x y  z 0 (16.16)  s1 t1  s0 t0 (14.18).
; Werkruimte: 0x4000 en 0x5000, per punt x y  w kant  s1 t1  s0 t0.
        .org 0x100
        andn flag, flag, #8             ; instructiecache aan
        lui  %240, #0x200               ; 2,0 met 24 cijfers
        lui  %241, #4                   ; voorste vlak
        lui  %255, #0x4000              ; 1,0 met 30 cijfers
        lui  %243, #0x42                ; kop: soort 3, begint een waaier, velden W, S0 T0 en S1 T1
        li   %244, #0x5005
        add  %243, %243, %244
        add  %243, %243, %244
        add  %243, %243, #1             ; 0x42A00B: 3 | 1 << 3 | 0xA8 << 10 | 1 << 22
        add  %244, %243, #8             ; idem, gaat verder met dezelfde waaier

Lus:    add  %128, fifo, zero
        and  %129, %128, #255
        sr   %249, %128, #8
        sub  %130, %129, #5
        bez  %130, Teken
        sub  %130, %129, #3
        bez  %130, Door
        sub  %130, %129, #4
        bez  %130, Bewaar
        sub  %130, %129, #1
        bez  %130, Matrix
        sub  %130, %129, #2
        bnez %130, Fout
        nop
        add  %188, fifo, zero
        add  %189, fifo, zero
        add  %190, fifo, zero
        rjmp Lus
        add  %191, fifo, zero
Fout:   halt #1

Door:   sub  %249, %249, #1
        bnez %249, Door
        add  fifo, fifo, zero
        rjmp Lus
        nop

Matrix: f2i  %176, fifo, #24
        f2i  %177, fifo, #24
        f2i  %178, fifo, #24
        f2i  %179, fifo, #24
        f2i  %180, fifo, #24
        f2i  %181, fifo, #24
        f2i  %182, fifo, #16
        f2i  %183, fifo, #16
        f2i  %184, fifo, #24
        f2i  %185, fifo, #24
        f2i  %186, fifo, #24
        rjmp Lus
        f2i  %187, fifo, #16

Bewaar: add  %140, fifo, zero
        add  %128, %249, zero
        add  %129, zero, zero
        sv   0(%140), %128
        add  %140, %140, #8
Bewaar1: f2i %130, fifo, #16
        f2i  %131, fifo, #16
        f2i  %132, fifo, #16
        add  %133, zero, zero
        f2i  %134, fifo, #18
        f2i  %135, fifo, #18
        f2i  %136, fifo, #18
        f2i  %137, fifo, #18
        sv   0(%140), %130
        sv   1(%140), %132
        sv   2(%140), %134
        sv   3(%140), %136
        sub  %249, %249, #1
        bnez %249, Bewaar1
        add  %140, %140, #32
        rjmp Lus
        nop

; ---- een muur
Teken:  lv   %128, 0(%249)
        add  %160, %249, #8             ; lezen
        li   %161, #0x4000              ; schrijven
        add  %162, %128, zero           ; te gaan
        add  %163, %128, zero           ; aantal
        add  %164, zero, zero           ; randen waar iemand buiten ligt
        li   %165, #0x7C                ; randen waar iedereen buiten ligt
Punt:   lv   %130, 0(%160)
        lv   %132, 1(%160)
        lv   %146, 2(%160)
        lv   %148, 3(%160)
        mulsr24vs %134, %176, %130
        mulsr24vs %136, %178, %131
        mulsr24vs %138, %180, %132
        mulsr24v  %140, %184, %130
        mulsr24   %142, %186, %132
        addv %134, %134, %136
        addv %138, %138, %182
        add  %140, %140, %141
        add  %142, %142, %187
        addv %134, %134, %138           ; x' y'
        add  %136, %140, %142           ; w
        sub  %131, zero, %136
        clip %134, %136
        clip %131, %134
        clip %135, %136
        clip %131, %135
        clip %241, %136
        and  %137, clip, #0x7C          ; 64 rechts, 32 links, 16 boven, 8 onder, 4 te dichtbij
        or   %164, %164, %137
        and  %165, %165, %137
        sv   0(%161), %134
        sv   1(%161), %136
        sv   2(%161), %146
        sv   3(%161), %148
        add  %160, %160, #32
        sub  %162, %162, #1
        bnez %162, Punt
        add  %161, %161, #32
        bnez %165, Lus                  ; helemaal buiten beeld
        li   %170, #0x4000
        bnez %164, Knip
        add  %171, %163, zero

; ---- %171 hoekpunten vanaf %170 projecteren en als pakketten wegsturen
Uit:    add  %173, %243, zero
Pakket: li   %172, #15
        min  %172, %172, %171
        sub  %171, %171, %172
        sl   %130, %172, #6
        add  fifo, %173, %130
        add  %173, %244, zero
Hoek:   lv   %134, 0(%170)
        lv   %136, 1(%170)
        lv   %146, 2(%170)
        lv   %148, 3(%170)
        seedsr %132, %136, #18          ; 4/w, 30 cijfers achter de komma
        mulsr24 %133, %136, %132
        sub  %133, %240, %133
        mulsr24 %132, %132, %133
        mulsr32vs %134, %134, %132
        mulsr32vs %146, %146, %132      ; S en T van TMU1, 16 cijfers
        mulsr32vs %148, %148, %132      ; en van TMU0
        mulsr16v %134, %134, %188
        addv %134, %134, %190           ; X en Y in 1/256 punt
; heel getal v met f cijfers achter de komma naar float: het hoogste bit op plaats 23 en het erbij tellen verhoogt de exponent, dus 125 - f + plaats
        max  %134, %134, #1
        seedsr %130, %134, #1
        add  %131, scale, #117          ; f = 8
        sub  %133, zero, scale
        sl   %134, %134, %133
        sr   %134, %134, #8
        sl   %131, %131, #23
        add  fifo, %134, %131
        max  %135, %135, #1
        seedsr %130, %135, #1
        add  %131, scale, #117
        sub  %133, zero, scale
        sl   %135, %135, %133
        sr   %135, %135, #8
        sl   %131, %131, #23
        add  fifo, %135, %131
        max  %132, %132, #1
        seedsr %130, %132, #1
        add  %131, scale, #95           ; f = 30
        sub  %133, zero, scale
        sl   %132, %132, %133
        sr   %132, %132, #8
        sl   %131, %131, #23
        add  fifo, %132, %131
        max  %148, %148, #1
        seedsr %130, %148, #1
        add  %131, scale, #109          ; f = 16
        sub  %133, zero, scale
        sl   %148, %148, %133
        sr   %148, %148, #8
        sl   %131, %131, #23
        add  fifo, %148, %131
        max  %149, %149, #1
        seedsr %130, %149, #1
        add  %131, scale, #109
        sub  %133, zero, scale
        sl   %149, %149, %133
        sr   %149, %149, #8
        sl   %131, %131, #23
        add  fifo, %149, %131
        and  %138, %146, msb            ; S en T van de muur kunnen negatief zijn
        abs  %146, %146
        max  %146, %146, #1
        seedsr %130, %146, #1
        add  %131, scale, #109
        sub  %133, zero, scale
        sl   %146, %146, %133
        sr   %146, %146, #8
        sl   %131, %131, #23
        add  %146, %146, %131
        or   fifo, %146, %138
        and  %138, %147, msb
        abs  %147, %147
        max  %147, %147, #1
        seedsr %130, %147, #1
        add  %131, scale, #109
        sub  %133, zero, scale
        sl   %147, %147, %133
        sr   %147, %147, #8
        sl   %131, %131, #23
        add  %147, %147, %131
        or   fifo, %147, %138
        sub  %172, %172, #1
        bnez %172, Hoek
        add  %170, %170, #32
        bnez %171, Pakket
        nop
        rjmp Lus
        nop

; ---- afknippen: rand voor rand; %128 en %129 zijn de veelhoek, %166 de andere plaats
Knip:   li   %128, #0x4000
        add  %129, %163, zero
        li   %166, #0x5000
        and  %139, %164, #4
        bez  %139, Rand0
        nop
        li   %132, #0
        li   %133, #0
        rjmpl Snij
        sr   %134, %241, #1
Rand0:  and  %139, %164, #64
        bez  %139, Rand1
        nop
        sub  %132, zero, #128
        li   %133, #0
        rjmpl Snij
        li   %134, #0
Rand1:  and  %139, %164, #32
        bez  %139, Rand2
        nop
        li   %132, #128
        li   %133, #0
        rjmpl Snij
        li   %134, #0
Rand2:  and  %139, %164, #16
        bez  %139, Rand3
        nop
        li   %132, #0
        sub  %133, zero, #128
        rjmpl Snij
        li   %134, #0
Rand3:  and  %139, %164, #8
        bez  %139, Rand4
        nop
        li   %132, #0
        li   %133, #128
        rjmpl Snij
        li   %134, #0
Rand4:  sub  %130, %129, #3
        blz  %130, Lus
        nop
        add  %170, %128, zero
        add  %171, %129, zero
Krap:   lv   %130, 0(%128)              ; afronding bij het snijden: op de rand, niet erover
        lv   %132, 1(%128)
        max  %132, %132, %241
        sub  %134, zero, %132
        min  %130, %130, %132
        min  %131, %131, %132
        max  %130, %130, %134
        max  %131, %131, %134
        sv   0(%128), %130
        sv   1(%128), %132
        sub  %129, %129, #1
        bnez %129, Krap
        add  %128, %128, #32
        rjmp Uit
        nop

; ---- Snij: binnen is w/2 + x*%132/256 + y*%133/256 - %134 >= 0. Uitkomst weer in %128 en %129.
Snij:   bez  %129, Terug                ; niets meer over
        sl   %135, %129, #5
        add  %135, %135, %128
        sub  %135, %135, #32
        lv   %150, 0(%135)              ; het laatste hoekpunt is het vorige van het eerste
        lv   %152, 1(%135)
        lv   %154, 2(%135)
        lv   %156, 3(%135)
        mulsr8 %136, %150, %132
        mulsr8 %137, %151, %133
        add  %136, %136, %137
        asr  %139, %152, #1
        add  %136, %136, %139
        sub  %136, %136, %134           ; afstand tot de rand
        add  %135, %128, zero           ; lezen
        add  %138, %166, zero           ; schrijven
Zijde:  lv   %140, 0(%135)
        lv   %142, 1(%135)
        lv   %144, 2(%135)
        lv   %146, 3(%135)
        add  %135, %135, #32
        mulsr8 %137, %140, %132
        mulsr8 %139, %141, %133
        asr  %131, %142, #1
        add  %137, %137, %139
        add  %137, %137, %131
        sub  %137, %137, %134
        xor  %139, %136, %137
        bgez %139, Zelfde
        abs  %139, %136
        abs  %131, %137
        add  %131, %131, %139
        seedsr %168, %131, #1           ; waar op de zijde: |vorige| / (|vorige| + |deze|)
        li   %169, #31
        sub  %169, %169, scale
        sr   %168, seed, #1
        sl   %131, %131, %169
        sl   %139, %139, %169
        mulsr31 %131, %131, %168
        sub  %131, %255, %131
        sl   %131, %131, #1
        mulsr31 %168, %168, %131
        mulsr31 %139, %139, %168
        asr  %139, %139, #4             ; 24 cijfers achter de komma
        subv %168, %140, %150
        mulsr24vs %168, %168, %139
        addv %168, %168, %150
        sv   0(%138), %168
        subv %168, %142, %152
        mulsr24vs %168, %168, %139
        addv %168, %168, %152
        sv   1(%138), %168
        subv %168, %144, %154
        mulsr24vs %168, %168, %139
        addv %168, %168, %154
        sv   2(%138), %168
        subv %168, %146, %156
        mulsr24vs %168, %168, %139
        addv %168, %168, %156
        sv   3(%138), %168
        add  %138, %138, #32
Zelfde: blz  %137, Buit
        nop
        sv   0(%138), %140
        sv   1(%138), %142
        sv   2(%138), %144
        sv   3(%138), %146
        add  %138, %138, #32
Buit:   addv %150, %140, zero
        addv %152, %142, zero
        addv %154, %144, zero
        addv %156, %146, zero
        sub  %129, %129, #1
        bnez %129, Zijde
        add  %136, %137, zero
        sub  %129, %138, %166
        sr   %129, %129, #5
        add  %131, %128, zero           ; de twee plaatsen ruilen
        add  %128, %166, zero
        jmprl zero, (%254)
        add  %166, %131, zero
Terug:  jmprl zero, (%254)
        nop
