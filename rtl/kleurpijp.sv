// kleurpijp.sv - kleurpijplijn van de Pixel Engine [S] hoofdstuk 4.
//
// Volgorde: scissor en patroon, deling door Q, textuur (punt of bilineair), textuurfunctie, TranspReject, Z, specular,
// YUV2RGB of mist, blending, dithering, ROP, PMask. Gelijk aan pe_pixel() in src/verite.c; daar staan ook de aannames [A].
// Stappen die een instelling niet nodig heeft worden overgeslagen. Drie delen, elk hoogstens één pixel per cyclus:
//   voor    scissor, deling en textuur (één texel per cyclus), dan een rij van acht pixels
//   midden  textuurfunctie (k), TranspReject, Z en specular (q), YUV of mist (s), dan weer een rij van acht pixels
//   achter  doel lezen (m0), blending (m1-m3), inpakken (m4), ROP en PMask
// Z en doel staan in twee sets van acht woorden van 8 bytes (vrt_woorden). Die halen vooruit op en voegen schrijfacties samen; als de
// pijplijn leeg is gaat alles naar het geheugen. rust komt pas daarna.
// [A] Leest een draw zijn eigen doel als textuur, of vallen Z-buffer en doel over elkaar, dan ziet hij de laatste pixels nog niet; de
// emulator wel. Vier textuurwoorden van 8 bytes blijven bewaard tot de volgende draw; daarachter zit een cache die geldig blijft.
`default_nettype none
module kleurpijp (
    input  wire         clk, rst,
    input  wire         wis,                    // begin van een draw: bewaarde textuurwoorden vergeten
    // fragment
    input  wire         f_v,
    output wire         f_klaar,
    input  wire signed [15:0] f_x, f_y,
    input  wire  [31:0] f_col,
    input  wire  [23:0] f_spec,
    input  wire  [7:0]  f_mist,
    input  wire  [15:0] f_z,
    input  wire         f_zovf, f_persp,        // f_persp: U en V nog delen door Q
    input  wire  [31:0] f_u, f_w, f_q,
    output wire         rust,                   // geen enkel fragment onderhanden
    output reg          los,                    // de textuur kan het doel en de Z-buffer niet raken: draws mogen elkaar overlappen
    // instellingen (spr-registers), stabiel tijdens een draw
    input  wire  [31:0] sbase, sm, smask, stride, dbase, dm, dfmt, pmask, pat, pmode, patoff, scx, scy, zbase, ditoff,
    input  wire  [31:0] bg, mistk, dstk, ck, contrast, cm, drempel,
    input  wire [255:0] pal,                    // spr 32-39, spr 32 in de hoogste bits
    // terug naar de toestand
    output wire         pat_we,
    output wire  [4:0]  pat_d,
    output wire         raak,                   // PickHit
    // geheugen: lezen geeft later één ack, op volgorde, en er mag meer tegelijk onderweg zijn; schrijven geeft geen ack
    input  wire         m_vrij,                 // geen oudere leesactie van een ander onderweg
    output wire         m_req, m_we,
    output wire  [31:0] m_addr,
    output wire  [7:0]  m_be,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt, m_ack,
    input  wire  [63:0] m_rdata,
    // wie er verder in het geheugen schrijft, voor de textuurcache (zie vrt_texcache in geheugen.sv)
    input  wire         sn_alles, sn_k, sn_e,
    input  wire  [31:3] sn_ka, sn_ea
);
    reg         r_open;                                      // een textuurwoord wordt gezocht of gelezen
    reg         r_zoek, r_haal;                              // r_zoek: antwoord van de cache; r_haal: moet uit het geheugen, nog niet aangevraagd
    // s = scissor en patroon, dan zo nodig de deling, i = texels uitgeven; daarna de rij
    reg         s_v, i_v;
    reg  signed [15:0] x, y;
    reg  [31:0] s_c, s_u, s_w, s_q;
    reg  [23:0] s_spec;
    reg  [7:0]  s_mist;
    reg  [15:0] s_z;
    reg         zovf, persp;
    reg  [10:0] i_x;
    reg  [3:0]  i_dit;
    reg  [31:0] i_c, u, w;
    reg  [23:0] i_spec;
    reg  [7:0]  i_mist;
    reg  [15:0] i_z;
    reg         i_tex;
    reg  [10:0] i_y;

    // ------------------------------------------------------------ rekenhulp
    function [7:0] d255(input [16:0] n);                     // afgerond op beneden; klopt voor n < 65535, daarboven niet nodig
        reg [17:0] t;
        begin t = {1'b0, n} + 18'd1 + {9'b0, n[16:8]}; d255 = t[15:8]; end
    endfunction
    function [7:0] plus(input [7:0] a, input [7:0] b);       // optellen met begrenzing
        reg [8:0] t;
        begin t = {1'b0, a} + {1'b0, b}; plus = t[8] ? 8'hFF : t[7:0]; end
    endfunction
    function [12:0] stap(input [2:0] f0, input [2:0] f1);    // regelbreedte in bytes [S] tabel 4.3a
        reg [12:0] p, r;
        begin
            case (f0)
                3'd1: p = 13'd256;  3'd2: p = 13'd512;  3'd3: p = 13'd1024;  3'd4: p = 13'd4;
                3'd5: p = 13'd768;  3'd6: p = 13'd576;  3'd7: p = 13'd1152;  default: p = 13'd0;
            endcase
            case (f1)
                3'd1: r = 13'd16;   3'd2: r = 13'd32;   3'd3: r = 13'd64;    3'd4: r = 13'd128;
                3'd5: r = 13'd1024; 3'd6: r = 13'd2048; 3'd7: r = 13'd4096;  default: r = 13'd0;
            endcase
            stap = p + r;
        end
    endfunction
    function [1:0] breedte(input [3:0] f);                   // log2 van de bytes per pixel
        breedte = (f == 4'hC) ? 2'd2 : (f == 4'h4 || f == 4'h5 || f == 4'h6 || f == 4'hD) ? 2'd1 : 2'd0;
    endfunction
    function heeft_rgb(input [3:0] f); heeft_rgb = f == 4'h4 || f == 4'h5 || f == 4'h6 || f == 4'hC; endfunction
    // n bits -> 8 bits: aangevuld met nullen (np) of herschaald met afronding [S] 4.1, 4.4
    function [7:0] b2(input [1:0] v, input np); b2 = np ? {v, 6'b0} : {4{v}}; endfunction
    function [7:0] b3(input [2:0] v, input np); b3 = np ? {v, 5'b0} : {v, v, v[2:1]}; endfunction
    function [7:0] b4(input [3:0] v, input np); b4 = np ? {v, 4'b0} : {v, v}; endfunction
    function [7:0] b5(input [4:0] v, input np);
        reg [13:0] t;
        begin t = v * 14'd527 + 14'd23; b5 = np ? {v, 3'b0} : t[13:6]; end
    endfunction
    function [7:0] b6(input [5:0] v, input np);
        reg [13:0] t;
        begin t = v * 14'd259 + 14'd33; b6 = np ? {v, 2'b0} : t[13:6]; end
    endfunction
    function [31:0] uitpak(input [31:0] p, input [3:0] f, input np, input bgr);
        reg [31:0] t;
        begin
            case (f)
                4'h1: t = bgr ? {8'hFF, b3(p[2:0], np), b3(p[5:3], np), b2(p[7:6], np)} : {8'hFF, b3(p[7:5], np), b3(p[4:2], np), b2(p[1:0], np)};
                4'h3: t = {p[7:0], 24'hFFFFFF};
                4'h4: t = {8'hFF, b5(p[15:11], np), b6(p[10:5], np), b5(p[4:0], np)};
                4'h5: t = {b4(p[15:12], np), b4(p[11:8], np), b4(p[7:4], np), b4(p[3:0], np)};
                4'h6: t = {{8{p[15]}}, b5(p[14:10], np), b5(p[9:5], np), b5(p[4:0], np)};
                4'hC: t = p;
                default: t = {8'hFF, {3{p[7:0]}}};
            endcase
            uitpak = (bgr && heeft_rgb(f)) ? {t[31:24], t[7:0], t[15:8], t[23:16]} : t;
        end
    endfunction
    function [31:0] inpak(input [31:0] k, input [3:0] f, input [3:0] dit, input bgr);
        reg [7:0] r, g, b, r3, g3, r5, r4, g4, bb4, b5a, g5, g6, bb2;
        begin
            r = (bgr && (heeft_rgb(f) || f == 4'h1)) ? k[7:0] : k[23:16];
            b = (bgr && (heeft_rgb(f) || f == 4'h1)) ? k[23:16] : k[7:0];
            g = k[15:8];
            r5 = plus(r, {5'b0, dit[3:1]}); g5 = plus(g, {5'b0, dit[3:1]}); b5a = plus(b, {5'b0, dit[3:1]});
            r4 = plus(r, {4'b0, dit}); g4 = plus(g, {4'b0, dit}); bb4 = plus(b, {4'b0, dit});
            r3 = plus((f == 4'h1 && bgr) ? b : r, {3'b0, dit, 1'b0}); g3 = plus(g, {3'b0, dit, 1'b0});
            bb2 = plus((f == 4'h1 && bgr) ? r : b, {2'b0, dit, 2'b0});
            g6 = plus(g, {6'b0, dit[3:2]});
            case (f)
                4'h1: inpak = bgr ? {24'b0, bb2[7:6], g3[7:5], r3[7:5]} : {24'b0, r3[7:5], g3[7:5], bb2[7:6]};
                4'h3: inpak = {24'b0, k[31:24]};
                4'h4: inpak = {16'b0, r5[7:3], g6[7:2], b5a[7:3]};
                4'h5: inpak = {16'b0, k[31:28], r4[7:4], g4[7:4], bb4[7:4]};
                4'h6: inpak = {16'b0, k[31], r5[7:3], g5[7:3], b5a[7:3]};
                4'hC: inpak = {k[31:24], r, g, b};
                default: inpak = {24'b0, k[23:16]};
            endcase
        end
    endfunction

    // ------------------------------------------------------------ scissor en patroon
    wire [11:0] sr = (scx[11:0] > 12'd2048) ? 12'd2048 : scx[11:0];
    wire [11:0] sb = (scy[11:0] > 12'd2048) ? 12'd2048 : scy[11:0];
    wire        binnen = !x[15] && !y[15] && x[14:0] >= {3'b0, scx[27:16]} && x[14:0] < {3'b0, sr} && y[14:0] >= {3'b0, scy[27:16]} && y[14:0] < {3'b0, sb};
    wire        fgb = !pmode[16] || pat[~patoff[4:0]];
    wire [2:0]  func = sm[6:4];
    wire        met_tex = func != 0 && fgb;
    wire        weg = !binnen || zovf || (!fgb && !pmode[17]);
    localparam DT = 32, ZB = 155;
    reg  [DT:0] d_vv;                                        // welke trappen bezet zijn
    wire        i_klaar;
    wire        d_uit = d_vv[DT] && (!i_v || i_klaar);
    wire        d_stap = !d_vv[DT] || d_uit;
    wire        s_deel = persp && func != 0;                 // geldt voor een hele draw, dus pixels halen elkaar niet in
    wire        s_door;                                      // s schuift door, naar de deling of meteen naar i
    assign s_door = s_v && (weg || (s_deel ? d_stap : !i_v || i_klaar));
    assign f_klaar = !s_v || s_door;
    assign pat_we = s_door && pmode[16];                     // telt ook buiten de scissor door
    assign pat_d = (patoff[4:0] != pmode[4:0]) ? patoff[4:0] + 5'd1 : 5'd0;

    // ------------------------------------------------------------ rij tussen voor en achter; de textuur komt later binnen
    localparam RB = 151;
    (* ramstyle = "MLAB, no_rw_check" *) reg  [RB-1:0] rij [0:7];   // niet in blok-RAM: die is te traag voor het zoeken erachter
    reg  [31:0] res [0:7];
    reg  [7:0]  res_ok;
    reg  [2:0]  rp, wp;
    reg  [3:0]  aantal;
    wire        haal;
    wire        leeg;                                        // geen enkele pixel meer in de pijplijn; de woorden kunnen nog weg moeten
    wire [1:0]  lb = breedte(dfmt[3:0]);
    reg  [23:0] i_zr, i_dr;
    wire [23:0] zr_nu = y[10:0] * stap(stride[18:16], stride[22:20]), dr_nu = y[10:0] * stap(stride[10:8], stride[14:12]);

    // Uiterste adressen van textuur, doel en Z-buffer volgens maskers en scissor. Drie cycli na een wijziging geldig; de eerste draw daarna
    // begint altijd met een lege pijplijn, dus dat is op tijd. Een som die over 32 bits heen gaat telt als niet los.
    // De grens moet krap zijn: in vQuake op 640x480 ligt de opzoektabel voor de texturen direct achter het beeld.
    reg         zelfde;
    reg  [32:0] t_eind, d_eind, z_eind;
    reg  [11:0] sb1;                                         // laatste regel die nog binnen de scissor valt
    always @(posedge clk) begin
        sb1 <= sb == 0 ? 12'd0 : sb - 12'd1;
        t_eind <= {1'b0, sbase} + smask[26:16] * stap(stride[2:0], stride[6:4]) + {20'b0, smask[10:0], 2'b0} + 33'd20;
        d_eind <= {1'b0, dbase} + sb1 * stap(stride[10:8], stride[14:12]) + ({21'b0, sr} << lb) + 33'd8;
        z_eind <= {1'b0, zbase} + sb1 * stap(stride[18:16], stride[22:20]) + {20'b0, sr, 1'b0} + 33'd8;
        los <= zelfde || !t_eind[32] && !d_eind[32] && (t_eind[31:0] <= {dbase[31:3], 3'b0} || d_eind[31:0] <= {sbase[31:3], 3'b0}) &&
               (!dm[16] || (!z_eind[32] && (t_eind[31:0] <= {zbase[31:3], 3'b0} || z_eind[31:0] <= {sbase[31:3], 3'b0})));
    end

    reg  [3:0]  dit0;
    wire [1:0]  dx = x[1:0] + ditoff[1:0], dy = y[1:0] + ditoff[5:4];
    always @* case ({dy, dx})                                // dithermatrix [S] 4.8
        4'h0: dit0 = 0;   4'h1: dit0 = 12;  4'h2: dit0 = 3;   4'h3: dit0 = 15;
        4'h4: dit0 = 7;   4'h5: dit0 = 11;  4'h6: dit0 = 4;   4'h7: dit0 = 8;
        4'h8: dit0 = 13;  4'h9: dit0 = 1;   4'hA: dit0 = 14;  4'hB: dit0 = 2;
        4'hC: dit0 = 10;  4'hD: dit0 = 6;   4'hE: dit0 = 9;   default: dit0 = 5;
    endcase

    wire [154:0] s_zij = {y[10:0], x[10:0], dit0, fgb ? s_c : bg, s_spec, s_mist, s_z, met_tex, zr_nu, dr_nu};       // [A] BGColor vervangt alles

    // ------------------------------------------------------------ deling door Q: 32 trappen, U en V tegelijk, één pixel per cyclus
    // Quotiënt = |U| * 2^24 / |Q|. Past het niet in 32 bits, dan is de uitkomst toch begrensd. Anders is de rest aan het begin |U| >> 8 en
    // volgen de laagste 8 bits en 24 nullen. Alle trappen staan stil als het laatste resultaat niet weg kan.
    reg  [31:0] d_ur [0:DT], d_un [0:DT], d_wr [0:DT], d_wn [0:DT], d_q [0:DT];
    reg  [3:0]  d_s [0:DT];                                  // {U past niet, V past niet, teken U, teken V}
    reg  [ZB-1:0] zij [0:DT];                                // de rest van de pixel loopt mee in een ringbuffer
    reg  [5:0]  zp;
    wire [31:0] ua = s_u[31] ? -s_u : s_u, wab = s_w[31] ? -s_w : s_w, qa = (s_q == 0) ? 32'd1 : s_q[31] ? -s_q : s_q;
    function [63:0] trap(input [31:0] r, input [31:0] n, input [31:0] d);   // één bit: {rest, teller en quotiënt}
        reg [32:0] t, v;
        begin t = {r, n[31]}; v = t - {1'b0, d}; trap = (t >= {1'b0, d}) ? {v[31:0], n[30:0], 1'b1} : {t[31:0], n[30:0], 1'b0}; end
    endfunction
    function [31:0] afrond(input [31:0] n, input rest, input vol, input neg);   // naar beneden afgerond en begrensd op 32 bits
        reg [32:0] t;
        begin
            t = {1'b0, n} + {32'b0, neg && rest};
            if (neg) afrond = (vol || t >= 33'h080000000) ? 32'h80000000 : -t[31:0];
            else     afrond = (vol || t > 33'h07FFFFFFF) ? 32'h7FFFFFFF : t[31:0];
        end
    endfunction
    integer dt;
    always @(posedge clk) begin
        if (d_stap) begin
            d_vv <= {d_vv[DT-1:0], s_door && !weg && s_deel};
            d_ur[0] <= {8'b0, ua[31:8]}; d_un[0] <= {ua[7:0], 24'b0}; d_wr[0] <= {8'b0, wab[31:8]}; d_wn[0] <= {wab[7:0], 24'b0}; d_q[0] <= qa;
            d_s[0] <= {{8'b0, ua[31:8]} >= qa, {8'b0, wab[31:8]} >= qa, s_u[31] ^ s_q[31], s_w[31] ^ s_q[31]};
            for (dt = 0; dt < DT; dt = dt + 1) if (d_vv[dt]) begin     // lege trappen staan stil
                {d_ur[dt + 1], d_un[dt + 1]} <= trap(d_ur[dt], d_un[dt], d_q[dt]);
                {d_wr[dt + 1], d_wn[dt + 1]} <= trap(d_wr[dt], d_wn[dt], d_q[dt]);
                d_q[dt + 1] <= d_q[dt]; d_s[dt + 1] <= d_s[dt];
            end
            zij[zp] <= s_zij; zp <= (zp == DT) ? 6'd0 : zp + 6'd1;
        end
        if (rst) begin d_vv <= 0; zp <= 0; end
    end

    // ------------------------------------------------------------ textuur: a coördinaat, b rij, c adres, d bytes, p palet, e kleur
    wire        bilin = sm[7];
    wire [3:0]  tf = (sm[3:0] == 0) ? dfmt[3:0] : sm[3:0];
    wire        vier = tf >= 4'h8 && tf <= 4'hA;             // 4 bits per texel via Tex4Pal
    wire        yuvt = tf == 4'hD;
    wire [1:0]  tlb = yuvt ? 2'd2 : breedte(tf);             // log2 van de bytes per leesactie
    wire [3:0]  pf = !vier ? tf : (tf == 4'h8) ? 4'h4 : (tf == 4'h9) ? 4'h5 : 4'h6;
    // Bron en doel op dezelfde plaats met dezelfde regelbreedte: vQuake rekt zo onder water zijn beeld uit, een lijn per regel. Dan telt de regel:
    // alleen een texel uit een regel waar nog punten naar onderweg kunnen zijn, moet wachten tot alles geschreven is.
    reg         regels;                                      // regels: de regelcontrole staat aan
    wire [12:0] st_t = stap(stride[2:0], stride[6:4]);
    always @(posedge clk) begin
        zelfde <= sbase == dbase && st_t == stap(stride[10:8], stride[14:12]) && !sm[10] && !dm[16] && !vier && !yuvt &&
                  (({2'b0, smask[10:0]} + 13'd1) << tlb) <= st_t && ({1'b0, sr} << lb) <= st_t;
        regels <= zelfde;
    end
    reg         r_v, i_bots;                                 // er zijn punten onderweg, tussen de regels r_min en r_max
    reg  [10:0] r_min, r_max, i_r0, i_r1;
    reg  [1:0]  i_t;                                         // regel uitrekenen, vergelijken, klaar
    reg  [1:0]  r_stil;
    wire        achter;                                      // na trap i is alles leeg
    wire        i_mag = !regels || !i_tex || (i_t == 2'd2 && !i_bots);
    wire        r_leeg = r_stil == 2'd3 && r_v;              // vier cycli stil: ook de textuurcache weet dan van alle schrijfacties

    reg  [2:0]  tn;                                          // volgende texel
    wire        t_door;
    wire        plek = aantal != 4'd8 || haal;
    wire        t_uit = i_v && i_tex && plek && i_mag;
    assign i_klaar = i_v && plek && i_mag && (!i_tex || (t_door && tn == (bilin ? 3'd3 : 3'd0)));
    wire signed [16:0] tu = {u[31], u[31:16]} + {16'b0, tn[0]}, tw = {w[31], w[31:16]} + {16'b0, tn[1]};
    wire signed [16:0] ku = sm[10] ? tw : tu, kw = sm[10] ? tu : tw;                    // SwapUV
    function [10:0] vouw(input signed [16:0] k, input [10:0] mk, input klem);           // begrenzen of herhalen [S] 4.2
        vouw = !klem ? k[10:0] & mk : k[16] ? 11'd0 : (k[15:0] > {5'b0, mk}) ? mk : k[10:0];
    endfunction
    reg         a_v, b_v, c_v, d_v, p_v, e_v;
    reg  [20:0] a_n, b_n, c_n, d_n, p_n, e_n;                // {plaats in de rij, breuk van U, breuk van V, texelnummer}
    reg  [10:0] a_u, a_w, b_u;
    reg  [23:0] b_rij;
    reg         b_l, c_l, c_o, d_o;                          // laagste bit van de rij en van u
    reg  [31:0] c_a, d_d, p_d;
    reg         p_leeg;
    reg  [31:0] e_t;
    reg  [28:0] t_tag [0:3];
    reg  [63:0] t_d [0:3];
    reg  [3:0]  t_ok;
    wire [28:0] c_w0 = c_a[31:3], c_w1 = c_a[31:3] + 29'd1;
    wire [1:0]  c_i0 = {c_l, c_a[3]}, c_i1 = {c_l, !c_a[3]};
    wire        c_twee = ({1'b0, c_a[2:0]} + (4'd1 << tlb)) > 4'd8;
    wire        mis0 = !(t_ok[c_i0] && t_tag[c_i0] == c_w0);
    wire        mis1 = c_twee && !(t_ok[c_i1] && t_tag[c_i1] == c_w1);
    assign t_door = !c_v || (!mis0 && !mis1 && !r_open);
    wire [127:0] c_b = {t_d[c_i0], t_d[c_i1]} << {c_a[2:0], 3'b0};
    wire [15:0] pk [0:15];
    genvar g;
    generate for (g = 0; g < 16; g = g + 1) begin : palet assign pk[g] = pal[16 * (15 - g) +: 16]; end endgenerate
    wire [3:0]  ix = d_o ? d_d[27:24] : d_d[31:28];          // [A] linker texel in de hoge helft
    wire [7:0]  yy = d_o ? d_d[15:8] : d_d[31:24];
    wire [31:0] d_px = yuvt ? {yy, d_d[23:16], yy, d_d[7:0]} : (tlb == 2) ? d_d : (tlb == 1) ? {2{d_d[31:16]}} : {4{d_d[31:24]}};
    wire [31:0] yuv_t = sm[13] ? {8'hFF, p_d[7:0], p_d[15:8], p_d[23:16]} : {8'hFF, p_d[23:16], p_d[15:8], p_d[7:0]};
    wire [8:0]  fu = {1'b0, e_n[17:10]}, fw = {1'b0, e_n[9:2]};
    wire [8:0]  gu = !bilin ? (e_n[0] ? 9'd0 : 9'd256) : e_n[0] ? fu : 9'd256 - fu;
    wire [8:0]  gw = !bilin ? 9'd256 : e_n[1] ? fw : 9'd256 - fw;
    wire [16:0] gewicht = gu * gw;                           // de vier gewichten zijn samen 65536
    reg  [24:0] som [0:3];
    reg         t_af;
    reg  [2:0]  t_nr;

    // ------------------------------------------------------------ Z vooruit ophalen, voor elke pixel in de rij
    wire [2:0]  zm = dm[14:12];
    wire        z_lees = zm != 0 && zm != 3'd7, z_nodig = zm != 3'd7 && (z_lees || dm[16]);
    reg  [2:0]  vp;                                          // volgende pixel die zijn Z-woord nog moet aanvragen
    reg  [3:0]  v_n;                                         // zoveel pixels in de rij moeten dat nog
    reg  [2:0]  zl [0:7];                                    // plaats van het Z-woord
    wire        zk_kan;
    wire [2:0]  zk_n;
    wire        zk_v = v_n != 0 && z_nodig;
    wire [31:0] vp_za = rij[vp][RB-1 -: 32];

    // ------------------------------------------------------------ textuurfunctie: k0 vermenigvuldigen, k1 optellen
    localparam QB = 154;                                     // {plaats Z, za, da, xl, dither, spec, mist, z, met textuur}
    reg         k0_v, k1_v, q_v;
    reg  [QB-33:0] k0, k1, q;
    reg  [31:0] k0_c, k1_c, k0_t, c;
    reg  [15:0] k_p0 [0:3];
    reg  [15:0] k_p1 [0:3];
    wire        met_k = func > 3'd1;
    wire        q_door;
    wire        q_stap = !q_v || q_door;
    wire [RB-1:0] kop = rij[rp];
    wire [31:0] kop_c = kop[80:49];
    wire [QB-33:0] kop_q = {zl[rp], kop[RB-1:81], kop[48:0]};
    assign haal = aantal != 0 && res_ok[rp] && (!z_nodig || v_n != aantal) && q_stap;
    wire [31:0] km0 = (func == 3'd2) ? {4{~k0_t[31:24]}} : k0_t, km1 = (func == 3'd2) ? {4{k0_t[31:24]}} : 32'd0;

    // ------------------------------------------------------------ q: TranspReject, Z, specular en een plaats voor het doel
    wire [2:0]  q_zn, q_dn;
    wire [31:0] q_za, q_da;
    wire [1:0]  q_xl;
    wire [3:0]  q_dit;
    wire [23:0] spec;
    wire [7:0]  mist;
    wire [15:0] z;
    wire        q_tex;
    assign {q_zn, q_za, q_da, q_xl, q_dit, spec, mist, z, q_tex} = q;
    wire        z_vol, d_kan;
    wire [63:0] z_d;
    wire [15:0] zo = z_d[16 * (2'd3 - q_za[2:1]) +: 16];
    reg         zgoed;
    always @* case (zm)
        3'd0: zgoed = 1;       3'd1: zgoed = z < zo;   3'd2: zgoed = z == zo;  3'd3: zgoed = z <= zo;
        3'd4: zgoed = z > zo;  3'd5: zgoed = z != zo;  3'd6: zgoed = z >= zo;  default: zgoed = 0;
    endcase
    wire        q_weg = dm[25] && c[31:24] <= drempel[7:0];
    wire        q_wacht = z_lees && !z_vol;
    wire        q_pas = q_v && !q_weg && !q_wacht && zgoed;
    reg  [3:0]  a2;                                          // pixels in de tweede rij
    reg         s0_v, s1_v;
    wire        ruimte = a2 + {3'b0, s0_v} + {3'b0, s1_v} < 4'd8;
    wire        q_neem = q_pas && ruimte;                    // vraagt een plaats voor het doel
    assign q_door = q_v && (q_weg || (!q_wacht && !zgoed) || (q_neem && d_kan));
    wire        z_schr = q_pas && q_door && dm[16];
    reg  [31:0] cg;                                          // na specular
    integer kg;
    always @* begin
        cg = c;
        if (sm[17]) for (kg = 0; kg < 3; kg = kg + 1) cg[8 * kg +: 8] = plus(c[8 * kg +: 8], spec[8 * kg +: 8]);
    end

    // ------------------------------------------------------------ s: YUV of mist, dan de tweede rij
    localparam SB = 12;                                      // {plaats doel, da[2:0], xl, dither}
    wire        met_s = dm[18] || dm[21];
    reg  [SB-1:0] s0, s1;
    reg  [31:0] s0_k, s1_k;
    reg  [7:0]  s0_m;
    reg  [15:0] s_p0 [0:2];
    reg  [15:0] s_p1 [0:2];
    reg  [31:0] s1_uit;
    reg  [SB+31:0] rij2 [0:7];
    reg  [2:0]  rp2, wp2;
    wire        r2_in = met_s ? s1_v : q_pas && q_door;
    wire        r2_uit;

    // ------------------------------------------------------------ b: blending. oud = DstColor als 8888; fs, fd = blendfactoren
    reg         m0_v, m1_v, m2_v, m3_v, m4_v;
    reg  [SB-1:0] m0, m1, m2, m3, m4;
    reg  [31:0] m0_c, m1_c, m3_c, m0_r, m1_r, m2_r, m3_r, m4_r, px, oud, fs, fd;
    reg  [15:0] p0 [0:3];
    reg  [15:0] p1 [0:3];
    function [7:0] factor(input [3:0] fn, input [7:0] eigen, input [7:0] ander, input [7:0] s_a, input [7:0] d_a, input is_a);  // [S] tabel 4.4
        reg [7:0] f;
        begin
            case (fn[3:1])
                3'd0: f = ander;
                3'd1: f = s_a;
                3'd2: f = d_a;
                3'd3: f = 8'd0;
                3'd4: f = is_a ? 8'd255 : (s_a < ~d_a) ? s_a : ~d_a;
                3'd5: f = eigen;
                default: f = 8'd255;
            endcase
            factor = (fn[0] && fn[3:1] < 3'd6) ? ~f : f;
        end
    endfunction
    wire        addsgn = dm[7:4] == 4'd15 || dm[11:8] == 4'd15;
    reg  signed [10:0] ms;
    reg  [31:0] gemengd;
    integer k;
    always @* for (k = 0; k < 4; k = k + 1) begin
        ms = $signed({3'b0, d255({1'b0, p0[k]} + 17'd127)}) + $signed({3'b0, d255({1'b0, p1[k]} + 17'd127)}) - (addsgn ? 11'sd128 : 11'sd0);
        gemengd[8 * k +: 8] = ms[10] ? 8'd0 : (ms > 11'sd255) ? 8'd255 : ms[7:0];
    end
    function [7:0] som2(input [15:0] a, input [15:0] b); som2 = d255({1'b0, a} + {1'b0, b} + 17'd127); endfunction

    // ------------------------------------------------------------ YUV2RGB [S] 4.15
    reg  signed [19:0] ysc;
    reg  signed [18:0] yr, ygr, yb;
    wire signed [8:0]  cr = $signed({1'b0, s0_k[23:16]}) - 9'sd128, cb = $signed({1'b0, s0_k[7:0]}) - 9'sd128;
    wire signed [9:0]  yz = $signed({2'b0, s0_k[15:8]}) - $signed({2'b0, mistk[15:8]});
    wire signed [9:0]  kk = {2'b01, contrast[7:0]};
    function [7:0] yuvk(input signed [20:0] v);
        yuvk = v[20] ? 8'd0 : (v >= 21'sd65280) ? 8'd255 : d255({1'b0, v[15:0]});
    endfunction

    always @* begin
        s1_uit = s1_k;
        if (dm[18]) begin
            s1_uit[23:16] = yuvk({ysc[19], ysc} + {{2{yr[18]}}, yr} + 21'sd128);
            s1_uit[15:8]  = yuvk({ysc[19], ysc} + {{2{ygr[18]}}, ygr} + 21'sd128);
            s1_uit[7:0]   = yuvk({ysc[19], ysc} + {{2{yb[18]}}, yb} + 21'sd128);
        end else begin
            s1_uit[23:16] = som2(s_p0[2], s_p1[2]); s1_uit[15:8] = som2(s_p0[1], s_p1[1]); s1_uit[7:0] = som2(s_p0[0], s_p1[0]);
        end
    end

    // ------------------------------------------------------------ doel en uitvoer
    wire        nord = dm[23], meng = dm[19] && !dm[18];
    wire [3:0]  alu = dm[3:0];
    wire        rop_oud = alu[3] != alu[2] || alu[1] != alu[0];
    wire        lees_d = (!nord && (meng || rop_oud)) || pmask != 32'hFFFFFFFF;
    function [31:0] kies(input [63:0] d, input [2:0] a, input [1:0] l);
        kies = (l == 2) ? (a[2] ? d[31:0] : d[63:32]) : (l == 1) ? {16'b0, d[16 * (2'd3 - a[2:1]) +: 16]} : {24'b0, d[8 * (3'd7 - a) +: 8]};
    endfunction
    wire [SB-1:0] h_s = rij2[rp2][SB+31:32];
    wire [31:0] h_c = rij2[rp2][31:0];
    wire        d_vol;
    wire [63:0] d_oud;
    // dezelfde pixel is nog onderweg: wachten tot hij geschreven is
    wire        botst = (m0_v && m0[11:6] == h_s[11:6]) || (m1_v && m1[11:6] == h_s[11:6]) || (m2_v && m2[11:6] == h_s[11:6]) ||
                        (m3_v && m3[11:6] == h_s[11:6]) || (m4_v && m4[11:6] == h_s[11:6]);
    assign r2_uit = a2 != 0 && (!lees_d || (d_vol && !botst));
    wire [31:0] h_r = lees_d ? kies(d_oud, h_s[8:6], lb) : 32'd0;
    wire [31:0] dstc = nord ? dstk : uitpak(m0_r, dfmt[3:0], dm[22], dm[24]);       // DstColor
    wire [31:0] rd = nord ? inpak(dstk, dfmt[3:0], 4'd0, dm[24]) : m4_r;
    wire [1:0]  xl = m4[5:4];
    wire [31:0] pm = (lb == 2) ? pmask : (lb == 1) ? {2{xl[0] ? pmask[15:0] : pmask[31:16]}} : {4{pmask[8 * (2'd3 - xl) +: 8]}};
    reg  [31:0] ro;
    integer i;
    always @* for (i = 0; i < 32; i = i + 1) ro[i] = pm[i] ? alu[{px[i], rd[i]}] : m4_r[i];
    wire [63:0] uitd = (lb == 2) ? {2{ro}} : (lb == 1) ? {4{ro[15:0]}} : {8{ro[7:0]}};
    wire [7:0]  uitb = (lb == 2) ? 8'hF0 >> m4[8:6] : (lb == 1) ? 8'hC0 >> m4[8:6] : 8'h80 >> m4[8:6];
    assign raak = m4_v;

    // ------------------------------------------------------------ geheugen
    wire        zl_req, zs_req, zs_nu, zw_rust, dl_req, ds_req, ds_nu, dw_rust;
    wire [28:0] zl_a, zs_a, dl_a, ds_a;
    wire [2:0]  zl_n, dl_n;
    wire [7:0]  zs_be, ds_be;
    wire [63:0] zs_d, ds_d;
    reg  [4:0]  weg_rij [0:7];                               // voor wie de leesacties onderweg zijn: {soort, plaats}
    reg  [2:0]  w_rp, w_wp;
    reg  [3:0]  w_n;
    wire [2:0]  keus;
    localparam TEX = 2'd0, ZET = 2'd1, DOEL = 2'd2;
    wire        terug = m_ack && w_n != 0;
    wire [1:0]  terug_s = weg_rij[w_rp][4:3];
    wire [2:0]  terug_n = weg_rij[w_rp][2:0];
    wire        t_ack = terug && terug_s == TEX;
    assign leeg = !s_v && d_vv == 0 && !i_v && aantal == 0 && !k0_v && !k1_v && !q_v && !s0_v && !s1_v && a2 == 0 && !m0_v && !m1_v && !m2_v && !m3_v && !m4_v;
    assign achter = aantal == 0 && !a_v && !b_v && !c_v && !k0_v && !k1_v && !q_v && !s0_v && !s1_v && a2 == 0 && !m0_v && !m1_v && !m2_v && !m3_v && !m4_v;
    wire        leeg_w = leeg || (achter && i_v && !i_mag);  // een wachtende texel: schrijf alles weg
    assign rust = leeg && zw_rust && dw_rust && w_n == 0;
    vrt_woorden zet (
        .clk(clk), .rst(rst), .wis(rust), .leeg(leeg_w), .v(zk_v), .v_a(vp_za[31:3]), .v_lees(z_lees), .kan(zk_kan), .v_n(zk_n), .neem(zk_v && zk_kan),
        .g_n(q_zn), .g_vol(z_vol), .g_d(z_d), .los(q_door && z_nodig), .los_n(q_zn), .schr(z_schr), .schr_be(8'hC0 >> {q_za[2:1], 1'b0}), .schr_d({4{z}}),
        .l_req(zl_req), .l_a(zl_a), .l_n(zl_n), .l_gnt(m_gnt && keus == 3'd3), .rv(terug && terug_s == ZET), .rv_n(terug_n), .rv_d(m_rdata),
        .s_req(zs_req), .s_nu(zs_nu), .s_a(zs_a), .s_be(zs_be), .s_d(zs_d), .s_gnt(m_gnt && keus == 3'd1), .rust(zw_rust));
    vrt_woorden doel (
        .clk(clk), .rst(rst), .wis(rust), .leeg(leeg_w), .v(q_neem), .v_a(q_da[31:3]), .v_lees(lees_d), .kan(d_kan), .v_n(q_dn), .neem(q_neem && d_kan),
        .g_n(h_s[11:9]), .g_vol(d_vol), .g_d(d_oud), .los(m4_v), .los_n(m4[11:9]), .schr(m4_v), .schr_be(uitb), .schr_d(uitd),
        .l_req(dl_req), .l_a(dl_a), .l_n(dl_n), .l_gnt(m_gnt && keus == 3'd2), .rv(terug && terug_s == DOEL), .rv_n(terug_n), .rv_d(m_rdata),
        .s_req(ds_req), .s_nu(ds_nu), .s_a(ds_a), .s_be(ds_be), .s_d(ds_d), .s_gnt(m_gnt && keus == 3'd0), .rust(dw_rust));
    wire        t_zoek = c_v && (mis0 || mis1) && !r_open;
    wire        tc_raak;
    wire [31:3] tc_a;
    wire [63:0] tc_q;
    wire        l_tex = r_haal;
    // De vier woorden hierboven blijven over draws heen staan, behalve als er intussen in geschreven is: dan vervallen ze bij de volgende draw.
    // Ook een schrijfactie van net voor het zoeken telt mee, want die kan in de cache nog niet verwerkt zijn.
    reg  [3:0]  t_vuil;
    reg  [2:0]  h_k, h_e, h_alles;
    reg  [31:3] h_ka [0:2];
    reg  [31:3] h_ea [0:2];
    wire [31:3] zoek_a = mis0 ? c_w0 : c_w1;
    reg         z_vuil;
    integer     hn;
    always @* begin
        z_vuil = sn_alles || h_alles != 0 || (sn_k && sn_ka == zoek_a) || (sn_e && sn_ea == zoek_a);
        for (hn = 0; hn < 3; hn = hn + 1) z_vuil = z_vuil || (h_k[hn] && h_ka[hn] == zoek_a) || (h_e[hn] && h_ea[hn] == zoek_a);
    end
    integer     hm;
    always @(posedge clk) begin
        h_k <= {h_k[1:0], sn_k && !rst}; h_e <= {h_e[1:0], sn_e && !rst}; h_alles <= {h_alles[1:0], sn_alles || rst};
        h_ka[0] <= sn_ka; h_ka[1] <= h_ka[0]; h_ka[2] <= h_ka[1];
        h_ea[0] <= sn_ea; h_ea[1] <= h_ea[0]; h_ea[2] <= h_ea[1];
        for (hm = 0; hm < 4; hm = hm + 1)
            if (sn_alles || (sn_k && sn_ka == t_tag[hm]) || (sn_e && sn_ea == t_tag[hm])) t_vuil[hm] <= 1;
        if (t_zoek) t_vuil[mis0 ? c_i0 : c_i1] <= z_vuil;
    end
    vrt_texcache texc (.clk(clk), .rst(rst), .alles(sn_alles), .k_schr(sn_k), .k_a(sn_ka), .e_schr(sn_e), .e_a(sn_ea),
        .zoek(t_zoek), .zoek_a(mis0 ? c_w0 : c_w1), .raak(tc_raak), .q(tc_q), .vol(t_ack), .vol_d(m_rdata), .za(tc_a));
    // volgorde [A]: dringend schrijven, doel lezen, Z lezen, textuur
    assign keus = (ds_req && ds_nu) ? 3'd0 : (zs_req && zs_nu) ? 3'd1 : dl_req ? 3'd2 : zl_req ? 3'd3 : l_tex ? 3'd4 : 3'd7;
    wire        m_tex = keus == 3'd4;
    assign m_we = keus < 3'd2;
    assign m_req = keus != 3'd7 && m_vrij && (m_we || w_n != 4'd8);
    assign m_addr = {(keus == 3'd0) ? ds_a : (keus == 3'd1) ? zs_a : (keus == 3'd2) ? dl_a : (keus == 3'd3) ? zl_a : tc_a, 3'b0};
    assign m_be = (keus == 3'd0) ? ds_be : (keus == 3'd1) ? zs_be : 8'hFF;
    assign m_wdata = (keus == 3'd0) ? ds_d : zs_d;
    reg  [1:0]  r_i;
    integer j;
    always @(posedge clk) begin
        // s -> i
        if (f_v && f_klaar) begin
            x <= f_x; y <= f_y; s_c <= f_col; s_spec <= f_spec; s_mist <= f_mist; s_z <= f_z; zovf <= f_zovf; persp <= f_persp;
            s_u <= f_u; s_w <= f_w; s_q <= f_q;
        end
        s_v <= (f_v && f_klaar) || (s_v && !s_door);
        if (d_uit || (s_door && !weg && !s_deel)) begin
            {i_y, i_x, i_dit, i_c, i_spec, i_mist, i_z, i_tex, i_zr, i_dr} <= d_uit ? zij[zp] : s_zij; tn <= 0;
            u <= d_uit ? afrond(d_un[DT], d_ur[DT] != 0, d_s[DT][3], d_s[DT][1]) : s_u;
            w <= d_uit ? afrond(d_wn[DT], d_wr[DT] != 0, d_s[DT][2], d_s[DT][0]) : s_w;
        end else if (t_uit && t_door) tn <= tn + 3'd1;
        i_v <= d_uit || (s_door && !weg && !s_deel) || (i_v && !i_klaar);
        // i -> rij
        if (i_klaar) begin
            rij[wp] <= {zbase + {8'b0, i_zr} + {20'b0, i_x, 1'b0}, dbase + {8'b0, i_dr} + ({21'b0, i_x} << lb), i_x[1:0], i_dit, i_c, i_spec, i_mist, i_z, i_tex};
            wp <= wp + 3'd1; res_ok[wp] <= !i_tex;
        end
        if (t_af) begin res[t_nr] <= {som[3][23:16], som[2][23:16], som[1][23:16], som[0][23:16]}; res_ok[t_nr] <= 1; end
        if (haal) rp <= rp + 3'd1;
        aantal <= aantal + {3'b0, i_klaar} - {3'b0, haal};
        // regelcontrole
        i_r0 <= vouw({w[31], w[31:16]}, smask[26:16], sm[16]); i_r1 <= bilin ? vouw({w[31], w[31:16]} + 17'sd1, smask[26:16], sm[16]) : vouw({w[31], w[31:16]}, smask[26:16], sm[16]);
        i_t <= (!i_v || i_klaar) ? 2'd0 : (i_t == 2'd2) ? 2'd2 : i_t + 2'd1;
        i_bots <= r_v && !r_leeg && (i_t == 2'd1 || i_bots) && ((i_r0 >= r_min && i_r0 <= r_max) || (i_r1 >= r_min && i_r1 <= r_max));
        r_stil <= (!achter || !zw_rust || !dw_rust || w_n != 0 || (i_v && i_mag)) ? 2'd0 : (r_stil == 2'd3) ? 2'd3 : r_stil + 2'd1;
        if (i_klaar) begin
            r_v <= 1; r_min <= (r_v && !r_leeg && r_min < i_y) ? r_min : i_y; r_max <= (r_v && !r_leeg && r_max > i_y) ? r_max : i_y;
        end else if (r_leeg) r_v <= 0;
        // textuurtrappen
        if (t_door) begin
            a_v <= t_uit; a_n <= {wp, u[15:8], w[15:8], tn[1:0]};
            a_u <= vouw(ku, smask[10:0], sm[15]); a_w <= vouw(kw, smask[26:16], sm[16]);
            b_v <= a_v; b_n <= a_n; b_u <= a_u; b_l <= a_w[0]; b_rij <= a_w * stap(stride[2:0], stride[6:4]);
            c_v <= b_v; c_n <= b_n; c_l <= b_l; c_o <= b_u[0];
            c_a <= sbase + {8'b0, b_rij} + (vier ? {22'b0, b_u[10:1]} : yuvt ? {20'b0, b_u[10:1], 2'b0} : {21'b0, b_u} << tlb);
        end
        d_v <= c_v && t_door; d_n <= c_n; d_o <= c_o; d_d <= c_b[127:96];
        p_v <= d_v; p_n <= d_n; p_d <= vier ? {16'b0, pk[ix]} : d_px;
        p_leeg <= sm[11] && !vier && ((d_px ^ ck) & cm) == 0;                          // ChromaKey [S] 4.14
        e_v <= p_v; e_n <= p_n;
        e_t <= p_leeg ? (sm[14] ? 32'h00801080 : 32'd0) : yuvt ? yuv_t : uitpak(p_d, pf, sm[9], sm[13]);
        t_af <= e_v && e_n[1:0] == (bilin ? 2'd3 : 2'd0); t_nr <= e_n[20:18];
        if (e_v) for (j = 0; j < 4; j = j + 1) som[j] <= (e_n[1:0] == 0 ? 25'd0 : som[j]) + e_t[8 * j +: 8] * gewicht;
        if (t_ack || (r_zoek && tc_raak)) t_d[r_i] <= t_ack ? m_rdata : tc_q;
        if (t_zoek) begin
            r_i <= mis0 ? c_i0 : c_i1; t_ok[mis0 ? c_i0 : c_i1] <= 1; t_tag[mis0 ? c_i0 : c_i1] <= mis0 ? c_w0 : c_w1;
        end
        if (wis || r_leeg) for (j = 0; j < 4; j = j + 1) if (t_vuil[j]) t_ok[j] <= 0;
        r_zoek <= t_zoek;
        r_haal <= (r_zoek && !tc_raak) || (r_haal && !(m_gnt && m_tex));
        if (t_ack || (r_zoek && tc_raak)) r_open <= 0;
        if (t_zoek) r_open <= 1;
        if (m_gnt && !m_we) begin weg_rij[w_wp] <= {m_tex ? TEX : (keus == 3'd2) ? DOEL : ZET, (keus == 3'd2) ? dl_n : zl_n}; w_wp <= w_wp + 3'd1; end
        if (terug) w_rp <= w_rp + 3'd1;
        w_n <= w_n + {3'b0, m_gnt && !m_we} - {3'b0, terug};
        // Z aanvragen
        if (zk_v && zk_kan) begin zl[vp] <= zk_n; vp <= vp + 3'd1; end
        else if (haal && !z_nodig) vp <= vp + 3'd1;
        v_n <= v_n + {3'b0, i_klaar} - {3'b0, (zk_v && zk_kan) || (haal && !z_nodig)};
        // k en q
        if (q_stap) begin
            k0_v <= haal && met_k; k0 <= kop_q; k0_c <= kop_c; k0_t <= kop[0] ? res[rp] : 32'hFFFFFFFF;
            k1_v <= k0_v; k1 <= k0; k1_c <= k0_c;
            for (j = 0; j < 4; j = j + 1) begin
                k_p0[j] <= k0_c[8 * j +: 8] * km0[8 * j +: 8];
                k_p1[j] <= k0_t[8 * j +: 8] * km1[8 * j +: 8];
            end
            q_v <= met_k ? k1_v : haal;
            q <= met_k ? k1 : kop_q;
            c <= met_k ? k1_c : (kop[0] && func == 3'd1) ? res[rp] : kop_c;
            if (met_k && k1[0]) for (j = 0; j < 4; j = j + 1) if (j < 3 || func != 3'd2) c[8 * j +: 8] <= som2(k_p0[j], k_p1[j]);
        end
        // s en de tweede rij
        s0_v <= q_pas && q_door && met_s; s0 <= {q_dn, q_da[2:0], q_xl, q_dit}; s0_k <= cg; s0_m <= mist;
        s1_v <= s0_v; s1 <= s0; s1_k <= s0_k;
        for (j = 0; j < 3; j = j + 1) begin
            s_p0[j] <= s0_k[8 * j +: 8] * s0_m;
            s_p1[j] <= mistk[8 * j +: 8] * {~s0_m};
        end
        if (r2_in) begin rij2[wp2] <= met_s ? {s1, s1_uit} : {q_dn, q_da[2:0], q_xl, q_dit, cg}; wp2 <= wp2 + 3'd1; end
        if (r2_uit) rp2 <= rp2 + 3'd1;
        a2 <= a2 + {3'b0, r2_in} - {3'b0, r2_uit};
        // b
        m0_v <= r2_uit && meng; m0 <= h_s; m0_c <= h_c; m0_r <= h_r;
        m1_v <= m0_v; m1 <= m0; m1_c <= m0_c; m1_r <= m0_r; oud <= dstc;
        for (j = 0; j < 4; j = j + 1) begin
            fs[8 * j +: 8] <= factor(dm[7:4], m0_c[8 * j +: 8], dstc[8 * j +: 8], m0_c[31:24], dstc[31:24], j == 3);
            fd[8 * j +: 8] <= factor(dm[11:8], dstc[8 * j +: 8], m0_c[8 * j +: 8], m0_c[31:24], dstc[31:24], j == 3);
            p0[j] <= m1_c[8 * j +: 8] * fs[8 * j +: 8];
            p1[j] <= oud[8 * j +: 8] * fd[8 * j +: 8];
        end
        m2_v <= m1_v; m2 <= m1; m2_r <= m1_r;
        m3_v <= meng ? m2_v : r2_uit; m3 <= meng ? m2 : h_s; m3_r <= meng ? m2_r : h_r; m3_c <= meng ? gemengd : h_c;
        m4_v <= m3_v; m4 <= m3; m4_r <= m3_r; px <= inpak(m3_c, dfmt[3:0], dm[20] ? m3[3:0] : 4'd0, dm[24]);
        ysc <= kk * yz; yr <= cr * 11'sd407; ygr <= -(cr * 9'sd207) - cb * 8'sd100; yb <= cb * 11'sd515;

        if (rst) begin r_v <= 0; r_stil <= 0; i_t <= 0; i_bots <= 0; r_open <= 0; r_zoek <= 0; r_haal <= 0; k0_v <= 0; k1_v <= 0; q_v <= 0; s0_v <= 0; s1_v <= 0; m0_v <= 0; m1_v <= 0; m2_v <= 0; m3_v <= 0; m4_v <= 0; a2 <= 0; rp2 <= 0; wp2 <= 0;
            vp <= 0; v_n <= 0; w_n <= 0; w_rp <= 0; w_wp <= 0; a_v <= 0; b_v <= 0; c_v <= 0; d_v <= 0; p_v <= 0; e_v <= 0; t_af <= 0; t_ok <= 0; s_v <= 0; i_v <= 0; rp <= 0; wp <= 0; aantal <= 0; end
    end
endmodule

// Acht woorden van 8 bytes die een pixelpijplijn tegelijk open heeft. Elke pixel vraagt vooraf een plaats (v, neem) en geeft die na het
// schrijven weer vrij (los). Een woord blijft staan zolang er pixels naar wijzen. Is het gewijzigd en wijst niemand er meer naar, dan mag het
// naar het geheugen; het laatst gevraagde woord wacht daarmee, want daar komen meestal nog pixels bij.
module vrt_woorden (
    input  wire         clk, rst,
    input  wire         wis,                                 // alles vergeten; alleen bij rust
    input  wire         leeg,                                // er komen voorlopig geen pixels: alles wegschrijven
    input  wire         v,                                   // aanvraag
    input  wire  [31:3] v_a,
    input  wire         v_lees,                              // de oude inhoud is nodig; blijft gelijk zolang er pixels onderweg zijn
    output wire         kan,
    output wire  [2:0]  v_n,
    input  wire         neem,
    input  wire  [2:0]  g_n,                                 // gebruik
    output wire         g_vol,
    output wire  [63:0] g_d,
    input  wire         los, schr,
    input  wire  [2:0]  los_n,
    input  wire  [7:0]  schr_be,
    input  wire  [63:0] schr_d,
    output wire         l_req,                               // lezen, in volgorde van aanvragen
    output wire  [31:3] l_a,
    output wire  [2:0]  l_n,
    input  wire         l_gnt, rv,
    input  wire  [2:0]  rv_n,
    input  wire  [63:0] rv_d,
    output wire         s_req, s_nu,                         // schrijven; nu = gaat voor op lezen
    output wire  [31:3] s_a,
    output wire  [7:0]  s_be,
    output wire  [63:0] s_d,
    input  wire         s_gnt,
    output wire         rust
);
    localparam GROEP = 4;                                    // zoveel woorden klaar: in één keer wegschrijven [A]
    reg  [31:3] tag [0:7];
    reg  [63:0] d [0:7];
    reg  [7:0]  vuil [0:7];
    reg  [3:0]  wijst [0:7];                                 // aantal pixels dat dit woord nog nodig heeft; hoogstens 13
    reg  [7:0]  in_g, vol, moet;                             // in gebruik; inhoud aanwezig; nog aanvragen
    reg  [2:0]  nw, lp, laatst;                              // volgende plaats, volgende leesactie, laatst gevraagd
    reg         groep;
    reg         nood;                                        // vorige cyclus was er geen plaats; schrijven mag altijd als wijst 0 is
    reg  [7:0]  gelijk, vies, klaar;
    reg  [2:0]  r_n, s_n;
    reg  [3:0]  n_klaar;
    integer k, n;                                            // k voor het zoeken, n voor het geklokte deel
    always @* begin
        r_n = 0; s_n = 0; n_klaar = 0;
        for (k = 0; k < 8; k = k + 1) begin
            gelijk[k] = in_g[k] && tag[k] == v_a;
            vies[k] = vuil[k] != 0;
            if (gelijk[k]) r_n = r_n | k[2:0];
        end
        for (k = 7; k >= 0; k = k - 1) begin
            klaar[k] = vies[k] && wijst[k] == 0 && (k[2:0] != laatst || leeg || (nood && k[2:0] == nw));
            if (klaar[k]) s_n = k[2:0];
            n_klaar = n_klaar + {3'b0, klaar[k]};
        end
    end
    wire        raak = gelijk != 0;
    wire        vrij = !in_g[nw] || (vol[nw] && !vies[nw] && wijst[nw] == 0);
    assign kan = raak || vrij;
    assign v_n = raak ? r_n : nw;
    assign g_vol = vol[g_n];
    assign g_d = d[g_n];
    assign l_req = moet[lp];
    assign l_a = tag[lp];
    assign l_n = lp;
    assign s_req = klaar != 0;
    assign s_nu = groep || leeg || n_klaar >= GROEP || (nood && klaar[nw]);
    assign s_a = tag[s_n];
    assign s_be = vuil[s_n];
    assign s_d = d[s_n];
    assign rust = vies == 0 && moet == 0 && (in_g & ~vol) == 0;
    always @(posedge clk) begin
        for (n = 0; n < 8; n = n + 1) wijst[n] <= wijst[n] + {3'b0, neem && v_n == n[2:0]} - {3'b0, los && los_n == n[2:0]};
        nood <= v && !kan;
        if (s_gnt) vuil[s_n] <= 0;
        groep <= s_req && s_nu && (n_klaar != 4'd1 || !s_gnt);
        if (los && schr) begin
            vuil[los_n] <= vuil[los_n] | schr_be;
            for (n = 0; n < 8; n = n + 1) if (schr_be[n]) d[los_n][8 * n +: 8] <= schr_d[8 * n +: 8];
        end
        if (rv) begin d[rv_n] <= rv_d; vol[rv_n] <= 1; end
        if (l_gnt) begin moet[lp] <= 0; lp <= lp + 3'd1; end
        if (neem) begin
            laatst <= v_n;
            if (!raak) begin tag[nw] <= v_a; in_g[nw] <= 1; vol[nw] <= !v_lees; moet[nw] <= v_lees; nw <= nw + 3'd1; end
        end
        if (rst || wis) begin in_g <= 0; vol <= 0; moet <= 0; nw <= 0; lp <= 0; laatst <= 0; groep <= 0; nood <= 0; end
        if (rst) for (n = 0; n < 8; n = n + 1) begin vuil[n] <= 0; wijst[n] <= 0; end
    end
endmodule
`default_nettype wire
