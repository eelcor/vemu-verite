// voodoo2_voor.sv - wat een Voodoo 2 meer heeft dan een Voodoo 1, voor de chip zSST gezet: de opdrachtenrij (CMDFIFO) en het opzetten van driehoeken.
//
// Aan de ene kant komen de opdrachten uit de lange rij van voodoo_host.sv binnen, aan de andere kant gaan er gewone opdrachten van een Voodoo 1 uit. Alles op v_clk.
//   registers   fbiInit5 t/m 7, cmdFifo*, hvRetrace, sSetupMode, sVx t/m sBeginTriCMD en blt* blijven hier; de rest gaat door.
//   CMDFIFO     fbiInit7 bit 8 zet hem aan. Schrijven op 0x200000 en verder is dan een woord van een pakket. Een echte Voodoo 2 legt die woorden in zijn geheugen en leest ze
//               daar weer uit; hier gaan ze op volgorde van schrijven meteen door de uitpakker, zonder tussenstop. Dat mag zolang de processor op volgorde schrijft,
//               en dat doet Glide [A]. cmdFifoReadPtr wijst steeds achter het laatst verwerkte woord. Gewone registers die op een Voodoo 1 door de rij gaan, doen
//               niets als de CMDFIFO aan staat [B]: Glide schrijft swapbufferCMD ook los, alleen om de teller van wachtende wissels te laten lopen.
//   driehoeken  drie hoekpunten in kommagetallen worden een beginwaarde en twee hellingen per grootheid (kleur, diepte, 1/W, S/W en T/W, ook voor de tweede
//               textuureenheid). Volgorde en tekens zoals MAME ze heeft [B]. Eén opteller, één vermenigvuldiger en één deler: hooguit ongeveer 130 klokken per driehoek.
// Pakketten [B: Glide en MAME]: 0 springen, 1 registers op een rij, 2 en 4 registers met een masker, 3 hoekpunten, 5 blok voor texturen of beeldvenster.
`default_nettype none
module voodoo2_voor (
    input  wire         clk, rst_n,
    input  wire         init_aan,                            // initEnable bit 0: fbiInit mag geschreven worden
    input  wire         i_req,                               // van voodoo_host
    output wire         i_ready,
    input  wire  [23:0] i_addr,
    input  wire  [31:0] i_wd,
    input  wire  [3:0]  i_be,
    input  wire         i_we,
    output reg          i_rsp,
    output reg   [31:0] i_rd,
    output reg          o_req,                               // naar de chip
    input  wire         o_ready,
    output reg   [23:0] o_addr,
    output reg   [31:0] o_wd,
    output reg   [3:0]  o_be,
    output reg          o_we,
    input  wire         o_rsp,
    input  wire  [31:0] o_rd,
    input  wire  [11:0] lijn,
    output reg          rij_aan,                             // CMDFIFO aan
    output reg   [23:0] rij_ptr,                             // cmdFifoReadPtr
    output wire         halve_tegel,                         // fbiInit6 bit 30: de regel is 32 punten langer
    output wire         bezig
);
    // ------------------------------------------------------------ uitvoer: een rij van 64, zodat het rekenwerk nooit hoeft te wachten
    reg          u_v; reg [23:0] u_a; reg [31:0] u_d; reg [3:0] u_be;                    // wat er deze klok bij komt
    (* ramstyle = "MLAB, no_rw_check" *) reg [59:0] uit [0:63];
    reg   [6:0]  uw, ur;
    wire  [6:0]  un = uw - ur;
    wire         u_leeg = un == 0;
    reg          leest, l_door;                              // leesactie: wacht tot alles weg is, gaat dan naar de chip
    wire         o_vrij = !o_req || o_ready;
    reg          open;
    always @(posedge clk) begin
        if (u_v) begin uit[uw[5:0]] <= {u_be, u_a, u_d}; uw <= uw + 7'd1; end
        if (o_vrij) begin
            o_req <= !u_leeg || l_door; o_we <= !u_leeg;
            if (!u_leeg) begin {o_be, o_addr, o_wd} <= uit[ur[5:0]]; ur <= ur + 7'd1; end
            else begin o_be <= i_be; o_addr <= i_addr; o_wd <= 32'd0; end
        end
        if (o_req && o_ready && !o_we) open <= 1;            // elk antwoord van nu af is van de leesactie
        if (open && o_rsp) open <= 0;
        if (!rst_n) begin uw <= 0; ur <= 0; o_req <= 0; o_we <= 0; open <= 0; end
    end

    // ------------------------------------------------------------ toestand
    localparam [3:0] RUST = 0, KLEUR = 1, KOPIE = 2, REKEN = 3, LEES = 4, LEES2 = 5, WACHT = 6;
    reg   [3:0]  st;
    localparam [2:0] KOP = 0, REG = 1, MASK = 2, HOEK = 3, ADR = 4, BLOK = 5, OVER = 6;
    reg   [2:0]  ps;                                         // waar in het pakket
    reg   [18:0] pn;                                         // woorden te gaan
    reg   [11:0] pr;                                         // doelregister, met chipkeuze in 11:8
    reg          pinc, pl, pl_q;                             // pl: dit hoekpunt begint een nieuwe driehoek; pl_q idem, als de kleur het laatste veld was
    reg   [28:0] pm;                                         // masker van registers
    reg   [2:0]  pover;                                      // vulwoorden erachter
    reg   [14:0] vm, vm0;                                    // velden van het hoekpunt: nog te gaan, en alle
    reg   [3:0]  vn;                                         // hoekpunten te gaan
    reg   [2:0]  vcode;
    reg   [1:0]  v3;                                         // teller tot drie voor losse driehoeken
    reg          vpak_rgb, vpak_a;
    reg   [23:0] ba;                                         // adres van het blok
    reg   [1:0]  bs;
    reg   [3:0]  b1, bn;

    reg   [31:0] init5, init6, init7;
    reg   [31:0] rijreg [0:7];
    reg   [19:0] smode;
    reg   [31:0] argb;
    reg   [3:0]  km;                                         // kleuren die nog uitgepakt moeten: alfa, blauw, groen, rood
    reg   [31:0] driehoeken;
    assign halve_tegel = init6[30];

    wire         reg_z = i_addr[23:22] == 2'b00;
    wire         is_rij = reg_z && i_we && i_addr[21] && rij_aan;
    wire  [31:0] w = i_addr[18] ? {i_wd[7:0], i_wd[15:8], i_wd[23:16], i_wd[31:24]} : i_wd;          // woord van een pakket
    function automatic eigen(input [7:0] r);                 // registers die hier blijven
        eigen = r[7:3] == 5'h0F || r >= 8'h90 && r <= 8'hBF;
    endfunction
    function automatic direct(input [7:0] r);                // registers die ook met de CMDFIFO aan gewoon doorgaan
        direct = r[7:4] == 4'h8 || r == 8'h00;
    endfunction

    // De ene schrijfactie op een register, los of uit een pakket. r_v geldt alleen in RUST.
    reg          r_v; reg [11:0] r_a; reg [31:0] r_d; reg [3:0] r_be;
    wire         r_eigen = eigen(r_a[7:0]);
    wire         ruimte = un < 7'd60;
    wire         neem = i_req && st == RUST && ruimte && i_we;
    assign i_ready = neem || st == LEES && l_door && o_vrij || st == RUST && i_req && !i_we && reg_z && eigen(i_addr[9:2]);
    assign bezig = st != RUST || !u_leeg || u_v || o_req || ps != KOP;

    // masker van lage naar hoge bit aflopen
    wire  [28:0] pm_l = pm & (~pm + 29'd1);
    reg   [4:0]  pm_i;
    wire  [14:0] vm_l = vm & (~vm + 15'd1);
    reg   [3:0]  vm_i;
    integer      k, kp;
    function automatic [3:0] nr(input [14:0] m);             // nummer van de enige bit
        integer j; begin nr = 0; for (j = 0; j < 15; j = j + 1) if (m[j]) nr = nr | j[3:0]; end
    endfunction
    always @* begin pm_i = 0; for (kp = 0; kp < 29; kp = kp + 1) if (pm_l[kp]) pm_i = pm_i | kp[4:0]; vm_i = nr(vm_l); end
    wire         hoek_af = (vm & ~vm_l) == 0;

    always @* begin
        r_v = 0; r_a = {i_addr[13:10], i_addr[9:2]}; r_d = i_wd; r_be = i_be;
        if (neem && reg_z && !is_rij) r_v = !rij_aan || eigen(i_addr[9:2]) && (i_addr[9:2] < 8'h98) || direct(i_addr[9:2]);
        if (neem && is_rij) begin
            r_d = w; r_be = 4'hF;
            if (ps == REG) begin r_v = 1; r_a = pr; end
            if (ps == MASK) begin r_v = 1; r_a = pr + {7'd0, pm_i}; end
        end
    end
    wire         r_hoek = r_v && r_eigen && r_a[7:0] >= 8'h99 && r_a[7:0] <= 8'hA7;      // sVx t/m sT/Wtmu1
    wire         r_teken = r_v && (r_a[7:0] == 8'hA8 || r_a[7:0] == 8'hA9);

    // ------------------------------------------------------------ hoekpunten: het lopende punt en drie bewaarde. Veld 0 x, 1 y, 3-6 RGBA, 7 z, 8 Wb, 9 W0, 10 S0, 11 T0, 12 W1, 13 S1, 14 T1
    function automatic [31:0] komma(input [7:0] b);          // heel getal van 8 bits naar kommagetal
        integer j; begin komma = 32'd0; for (j = 0; j < 8; j = j + 1) if (b[j]) komma = {1'b0, 8'd127 + j[7:0], ({15'd0, b} << (23 - j)) & 23'h7FFFFF}; end
    endfunction
    wire         p_hoek = neem && is_rij && ps == HOEK;
    wire         h_kleur = p_hoek ? vm_i == 4'd2 : r_hoek && r_a[7:0] == 8'h9B;
    reg          hw; reg [3:0] ha; reg [31:0] hd;
    wire  [1:0]  km_i = km[0] ? 2'd0 : km[1] ? 2'd1 : km[2] ? 2'd2 : 2'd3;
    always @* begin
        hw = (p_hoek || r_hoek) && !h_kleur; ha = p_hoek ? vm_i : r_a[3:0] - 4'd9; hd = r_d;
        if (st == KLEUR) begin hw = 1; ha = 4'd3 + {2'd0, km_i}; hd = komma(km_i == 0 ? argb[23:16] : km_i == 1 ? argb[15:8] : km_i == 2 ? argb[7:0] : argb[31:24]); end
    end
    (* ramstyle = "MLAB, no_rw_check" *) reg [31:0] punt [0:15];
    (* ramstyle = "MLAB, no_rw_check" *) reg [31:0] bew0 [0:63];
    (* ramstyle = "MLAB, no_rw_check" *) reg [31:0] bew1 [0:63];
    reg   [1:0]  p0, p1, p2;                                 // welke plaats is hoekpunt 0, 1, 2
    reg   [1:0]  n; reg even;                                // aantal punten tot nu toe (3 = genoeg), en om en om per driehoek
    reg   [3:0]  cp;
    reg          begint, na_kleur;
    always @(posedge clk) begin
        if (hw) punt[ha] <= hd;
        if (st == KOPIE) begin bew0[{p2, cp}] <= punt[cp]; bew1[{p2, cp}] <= punt[cp]; end
    end
    function automatic [1:0] vrij(input [1:0] a, input [1:0] b);
        vrij = a != 0 && b != 0 ? 2'd0 : a != 1 && b != 1 ? 2'd1 : 2'd2;
    endfunction
    task punt_klaar(input nieuw);                            // het lopende punt gaat meetellen
        begin
            begint <= nieuw; cp <= 0;
            if (nieuw) begin p0 <= 0; p1 <= 0; p2 <= 0; n <= 1; even <= 1; end
            else begin
                if (!smode[16]) p0 <= p1;
                p1 <= p2; p2 <= vrij(smode[16] ? p0 : p1, p2);
                if (n != 3) n <= n + 2'd1;
                even <= n >= 2 ? !even : 1'b1;
            end
        end
    endtask

    // ------------------------------------------------------------ rekenen
    reg   [6:0]  t;                                          // stap; loopt door tot hij klaar is
    reg          r_af;                                       // de driehoek is klaar of valt weg
    wire  [3:0]  ri = t[4:1];
    // opteller (verschil, drie klokken) en vermenigvuldiger (drie klokken), met een label dat meeloopt
    reg   [31:0] pa, pb, ma, mb;
    wire  [31:0] pq, mq;
    reg   [5:0]  pt, pt1, pt2, pt3, mt, mt1, mt2, mt3;       // label: 0 = niets, zie hieronder
    v2_min opt (.clk(clk), .a(pa), .b(pb), .q(pq));
    v2_maal mul (.clk(clk), .a(ma), .b(mb), .q(mq));
    // labels opteller: 1_vvvv_s = verschil s van veld v (0: punt 0 - 1, 1: punt 0 - 2), 1 = oppervlak. Vermenigvuldiger: 1-2 oppervlak, 3-6 schalen, 8-11 hellingen.
    reg          gx, gx1, gx2, gx3, gy1, gy2, gy3, gy;       // helling langs x of y komt uit de opteller
    reg   [3:0]  gv, gv1, gv2, gv3, mv, mv1, mv2, mv3;       // het veld loopt mee, ook met de vermenigvuldiger (mv)
    (* ramstyle = "MLAB, no_rw_check" *) reg [31:0] ver0 [0:15];                         // verschillen per veld
    (* ramstyle = "MLAB, no_rw_check" *) reg [31:0] ver1 [0:15];
    reg   [31:0] dx01, dx02, dy01, dy02, m1, m2, opp, a1, a2, b1r, b2r, eerst;
    reg   [31:0] omg; reg deel_start; wire deel_af; wire [31:0] deel_q;
    v2_omgekeerd deler (.clk(clk), .rst_n(rst_n), .start(deel_start), .x(opp), .klaar(deel_af), .q(deel_q));
    reg   [14:0] em;                                         // velden die nog hellingen krijgen
    wire  [14:0] em_l = em & (~em + 15'd1);
    wire  [3:0]  em_i = nr(em_l);
    reg   [1:0]  es;                                         // vier vermenigvuldigingen per veld
    reg   [4:0]  sn;                                         // uitvoer van hoekpunten en beginwaarden
    reg   [14:0] sm; wire [14:0] sm_l = sm & (~sm + 15'd1); wire [3:0] sm_i = nr(sm_l);
    reg   [2:0]  rs;                                         // 0 verschillen en oppervlak, 1 delen, 2 schalen, 3 hellingen, 4 uitlopen
    localparam [2:0] R_VER = 0, R_DEEL = 1, R_SCHAAL = 2, R_HEL = 3, R_UIT = 4;
    reg   [4:0]  tt;
    wire  [14:0] actief = {smode[7], smode[7], smode[6], smode[5], smode[5], smode[4], smode[3], smode[2], smode[1], {3{smode[0]}}, 3'd0};
    // veld naar register van een Voodoo 1 (0 R, 1 G, 2 B, 3 Z, 4 A, 5 S, 6 T, 7 W) en naar chips (FBI 1, eerste textuureenheid 2, tweede 4)
    function automatic [2:0] plek(input [3:0] v);
        case (v) 3: plek = 0; 4: plek = 1; 5: plek = 2; 6: plek = 4; 7: plek = 3; 10, 13: plek = 5; 11, 14: plek = 6; default: plek = 7; endcase
    endfunction
    function automatic [3:0] chips(input [3:0] v);
        chips = v < 8 ? 4'd1 : v == 8 ? 4'd7 : v < 12 ? 4'd6 : 4'd4;
    endfunction
    wire  [3:0]  lees_v = rs == R_DEEL ? (sn < 6 ? {3'd0, sn[0]} : sm_i) : ri;
    wire  [31:0] l0 = bew0[{rs == R_DEEL ? (sn < 2 ? p0 : sn < 4 ? p1 : sn < 6 ? p2 : p0) : p0, lees_v}];
    wire  [31:0] l1 = bew1[{t[0] ? p2 : p1, ri}];
    wire         cull = smode[17] && (opp[31] == (smode[18] ^ (!smode[16] && !smode[19] && even)));

    always @(posedge clk) begin
        // labels lopen mee
        pt1 <= pt; pt2 <= pt1; pt3 <= pt2; mt1 <= mt; mt2 <= mt1; mt3 <= mt2; pt <= 0; mt <= 0;
        gx <= 0; gy <= 0; gx1 <= gx; gx2 <= gx1; gx3 <= gx2; gy1 <= gy; gy2 <= gy1; gy3 <= gy2; gv1 <= gv; gv2 <= gv1; gv3 <= gv2;
        deel_start <= 0; r_af <= 0; u_v <= 0;
        // gewone schrijfacties die doorgaan
        if (neem) begin
            if (r_v && !r_eigen) begin u_v <= 1; u_a <= is_rij ? {10'd0, r_a, 2'd0} : i_addr; u_d <= r_d; u_be <= r_be; end
            if (!reg_z) begin u_v <= 1; u_a <= i_addr; u_d <= i_wd; u_be <= i_be; end
            if (is_rij && ps == BLOK && bs[1]) begin u_v <= 1; u_a <= bs[0] ? {1'b1, ba[22:0]} : {2'b01, ba[21:0]}; u_d <= w; u_be <= ~b1; end
        end
        // uitkomsten opteller
        if (pt3[5]) begin
            if (!pt3[0]) ver0[pt3[4:1]] <= pq; else ver1[pt3[4:1]] <= pq;
            case (pt3[4:0]) 5'd0: dx01 <= pq; 5'd1: dx02 <= pq; 5'd2: dy01 <= pq; 5'd3: dy02 <= pq; default: ; endcase
        end
        if (pt3 == 6'd1) opp <= pq;
        // uitkomsten vermenigvuldiger
        case (mt3)
            6'd1: m1 <= mq; 6'd2: m2 <= mq; 6'd3: a1 <= mq; 6'd4: a2 <= mq; 6'd5: b1r <= mq; 6'd6: b2r <= mq;
            6'd8, 6'd10: eerst <= mq;
            default: ;
        endcase
        if (mt3 == 6'd9 || mt3 == 6'd11) begin pa <= eerst; pb <= mq; end
        if (st == REKEN) case (rs)
            R_VER: begin
                if (t != 36 || un <= 7'd16) t <= t + 7'd1;           // er moet plaats zijn voor alle 43 woorden
                if (t < 30) begin pa <= l0; pb <= l1; pt <= {1'b1, ri, t[0]}; end
                if (t == 9) begin ma <= dx01; mb <= dy02; mt <= 6'd1; end
                if (t == 10) begin ma <= dx02; mb <= dy01; mt <= 6'd2; end
                if (t == 31) begin pa <= m1; pb <= m2; pt <= 6'd1; end
                if (t == 36 && un <= 7'd16) begin
                    if (cull || opp[30:23] == 0) r_af <= 1;              // een driehoek zonder oppervlak telt niet mee [A]
                    else begin rs <= R_DEEL; deel_start <= 1; sn <= 0; sm <= actief; end
                    if (cull || opp[30:23] == 0) rs <= R_UIT;
                    tt <= 0;
                end
            end
            R_DEEL: begin                                            // ondertussen de hoekpunten en de beginwaarden wegsturen
                if (deel_af) begin omg <= deel_q; tt[4] <= 1; end
                if (sn < 6) begin sn <= sn + 5'd1; u_v <= 1; u_a <= {10'd0, 4'd1, 8'h22 + {3'd0, sn}, 2'd0}; u_d <= l0; u_be <= 4'hF; end
                else if (sm != 0) begin sm <= sm & ~sm_l; u_v <= 1; u_a <= {10'd0, chips(sm_i), 5'b00101, plek(sm_i), 2'd0}; u_d <= l0; u_be <= 4'hF; end
                else if (tt[4]) begin rs <= R_SCHAAL; tt <= 0; em <= actief; es <= 0; end
            end
            R_SCHAAL: begin
                tt <= tt + 5'd1; mb <= omg;
                case (tt) 0: begin ma <= dy02; mt <= 6'd3; end 1: begin ma <= dy01; mt <= 6'd4; end 2: begin ma <= dx01; mt <= 6'd5; end 3: begin ma <= dx02; mt <= 6'd6; end
                    8: begin rs <= R_HEL; tt <= 0; end
                    default: ; endcase
            end
            R_HEL: begin
                if (em != 0) begin
                    es <= es + 2'd1; if (es == 3) em <= em & ~em_l;
                    case (es)
                        0: begin ma <= ver0[em_i]; mb <= a1; mt <= 6'd8; end
                        1: begin ma <= ver1[em_i]; mb <= a2; mt <= 6'd9; end
                        2: begin ma <= ver1[em_i]; mb <= b1r; mt <= 6'd10; end
                        3: begin ma <= ver0[em_i]; mb <= b2r; mt <= 6'd11; end
                    endcase
                end else begin
                    tt <= tt + 5'd1;
                    if (tt == 12) begin
                        u_v <= 1; u_a <= {10'd0, 4'd0, 8'h40, 2'd0}; u_d <= {opp[31], 31'd0}; u_be <= 4'hF;     // ftriangleCMD, bit 31 = draairichting
                        driehoeken <= driehoeken + 32'd1; r_af <= 1; rs <= R_UIT;
                    end
                end
            end
            default: ;
        endcase else begin rs <= R_VER; t <= 0; end
        // het tweede product is binnen: trek ze af, drie klokken later de helling
        gx <= mt3 == 6'd9; gy <= mt3 == 6'd11; if (mt3 == 6'd9 || mt3 == 6'd11) gv <= mv3;
        if (gx3 || gy3) begin u_v <= 1; u_a <= {10'd0, chips(gv3), gx3 ? 5'b00110 : 5'b00111, plek(gv3), 2'd0}; u_d <= pq; u_be <= 4'hF; end
        if (!rst_n) begin pt <= 0; pt1 <= 0; pt2 <= 0; pt3 <= 0; mt <= 0; mt1 <= 0; mt2 <= 0; mt3 <= 0; u_v <= 0; rs <= 0; t <= 0; r_af <= 0; driehoeken <= 0; gx <= 0; gy <= 0; end
    end
    always @(posedge clk) begin mv <= em_i; mv1 <= mv; mv2 <= mv1; mv3 <= mv2; end

    // ------------------------------------------------------------ besturing en pakketten
    wire  [23:0] rij_na = {rijreg[0][11:0], 12'd0} + {6'd0, i_addr[17:2], 2'd0};
    // plaats binnen de regel in tikken van 50 MHz; een regel van 640x480 duurt er 793, bijna gelijk aan zijn 800 punten [A]. Met een snellere klok (VDKLOK) zijn het er meer; alleen Glide leest dit
    reg   [10:0] straal_x; reg [11:0] lijn_v;
    always @(posedge clk) begin lijn_v <= lijn; straal_x <= lijn != lijn_v ? 11'd0 : &straal_x ? straal_x : straal_x + 11'd1; if (!rst_n) straal_x <= 0; end
    always @(posedge clk) begin
        i_rsp <= 0; l_door <= 0;
        case (st)
            RUST: begin
                if (i_req && !i_we) begin
                    if (reg_z && eigen(i_addr[9:2])) begin
                        i_rsp <= 1;
                        case (i_addr[9:2])
                            8'h7A: i_rd <= {8'd0, rij_ptr};
                            8'h78, 8'h79, 8'h7B, 8'h7C, 8'h7F: i_rd <= rijreg[i_addr[4:2]];
                            8'h90: i_rd <= {5'd0, straal_x, 4'd0, lijn};     // hvRetrace: Glide zoekt hiermee een plek midden in het beeld
                            // GPIO 3 in fbiInit6 hoog: er hangt een beeldscherm aan
                            8'h91: i_rd <= init5; 8'h92: i_rd <= init6 | 32'h1000; 8'h93: i_rd <= init7;
                            8'h97: i_rd <= driehoeken;
                            default: i_rd <= 32'd0;                          // ook cmdFifoDepth en cmdFifoHoles: wat hier aankomt is verwerkt
                        endcase
                        st <= WACHT;
                    end else st <= LEES;
                end
                if (r_v && r_eigen) case (r_a[7:0])
                    8'h78, 8'h79, 8'h7B, 8'h7C, 8'h7D, 8'h7E, 8'h7F: rijreg[r_a[2:0]] <= r_d;
                    8'h7A: rij_ptr <= r_d[23:0];
                    8'h91: if (init_aan) init5 <= r_d;
                    8'h92: if (init_aan) init6 <= r_d;
                    8'h93: if (init_aan) begin init7 <= r_d; rij_aan <= r_d[8]; if (!r_d[8] || !rij_aan) ps <= KOP; end
                    8'h98: smode <= r_d[19:0];
                    default: ;
                endcase
                if (h_kleur) begin argb <= r_d; km <= p_hoek ? {vpak_a, {3{vpak_rgb}}} : 4'hF; st <= KLEUR; na_kleur <= p_hoek && hoek_af; end
                if (r_teken) begin punt_klaar(r_a[0]); st <= KOPIE; end
                if (p_hoek && hoek_af && !h_kleur) begin punt_klaar(pl); st <= KOPIE; end
                if (neem && is_rij) begin
                    rij_ptr <= rij_na + 24'd4;
                    case (ps)
                        KOP: case (w[2:0])
                            3'd0: if (w[5:3] == 3'd3) rij_ptr <= {w[27:6], 2'd0};
                            3'd1: begin pr <= w[14:3]; pinc <= w[15]; pn <= {3'd0, w[31:16]}; if (w[31:16] != 0) ps <= REG; end
                            3'd2: begin pr <= 12'h1B0; pm <= w[31:3]; pover <= 0; if (w[31:3] != 0) ps <= MASK; end
                            3'd3: begin
                                smode <= {w[25:22], 8'd0, w[17:10]}; vcode <= w[5:3]; vn <= w[9:6]; v3 <= 0; pover <= w[31:29]; vpak_rgb <= w[10]; vpak_a <= w[11];
                                vm <= {w[17], w[17], w[16], w[15], w[15], w[14], w[13], w[12], w[11] && !w[28], {3{w[10] && !w[28]}}, w[28] && w[11:10] != 0, 2'b11};
                                vm0 <= {w[17], w[17], w[16], w[15], w[15], w[14], w[13], w[12], w[11] && !w[28], {3{w[10] && !w[28]}}, w[28] && w[11:10] != 0, 2'b11};
                                pl <= w[5:3] != 3'd2;
                                if (w[9:6] != 0) ps <= HOEK; else if (w[31:29] != 0) begin ps <= OVER; pn <= {16'd0, w[31:29]}; end
                            end
                            3'd4: begin pr <= w[14:3]; pm <= {15'd0, w[28:15]}; pover <= w[31:29]; if (w[28:15] != 0) ps <= MASK; else if (w[31:29] != 0) begin ps <= OVER; pn <= {16'd0, w[31:29]}; end end
                            3'd5: begin bs <= w[31:30]; b1 <= w[29:26]; bn <= w[25:22]; pn <= w[21:3]; ps <= ADR; end
                            default: ;
                        endcase
                        REG: begin if (pinc) pr <= pr + 12'd1; pn <= pn - 19'd1; if (pn == 1) ps <= KOP; end
                        MASK: begin pm <= pm & ~pm_l; if (pm == pm_l) begin pn <= {16'd0, pover}; ps <= pover != 0 ? OVER : KOP; end end
                        HOEK: begin
                            vm <= vm & ~vm_l;
                            if (hoek_af) begin
                                vm <= vm0; vn <= vn - 4'd1; v3 <= v3 == 2 ? 2'd0 : v3 + 2'd1; pl <= vcode == 0 && v3 == 2;
                                if (vn == 1) begin pn <= {16'd0, pover}; ps <= pover != 0 ? OVER : KOP; end
                            end
                        end
                        ADR: begin ba <= w[23:0]; ps <= pn != 0 ? BLOK : KOP; end
                        BLOK: begin b1 <= bn; ba <= ba + 24'd4; pn <= pn - 19'd1; if (pn == 1) ps <= KOP; end
                        default: begin pn <= pn - 19'd1; if (pn == 1) ps <= KOP; end
                    endcase
                end
            end
            KLEUR: begin
                km[km_i] <= 0;
                if ((km & ~(4'd1 << km_i)) == 0) begin
                    if (na_kleur) begin punt_klaar(pl_q); st <= KOPIE; end else st <= RUST;
                end
            end
            KOPIE: begin
                cp <= cp + 4'd1;
                if (cp == 14) st <= n == 3 ? REKEN : RUST;
            end
            REKEN: if (r_af) st <= RUST;
            LEES: if (l_door && o_vrij) st <= LEES2; else l_door <= u_leeg && !u_v && !o_req;
            LEES2: if (open && o_rsp) begin i_rsp <= 1; i_rd <= o_rd; st <= WACHT; end
            default: st <= RUST;
        endcase
        if (h_kleur) pl_q <= pl;
        if (!rst_n) begin st <= RUST; ps <= KOP; rij_aan <= 0; rij_ptr <= 0; init5 <= 0; init6 <= 0; init7 <= 0; smode <= 0; n <= 0; even <= 1; p0 <= 0; p1 <= 0; p2 <= 0; i_rsp <= 0; l_door <= 0; na_kleur <= 0;
            for (k = 0; k < 8; k = k + 1) rijreg[k] <= 0; end
    end
endmodule

// a - b in drie klokken, op het dichtstbijzijnde even getal afgerond. Te kleine getallen (exponent 0) zijn nul.
module v2_min (input wire clk, input wire [31:0] a, b, output reg [31:0] q);
    wire         wis = b[30:0] > a[30:0];
    wire  [31:0] g = wis ? {!b[31], b[30:0]} : a, l = wis ? a : {!b[31], b[30:0]};       // g de grootste, met het teken zoals het in de som staat
    reg   [31:0] g1; reg [23:0] l1; reg [7:0] d1; reg af1;
    wire  [49:0] sch = {l1, 26'd0} >> (d1 > 8'd30 ? 8'd30 : d1);
    wire  [26:0] lg = {sch[49:24], |sch[23:0]};
    reg   [27:0] s2; reg [8:0] e2; reg t2;
    reg   [4:0]  nul; reg [27:0] n3; reg [24:0] r3; reg [9:0] e3; integer i;
    always @* begin
        nul = 5'd28; for (i = 0; i < 28; i = i + 1) if (s2[i]) nul = 5'd27 - i[4:0];
        n3 = s2 << nul; e3 = {1'b0, e2} + 10'd1 - {5'd0, nul};
        r3 = {1'b0, n3[27:4]} + {24'd0, n3[3] && (n3[4] || n3[2:0] != 0)};
        if (r3[24]) e3 = e3 + 10'd1;
    end
    always @(posedge clk) begin
        g1 <= g[30:23] == 0 ? 32'd0 : g; l1 <= {l[30:23] != 0, l[30:23] != 0 ? l[22:0] : 23'd0}; d1 <= g[30:23] - l[30:23]; af1 <= g[31] != l[31];
        s2 <= af1 ? {1'b0, g1[30:23] != 0, g1[22:0], 3'd0} - {1'b0, lg} : {1'b0, g1[30:23] != 0, g1[22:0], 3'd0} + {1'b0, lg}; e2 <= {1'b0, g1[30:23]}; t2 <= g1[31];
        q <= s2 == 0 || e3[9] || e3 == 0 ? 32'd0 : {t2, e3[7:0], r3[24] ? 23'd0 : r3[22:0]};
    end
endmodule

// a x b in drie klokken
module v2_maal (input wire clk, input wire [31:0] a, b, output reg [31:0] q);
    reg   [47:0] p1, p2; reg [9:0] e1, e2; reg t1, t2, n1, n2;
    wire  [47:0] nm = p2[47] ? p2 : p2 << 1;
    wire  [24:0] r = {1'b0, nm[47:24]} + {24'd0, nm[23] && (nm[24] || nm[22:0] != 0)};
    wire  [9:0]  e = e2 + {9'd0, p2[47]} + {9'd0, r[24]};
    always @(posedge clk) begin
        p1 <= {1'b1, a[22:0]} * {1'b1, b[22:0]}; e1 <= {2'd0, a[30:23]} + {2'd0, b[30:23]} - 10'd127; t1 <= a[31] ^ b[31]; n1 <= a[30:23] == 0 || b[30:23] == 0;
        p2 <= p1; e2 <= e1; t2 <= t1; n2 <= n1;
        q <= n2 || e[9] || e == 0 ? 32'd0 : {t2, e >= 255 ? 8'hFE : e[7:0], e >= 255 ? 23'h7FFFFF : r[24] ? 23'd0 : r[22:0]};       // te groot: het grootste getal
    end
endmodule

// 1 / x, een bit per klok
module v2_omgekeerd (input wire clk, rst_n, start, input wire [31:0] x, output reg klaar, output reg [31:0] q);
    reg   [24:0] rest; reg [25:0] quot; reg [4:0] n; reg loopt;
    wire  [24:0] d = {2'b01, x[22:0]};
    wire  [25:0] r2 = {rest, 1'b0};
    wire         past = r2 >= {1'b0, d};
    wire  [24:0] rd = {1'b0, quot[24:1]} + {24'd0, quot[0] && (quot[1] || rest != 0)};
    always @(posedge clk) begin
        klaar <= 0;
        if (start) begin rest <= {2'b01, 23'd0}; quot <= 0; n <= 0; loopt <= 1; end
        else if (loopt) begin
            if (n != 25) begin rest <= past ? r2[24:0] - d : r2[24:0]; quot <= {quot[24:0], past}; n <= n + 5'd1; end
            else begin
                loopt <= 0; klaar <= 1;
                if (x[22:0] == 0) q <= {x[31], 8'd254 - x[30:23], 23'd0};
                else q <= x[30:23] >= 253 ? 32'd0 : {x[31], 8'd253 - x[30:23] + {7'd0, rd[24]}, rd[24] ? 23'd0 : rd[22:0]};
            end
        end
        if (!rst_n) begin loopt <= 0; klaar <= 0; end
    end
endmodule
`default_nettype wire
