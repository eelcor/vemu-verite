// pixel_engine.sv - Pixel Engine van de Vérité V2x00: toestand (spr, step), parallelle draws en draw1-draw5 [S] 2.8, 2.9, 4.
//
// - drawp, rdrawp, drawpxy en rdrawpxy: vullen, kopiëren, ROP's, patronen, chroma-key, scissor en PMask, 8 bytes tegelijk.
// - draw1-draw5: één registerpaar per cyclus bijwerken, daarna gaat de pixel als fragment naar kleurpijp.sv.
// - tri: schrijven naar de schaduwregisters %128-%175 (drawctl[3:0] = 0xB) gaat mee door de wachtrij; driehoek.sv maakt er fragmenten van.
//   Tijdens een driehoek mag de volgende al klaargezet worden. Zonder textuur begint die ook voordat de kleurpijplijn leeg is.
// - Opdrachten staan in een wachtrij. Een draw begint als de vorige door de rekentrappen is; schrijven gaat vóór lezen.
// - Stappen: rij (adressen), stukken van hoogstens 8 bytes, g (maskers), b (bron en doel ophalen, rekenen), o (schrijven).
// - Overlappen bron en doel op één regel, dan moet de richting kloppen (doel links van bron: naar rechts tekenen). [A]
// - Patronen zijn minstens 8 bytes breed [S] 4.7; smaller geeft hier een ander beeld dan in de emulator.
`default_nettype none
module pixel_engine #(parameter LOG = 4) (
    input  wire         clk, rst,
    // van de kern
    input  wire         eng_valid,
    input  wire  [31:0] eng_insn,
    input  wire  [2:0]  eng_beat,
    input  wire  [31:0] eng_a0, eng_a1, eng_b0, eng_b1,
    output wire         ready, idle,
    output wire  [15:0] cnt,
    output wire  [1:0]  pick,                   // Flag 17:16
    // toestand via 0xFFE00800-0xFFE00FFF [S] tabel 10
    input  wire         mio_we,                 // blijft staan tot mio_klaar
    input  wire  [7:0]  mio_n,
    input  wire  [31:0] mio_d,
    output wire         mio_klaar,
    output reg   [31:0] mio_q,
    input  wire  [31:0] drawctl,
    // schrijfacties in de registers, voor de schaduwregisters van tri
    input  wire         gw_even, gw_odd,
    input  wire  [5:0]  gw_row,
    input  wire  [31:0] gw_deven, gw_dodd,
    // geheugen: req blijft staan tot gnt, daarna volgt één ack
    output wire         m_req, m_we,
    output wire         m_veel,                  // kleurpijplijn: meer leesacties tegelijk, schrijven zonder ack
    output wire  [31:0] m_addr,
    output wire  [7:0]  m_be,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt, m_ack,
    input  wire  [63:0] m_rdata,
    input  wire         sn_alles, sn_k, sn_e,                // andere schrijvers, voor de textuurcache
    input  wire  [31:3] sn_ka, sn_ea
);
    // ------------------------------------------------------------ wachtrij
    wire [7:0] eop = eng_insn[31:24];
    wire mijn = eop == 8'h4E || eop == 8'h4F || eop == 8'h5F || eop[7:4] == 4'hD || eop == 8'hE0 || eop == 8'hE1
             || eop == 8'hE4 || eop == 8'hE5 || (eop >= 8'hF0 && eop <= 8'hF3) || (eop >= 8'hF8 && eop <= 8'hFE);
    wire push_e = eng_valid && mijn;                         // draw3-draw5: één plaats per registerpaar
    wire push_s = (gw_even || gw_odd) && gw_row < 6'd24 && drawctl[3:0] == 4'd11;     // schaduwregister
    assign mio_klaar = mio_we && !push_e && !push_s;
    wire push = push_e || push_s || mio_we;
    localparam W = 226;
    reg  [W-1:0] rij [0:(1 << LOG) - 1];
    reg  [LOG-1:0] rp, wp;
    reg  [LOG:0]   aantal;
    wire        pop;
    wire [7:0]  op;
    wire        s2o, s1o, neg0, neg1;                        // registernummers oneven; tekens van S1
    wire [31:0] a, b;
    wire [6:0]  n;
    wire [31:0] e0, e1;                                      // S1-paar: richting van step, stappen van draw1-draw5
    wire [15:0] edc;
    wire        met_op, se, so;                              // opdracht aanwezig; schaduwregister even, oneven
    wire [4:0]  srij;
    wire [31:0] sd0, sd1;
    assign {met_op, se, so, srij, sd0, sd1, op, s2o, s1o, a, b, e0, e1, edc} = rij[rp];
    assign n = e0[6:0];
    assign neg0 = e0[31];
    assign neg1 = e1[31];
    assign ready = aantal <= (1 << LOG) - 6;
    always @(posedge clk) begin
        if (push) rij[wp] <= (push_e || push_s) ? {push_e, push_s && gw_even, push_s && gw_odd, gw_row[4:0], gw_deven, gw_dodd,
                                                   eop, eng_insn[8], eng_insn[0], eng_a0, eng_a1, eng_b0, eng_b1, drawctl[15:0]}
                                    : {1'b1, 71'b0, 8'h4F, 2'b0, mio_d, 32'b0, 25'b0, mio_n[6:0], 32'b0, 16'b0};
        if (rst) begin rp <= 0; wp <= 0; aantal <= 0; end
        else begin
            if (push) wp <= wp + 1'b1;
            if (pop)  rp <= rp + 1'b1;
            aantal <= aantal + {{LOG{1'b0}}, push} - {{LOG{1'b0}}, pop};
        end
    end

    // ------------------------------------------------------------ toestand
    reg [31:0] spr [0:39];
    reg [31:0] pe_x, pe_y, pe_u, pe_v, pe_z, pe_f;
    reg [15:0] pe_cnt;
    reg        links, udir, vdir, zovf;                      // links = XDirection
    assign cnt = pe_cnt;
    assign pick = spr[28][17:16];

    localparam RUST = 3'd0, RIJ1 = 3'd1, RIJ2 = 3'd2, RIJ3 = 3'd3, RIJ4 = 3'd4, STUK = 3'd5, PAREN = 4'd7, PAAR = 4'd8, FRAG = 4'd9;
    reg  [3:0] st;
    reg        g_v, b_v, o_v, uit;
    wire        kp_los, kp_rust, kp_klaar, kp_pat_we, kp_raak, kp_req, kp_we;       // kleurpijplijn
    wire [4:0]  kp_pat_d;
    wire [31:0] kp_addr;
    wire [7:0]  kp_be;
    wire [63:0] kp_wdata;
    wire       is_spr = op == 8'h4E || op == 8'h4F || op == 8'h5F;
    wire       is_step = op[7:4] == 4'hD;
    wire       is_par = op[7:4] == 4'hE;
    wire       is_prm = op[7:4] == 4'hF && op != 8'hFE;
    reg         tri_start;
    wire        tri_bezig, tf_v, tf_zovf, tf_persp;
    wire        tri_druk = tri_start || tri_bezig;
    wire       is_tri = op == 8'hFE;
    // alleen een schaduwregister: altijd. step: als de vorige driehoek uitgegeven is. tri en draw1-5 ook, behalve als de textuur het vorige
    // resultaat kan zijn (kp_los = 0): dan pas als de pijplijn leeg is. De rest wacht altijd tot alles leeg is.
    wire       mag = !met_op || (!tri_druk && (kp_rust || is_step || ((is_tri || is_prm) && (spr[1][6:4] == 0 || kp_los))));
    wire       begin_op = st == RUST && !g_v && !b_v && mag && aantal != 0;
    assign pop = begin_op || (st == PAREN && aantal != 0);
    assign idle = st == RUST && kp_rust && !tri_druk && !g_v && !b_v && !o_v && !uit && aantal == 0;

    function [7:0] sat(input [31:0] x); sat = x[31] ? 8'd0 : (x[30:24] != 0) ? 8'd255 : x[23:16]; endfunction
    // veldregisters [S] tabel 4.1-4.7: {register, masker}
    function [36:0] veld(input [6:0] k);
        case (k)
            7'd27: veld = {5'd19, 32'h00FFFFFF};
            7'd48: veld = {5'd1, 32'h0000000F};  7'd49: veld = {5'd1, 32'h00000070};  7'd50: veld = {5'd1, 32'h00000080};
            7'd51: veld = {5'd1, 32'h00000200};  7'd52: veld = {5'd1, 32'h00000400};  7'd53: veld = {5'd1, 32'h00000800};
            7'd54: veld = {5'd1, 32'h00001000};  7'd55: veld = {5'd1, 32'h00002000};  7'd61: veld = {5'd1, 32'h00004000};
            7'd62: veld = {5'd1, 32'h00008000};  7'd63: veld = {5'd1, 32'h00010000};  7'd83: veld = {5'd1, 32'h00020000};
            7'd56: veld = {5'd2, 32'h000007FF};  7'd57: veld = {5'd2, 32'h07FF0000};
            7'd58: veld = {5'd3, 32'h00000077};  7'd59: veld = {5'd3, 32'h00007700};  7'd60: veld = {5'd3, 32'h00770000};
            7'd64: veld = {5'd5, 32'h0000000F};  7'd65: veld = {5'd5, 32'h000000F0};  7'd66: veld = {5'd5, 32'h00000F00};
            7'd67: veld = {5'd5, 32'h00007000};  7'd68: veld = {5'd5, 32'h00010000};  7'd69: veld = {5'd5, 32'h00040000};
            7'd70: veld = {5'd5, 32'h00080000};  7'd71: veld = {5'd5, 32'h00100000};  7'd72: veld = {5'd5, 32'h00200000};
            7'd73: veld = {5'd5, 32'h00400000};  7'd74: veld = {5'd5, 32'h00800000};  7'd75: veld = {5'd5, 32'h01000000};
            7'd76: veld = {5'd5, 32'h02000000};
            7'd80: veld = {5'd12, 32'h0000001F}; 7'd81: veld = {5'd12, 32'h00010000}; 7'd82: veld = {5'd12, 32'h00020000};
            default: veld = 37'd0;
        endcase
    endfunction
    wire [36:0] vd = veld(n);
    wire        deel = vd[31:0] != 0;
    wire [5:0]  sprn = deel ? {1'b0, vd[36:32]} : n[5:0];
    wire [31:0] sprd = deel ? (spr[sprn] & ~vd[31:0]) | (a & vd[31:0]) : a;

    // ------------------------------------------------------------ instellingen van de draw
    wire [31:0] sm = spr[1], dm = spr[5], stride = spr[3], pmode = spr[12];
    wire [3:0]  alu = dm[3:0];
    wire [1:0]  lb = (spr[6][3:0] == 4'hC) ? 2'd2 : (spr[6][3:0] == 4'h4 || spr[6][3:0] == 4'h5 || spr[6][3:0] == 4'h6 || spr[6][3:0] == 4'hD) ? 2'd1 : 2'd0;
    wire        bron = sm[6:4] == 3'd1;
    wire        sleutel = bron && sm[11];
    wire        pat_aan = pmode[16], ondoorz = pmode[17];
    function [12:0] stap(input [2:0] f0, input [2:0] f1);    // regelbreedte in bytes [S] tabel 4.3a
        reg [12:0] p, q;
        begin
            case (f0)
                3'd1: p = 13'd256;  3'd2: p = 13'd512;  3'd3: p = 13'd1024;  3'd4: p = 13'd4;
                3'd5: p = 13'd768;  3'd6: p = 13'd576;  3'd7: p = 13'd1152;  default: p = 13'd0;
            endcase
            case (f1)
                3'd1: q = 13'd16;   3'd2: q = 13'd32;   3'd3: q = 13'd64;    3'd4: q = 13'd128;
                3'd5: q = 13'd1024; 3'd6: q = 13'd2048; 3'd7: q = 13'd4096;  default: q = 13'd0;
            endcase
            stap = p + q;
        end
    endfunction

    // één blok (drawp, drawpxy) loopt tot de grens van een 32-bits woord
    wire [2:0]  per = 3'd4 >> lb;
    wire [2:0]  pxw = {1'b0, pe_x[17:16]} & (per - 3'd1);
    wire [2:0]  blok = links ? pxw + 3'd1 : per - pxw;
    wire [15:0] teken = (!op[0] && pe_cnt > {13'b0, blok}) ? {13'b0, blok} : pe_cnt;

    // ------------------------------------------------------------ rij: adressen met één vermenigvuldiger
    reg  [31:0] ca, sa, delta, prod;                         // ca = doeladres van deze pixel, delta = bronadres - doeladres
    reg  signed [16:0] x;
    reg  signed [15:0] y, su, sv;
    reg  [12:0] rest;                                        // pixels te gaan
    reg         yin, eerste;
    wire signed [15:0] mul_a = (st == RIJ1) ? y : sv;
    wire signed [13:0] mul_b = {1'b0, (st == RIJ1) ? stap(stride[10:8], stride[14:12]) : stap(stride[2:0], stride[6:4])};
    wire [15:0] y0 = op[2] ? b[31:16] : pe_y[31:16];         // drawpxy brengt Y mee
    wire        yin0 = !y0[15] && y0[14:11] == 0 && y0[11:0] >= spr[15][27:16] && y0[11:0] < spr[15][11:0];

    // ------------------------------------------------------------ stukken van hoogstens 8 bytes binnen één woord
    wire [14:0] restb = {2'b0, rest} << lb;
    wire [2:0]  bpp1 = (3'd1 << lb) - 3'd1;
    wire [2:0]  hier = ca[2:0] & ~bpp1;
    wire [2:0]  lo = !links ? hier : (restb <= {12'b0, hier | bpp1}) ? (hier | bpp1) - restb[2:0] + 3'd1 : 3'd0;
    wire [2:0]  hi = links ? hier | bpp1 : (restb <= {12'b0, 3'd7 - hier}) ? hier + restb[2:0] - 3'd1 : 3'd7;
    wire [3:0]  np = ({1'b0, hi - lo} + 4'd1) >> lb;         // pixels in dit stuk
    wire        slot = rest == {9'b0, np};
    wire [5:0]  nb = {2'b0, np} << lb;
    // PatOffset na k pixels; hoogstens één keer rond, want het patroon is minstens 8 bytes breed [S]
    wire [4:0]  grens = (spr[13][4:0] > pmode[4:0]) ? 5'd31 : pmode[4:0];
    function [4:0] poff(input [4:0] o, input [4:0] g, input [3:0] k);
        reg [5:0] t;
        begin
            t = {1'b0, o} + {2'b0, k};
            poff = (t > {1'b0, g}) ? t[4:0] - g - 5'd1 : t[4:0];
        end
    endfunction

    reg         g_eerste, g_links;
    reg  [28:0] g_w;
    reg  [2:0]  g_lo, g_hi;
    reg  [3:0]  g_np;
    reg  signed [16:0] g_x;                                  // x van de linker pixel
    reg  [4:0]  g_o, g_g;
    wire        b_vrij;
    wire        g_vrij = !g_v || b_vrij;

    // ------------------------------------------------------------ g: maskers per byte (index 7 = laagste adres)
    wire [11:0] sr = (spr[14][11:0] > 12'd2048) ? 12'd2048 : spr[14][11:0];
    wire signed [17:0] d1 = $signed({6'b0, spr[14][27:16]}) - $signed({g_x[16], g_x});
    wire signed [17:0] d2 = $signed({6'b0, sr}) - $signed({g_x[16], g_x});
    reg  [7:0]  g_be, g_fg;
    wire [31:0] pat = spr[8];
    reg  [2:0]  m;
    reg  [4:0]  po;
    integer i;
    always @* begin
        m = 0; po = 0; g_be = 0; g_fg = 0;
        for (i = 0; i < 8; i = i + 1) begin
            m = (i[2:0] >> lb) - (g_lo >> lb);
            po = poff(g_o, g_g, g_links ? g_np - 4'd1 - {1'b0, m} : {1'b0, m});
            g_fg[7 - i] = !pat_aan || pat[~po];
            g_be[7 - i] = yin && i[2:0] >= g_lo && i[2:0] <= g_hi && $signed({1'b0, m}) >= d1 && $signed({1'b0, m}) < d2 && (g_fg[7 - i] || ondoorz);
        end
    end

    // ------------------------------------------------------------ b: bron en doel ophalen en rekenen
    reg         b_ipat, b_links;
    reg  [28:0] b_w;
    reg  [31:0] b_sa;                                        // bronadres van byte 0
    reg  [28:0] b_sa1;
    reg  [2:0]  b_lo, b_hi;
    reg  [7:0]  b_be, b_fg;
    reg  [63:0] c_w0, c_w1, d_w;                             // twee bronwoorden (even en oneven) en het doelwoord
    reg  [27:0] c_t0, c_t1;
    reg         c_ok0, c_ok1, d_ok, r_open;
    reg  [1:0]  r_soort;                                     // 0/1 = bronwoord, 2 = doel
    wire        haal = b_ipat || (bron && b_be != 0);
    wire        eind0 = {1'b0, b_sa[2:0]} + {1'b0, b_lo} <= 4'd7;       // eerste, tweede bronwoord nodig
    wire        eind1 = {1'b0, b_sa[2:0]} + {1'b0, b_hi} >= 4'd8;
    function heeft(input [28:0] w, input ok0, input [27:0] t0, input ok1, input [27:0] t1);
        heeft = w[0] ? ok1 && t1 == w[28:1] : ok0 && t0 == w[28:1];
    endfunction
    wire        mis0 = haal && eind0 && !heeft(b_sa[31:3], c_ok0, c_t0, c_ok1, c_t1);
    wire        mis1 = haal && eind1 && !heeft(b_sa1, c_ok0, c_t0, c_ok1, c_t1);
    wire        bron_ok = !mis0 && !mis1 && !r_open;
    wire [127:0] sc = (b_sa[3] ? {c_w1, c_w0} : {c_w0, c_w1}) << {b_sa[2:0], 3'b0};
    wire [63:0] sb = sc[127:64];
    wire [31:0] fg = spr[19], bg = spr[20], pmask = spr[7], ck = spr[23], cm = spr[26];

    wire [63:0] dw = d_ok ? d_w : 64'd0;                     // niet opgehaald = doet er niet toe
    reg  [7:0]  gelijk, en, be;
    reg  [63:0] s, uitk;
    reg         deels;
    reg  [3:0]  ce;
    integer j, k;
    always @* begin
        ce = 0; en = 0; be = 0; deels = 0; gelijk = 0;
        for (j = 0; j < 8; j = j + 1) begin
            for (k = 0; k < 4; k = k + 1)                    // [S] 4.14: pixel herhaald over 32 bits, dan vergeleken onder ChromaMask
                ce[k] = ((sb[8 * (7 - j) +: 8] ^ ck[8 * k +: 8]) & cm[8 * k +: 8]) == 0;
            gelijk[7 - j] = (lb == 0) ? &ce : (lb == 1) ? ((j & 1) != 0 ? ce[0] && ce[2] : ce[1] && ce[3]) : ce[3 - (j & 3)];
        end
        for (j = 0; j < 8; j = j + 1) begin
            en[7 - j] = b_be[7 - j] && !(sleutel && ((lb == 0) ? gelijk[7 - j] : (lb == 1) ? &gelijk[6 - (j & 6) +: 2] : &gelijk[4 - (j & 4) +: 4]));
            be[7 - j] = en[7 - j] && pmask[8 * (3 - (j & 3)) +: 8] != 0;
            if (be[7 - j] && pmask[8 * (3 - (j & 3)) +: 8] != 8'hFF) deels = 1;
            s[8 * (7 - j) +: 8] = !b_fg[7 - j] ? bg[8 * (3 - (j & 3)) +: 8] : bron ? sb[8 * (7 - j) +: 8] : fg[8 * (3 - (j & 3)) +: 8];
        end
        for (j = 0; j < 64; j = j + 1)                       // ROP, daarna PMask
            uitk[j] = pmask[j & 31] ? alu[{s[j], dw[j]}] : dw[j];
    end
    wire        lees_d = be != 0 && !b_ipat && (alu[3] != alu[2] || alu[1] != alu[0] || deels);
    wire        o_vrij = !o_v || m_gnt;
    wire        b_klaar = b_v && bron_ok && (!lees_d || d_ok) && o_vrij;
    assign b_vrij = !b_v || b_klaar;

    // ------------------------------------------------------------ geheugen: schrijven gaat voor
    reg  [28:0] o_w;
    reg  [7:0]  o_be;
    reg  [63:0] o_d;
    reg         o_links;                                     // alleen voor het logboek: volgorde van de pixels
    reg  [1:0]  o_lb;
    wire        wil_d = b_v && bron_ok && lees_d && !d_ok;
    assign m_veel = !kp_rust;
    assign m_we = !kp_rust ? kp_we : o_v;
    assign m_req = !kp_rust ? kp_req : o_v || (b_v && (mis0 || mis1)) || wil_d;
    assign m_addr = !kp_rust ? kp_addr : {o_v ? o_w : mis0 ? b_sa[31:3] : mis1 ? b_sa1 : b_w, 3'b0};
    assign m_be = !kp_rust ? kp_be : o_v ? o_be : 8'hFF;
    assign m_wdata = !kp_rust ? kp_wdata : o_d;
    wire [1:0]  r_nu = (mis0 || mis1) ? {1'b0, m_addr[3]} : 2'd2;


    // ------------------------------------------------------------ draw1-draw5: per registerpaar twee parameters [S] tabel 2.9b/c
    localparam PN = 4'd0, PX = 4'd1, PY = 4'd2, PZ = 4'd3, PU = 4'd4, PV = 4'd5, PQ = 4'd6, PR = 4'd7, PG = 4'd8, PB = 4'd9, PA = 4'd10, PF = 4'd11, PI = 4'd12;
    function [3:0] tweede1(input [2:0] k);                   // tweede parameter van paar 1
        case (k) 3'd1: tweede1 = PY; 3'd2: tweede1 = PU; 3'd3: tweede1 = PR; 3'd4: tweede1 = PA; 3'd5: tweede1 = PX; 3'd6: tweede1 = PF; 3'd7: tweede1 = PU; default: tweede1 = PN; endcase
    endfunction
    function [7:0] keus(input [3:0] k);                      // paar 3 en 4, en de bovenste helft van paar 2
        case (k)
            4'd0: keus = {PG, PB};  4'd1: keus = {PZ, PA};  4'd2: keus = {PZ, PN};  4'd3: keus = {PN, PF};
            4'd4: keus = {PZ, PF};  4'd5: keus = {PN, PN};  4'd6: keus = {PR, PF};  4'd7: keus = {PR, PA};
            4'd8: keus = {PR, PN};  4'd9: keus = {PZ, PR};  4'd10: keus = {PN, PA}; 4'd11: keus = {PF, PA};
            4'd12: keus = {PI, PN}; 4'd13: keus = {PZ, PI}; 4'd14: keus = {PI, PA}; default: keus = {PI, PF};
        endcase
    endfunction
    function [7:0] keus2(input [4:0] k);
        case (k)
            5'd8: keus2 = {PX, PV};  5'd9: keus2 = {PY, PV};  5'd10: keus2 = {PR, PV}; 5'd11: keus2 = {PN, PV};
            5'd12: keus2 = {PI, PV}; 5'd13: keus2 = {PZ, PV}; 5'd14: keus2 = {PA, PV}; 5'd15: keus2 = {PZ, PU};
            5'd21: keus2 = {PF, PV};                         // hier wijkt paar 2 af van paar 3
            default: keus2 = k[4] ? keus(k[3:0]) : {PN, PN};
        endcase
    endfunction
    reg  [31:0] wa [0:4], wb [0:4], da [0:4], db [0:4];      // waarden en stappen per paar
    reg  [15:0] dc;                                          // drawctl op het moment van de opdracht
    reg  [2:0]  pn, pmax;                                    // paar, laatste paar
    reg         herhaal;                                     // rdraw: alle pixels
    reg  [31:0] dx, dq;                                      // X en Q van deze pixel
    wire        met_q = dc[0];
    reg  [7:0]  wat;
    always @* case (pn)
        3'd0: wat = {met_q ? PQ : (dc[3:0] == 4'd10) ? PZ : (dc[3:0] == 4'd14) ? PY : PX, tweede1(dc[3:1])};
        3'd1: wat = keus2(dc[8:4]);
        3'd2: wat = keus(dc[12:9]);
        3'd3: wat = keus({1'b0, dc[15:13]});
        default: wat = {PG, PB};
    endcase
    reg         kp_wis;
    wire [31:0] kp_yw = (dc[3:0] == 4'd15) ? pe_x : pe_y;
    // ------------------------------------------------------------ driehoeksengine
    reg  [31:0] sch [0:47];                                  // schaduwregisters %128-%175
    wire [1535:0] sch_vlak;
    genvar gs;
    generate for (gs = 0; gs < 48; gs = gs + 1) begin : schaduw assign sch_vlak[32 * gs +: 32] = sch[gs]; end endgenerate
    wire [15:0] tf_x, tf_y, tf_z;
    wire [31:0] tf_col, tf_u, tf_w, tf_q;
    wire [23:0] tf_spec;
    wire [7:0]  tf_mist;
    driehoek tri_e (
        .clk(clk), .rst(rst), .start(tri_start), .dc(dc), .regs(sch_vlak), .pe_col(spr[19]), .pe_f(pe_f), .pe_z(pe_z), .pe_u(pe_u), .pe_v(pe_v),
        .pe_spec(spr[30][23:0]), .pe_zovf(zovf), .zgrens(sm[12]), .druk(tri_bezig), .f_v(tf_v), .f_klaar(kp_klaar && !o_v), .f_x(tf_x), .f_y(tf_y),
        .f_col(tf_col), .f_spec(tf_spec), .f_mist(tf_mist), .f_z(tf_z), .f_zovf(tf_zovf), .f_persp(tf_persp), .f_u(tf_u), .f_w(tf_w), .f_q(tf_q));

    wire        kp_v = (st == FRAG || tf_v) && !o_v;
    kleurpijp pijp (
        .clk(clk), .rst(rst), .wis(kp_wis), .f_v(kp_v), .f_klaar(kp_klaar), .f_x(tf_v ? tf_x : dx[31:16]), .f_y(tf_v ? tf_y : kp_yw[31:16]),
        .f_col(tf_v ? tf_col : spr[19]), .f_spec(tf_v ? tf_spec : spr[30][23:0]),
        .f_mist(tf_v ? tf_mist : sat(pe_f)), .f_z(tf_v ? tf_z : pe_z[26:11]), .f_zovf(tf_v ? tf_zovf : zovf), .f_persp(tf_v ? tf_persp : met_q),
        .f_u(tf_v ? tf_u : pe_u), .f_w(tf_v ? tf_w : pe_v), .f_q(tf_v ? tf_q : dq), .rust(kp_rust), .los(kp_los),
        .sbase(spr[0]), .sm(spr[1]), .smask(spr[2]), .stride(spr[3]), .dbase(spr[4]), .dm(spr[5]), .dfmt(spr[6]), .pmask(spr[7]), .pat(spr[8]),
        .pmode(spr[12]), .patoff(spr[13]), .scx(spr[14]), .scy(spr[15]), .zbase(spr[16]), .ditoff(spr[17]), .bg(spr[20]), .mistk(spr[21]), .dstk(spr[22]),
        .ck(spr[23]), .contrast(spr[24]), .cm(spr[26]), .drempel(spr[29]),
        .pal({spr[32], spr[33], spr[34], spr[35], spr[36], spr[37], spr[38], spr[39]}),
        .pat_we(kp_pat_we), .pat_d(kp_pat_d), .raak(kp_raak),
        .m_req(kp_req), .m_we(kp_we), .m_addr(kp_addr), .m_be(kp_be), .m_wdata(kp_wdata), .m_vrij(!uit), .m_gnt(m_gnt && !kp_rust), .m_ack(m_ack && !uit), .m_rdata(m_rdata),
        .sn_alles(sn_alles), .sn_k(sn_k), .sn_ka(sn_ka), .sn_e(sn_e), .sn_ea(sn_ea));

    integer q, h;
    reg  [3:0]  wt;
    reg  [31:0] ww;
    reg  [5:0]  sn;
    always @(posedge clk) begin
        if (rst) begin
            st <= RUST; g_v <= 0; b_v <= 0; o_v <= 0; uit <= 0; r_open <= 0; c_ok0 <= 0; c_ok1 <= 0; d_ok <= 0;
            links <= 0; pe_cnt <= 0; tri_start <= 0;
            for (q = 0; q < 48; q = q + 1) sch[q] <= 0;
            for (q = 0; q < 40; q = q + 1) spr[q] <= 0;
            spr[7] <= 32'hFFFFFFFF; spr[24] <= 32'd41;       // PMask alles aan [A], YUVContrast [S] 4.15
            pe_x <= 0; pe_y <= 0; pe_u <= 0; pe_v <= 0; pe_z <= 0; pe_f <= 0; udir <= 0; vdir <= 0; zovf <= 0;
        end else begin
            // geheugen
            uit <= (m_gnt && kp_rust) || (uit && !m_ack);
            if (m_ack && r_open) begin
                r_open <= 0;
                case (r_soort) 2'd0: c_w0 <= m_rdata; 2'd1: c_w1 <= m_rdata; default: begin d_w <= m_rdata; d_ok <= 1; end endcase
            end
            if (m_gnt && !o_v && kp_rust) begin
                r_open <= 1; r_soort <= r_nu;
                if (r_nu == 0) begin c_ok0 <= 1; c_t0 <= m_addr[31:4]; end
                if (r_nu == 1) begin c_ok1 <= 1; c_t1 <= m_addr[31:4]; end
            end
            // o
            if (o_vrij) begin
                o_v <= b_klaar && !b_ipat && be != 0;
                o_w <= b_w; o_be <= be; o_d <= uitk; o_links <= b_links; o_lb <= lb;
            end
            // b
            if (b_klaar) begin
                b_v <= 0; d_ok <= 0;
                if (b_ipat) spr[8] <= sb[63:32];
                else if (en != 0) spr[28][17] <= 1;          // PickHit, vóór PMask [S] 4.13
            end
            if (g_v && b_vrij) begin
                b_v <= g_be != 0; b_ipat <= 0; b_links <= g_links;
                b_w <= g_w; b_be <= g_be; b_fg <= g_fg; b_lo <= g_lo; b_hi <= g_hi;
                b_sa <= {g_w, 3'b0} + delta; b_sa1 <= g_w + delta[31:3] + 29'd1;
                if (g_eerste) begin c_ok0 <= 0; c_ok1 <= 0; end
            end
            // g
            if (g_vrij) begin
                g_v <= st == STUK;
                g_eerste <= eerste; g_links <= links; g_w <= ca[31:3]; g_lo <= lo; g_hi <= hi; g_np <= np;
                g_x <= links ? x - $signed({13'b0, np}) + 17'sd1 : x;
                g_o <= spr[13][4:0]; g_g <= grens;
            end
            // kleurpijplijn meldt terug
            kp_wis <= 0;
            if (kp_pat_we) spr[13] <= {27'b0, kp_pat_d};
            if (kp_raak) spr[28][17] <= 1;                   // PickHit [S] 4.13
            // rij en stukken
            case (st)
                RIJ1: st <= !yin ? (pat_aan ? STUK : RUST) : RIJ2;           // het patroon loopt ook buiten de scissor door
                RIJ2: begin ca <= spr[4] + prod + ({{15{x[16]}}, x} << lb); st <= bron ? RIJ3 : STUK; end
                RIJ3: begin sa <= spr[0] + prod; st <= RIJ4; end
                RIJ4: begin delta <= sa + ({{16{su[15]}}, su} << lb) - ca; st <= STUK; end
                STUK: if (g_vrij) begin
                    eerste <= 0;
                    ca <= links ? ca - {26'b0, nb} : ca + {26'b0, nb};
                    x <= links ? x - $signed({13'b0, np}) : x + $signed({13'b0, np});
                    rest <= rest - {9'b0, np};
                    if (pat_aan) spr[13] <= {27'b0, poff(spr[13][4:0], grens, np)};
                    if (slot) st <= RUST;
                end
                PAAR: begin                                  // eerst de linker, dan de rechter parameter; de laatste wint
                    if (pn == 0) begin dx <= pe_x; dq <= 0; end
                    for (h = 0; h < 2; h = h + 1) begin
                        wt = (h == 0) ? wat[7:4] : wat[3:0]; ww = (h == 0) ? wa[pn] : wb[pn];
                        case (wt)
                            PX: begin dx <= ww; if (!met_q) pe_x <= ww; end
                            PY: pe_y <= ww;
                            PZ: begin pe_z <= ww; zovf <= ww[31:27] != 0 && sm[12]; end
                            PU: pe_u <= ww;
                            PV: pe_v <= ww;
                            PQ: dq <= ww;
                            PR: spr[19][23:16] <= sat(ww);
                            PG: spr[19][15:8] <= sat(ww);
                            PB: spr[19][7:0] <= sat(ww);
                            PA: spr[19][31:24] <= sat(ww);
                            PF: pe_f <= ww;
                            PI: spr[19][23:0] <= {3{sat(ww)}};
                            default: ;
                        endcase
                    end
                    wa[pn] <= wa[pn] + da[pn]; wb[pn] <= wb[pn] + db[pn];
                    if (pn == pmax) st <= FRAG; else pn <= pn + 3'd1;
                end
                FRAG: if (kp_v && kp_klaar) begin
                    pe_cnt <= pe_cnt - 16'd1; pn <= 0;
                    if (met_q) pe_x[31:16] <= links ? pe_x[31:16] - 16'd1 : pe_x[31:16] + 16'd1;
                    st <= (herhaal && pe_cnt != 16'd1) ? PAAR : RUST;
                end
                default: ;
            endcase
            // opdrachten
            if (st == PAREN && pop) begin
                wa[pn] <= a; wb[pn] <= b; da[pn] <= e0; db[pn] <= e1;
                pn <= (pn == pmax) ? 3'd0 : pn + 3'd1;
                if (pn == pmax) st <= (pe_cnt[15] || pe_cnt == 0 || dc[3:0] == 4'd11) ? RUST : PAAR;    // 11 is verboden [S] 2.9
            end
            tri_start <= 0;
            if (begin_op && met_op) begin
                if (is_spr) begin
                    if (sprn < 6'd40 && (deel || !n[6])) spr[sprn] <= sprd;
                    if (n == 7'd8 || n == 7'd10) spr[13] <= 0;
                    if (n == 7'd19) sch[5] <= {8'b0, sprd[31:24], 16'b0};                                  // FGColor zet ook A, R, G, B van tri [S] 2.10
                    if (n == 7'd19 || n == 7'd27) begin
                        sch[4] <= {8'b0, sprd[23:16], 16'b0}; sch[6] <= {8'b0, sprd[15:8], 16'b0}; sch[7] <= {8'b0, sprd[7:0], 16'b0};
                    end
                    if (n == 7'd10) begin                    // IPat: woord op een willekeurig byteadres
                        b_v <= 1; b_ipat <= 1; b_sa <= a; b_sa1 <= a[31:3] + 29'd1; b_lo <= 0; b_hi <= 3'd3; b_be <= 0;
                        c_ok0 <= 0; c_ok1 <= 0;
                    end
                end else if (is_step) case (op[3:0])         // [S] 2.6; seedsr doet de kern zelf
                    4'h0: if (!s2o) begin pe_x <= a; links <= neg0; end else pe_y <= a;
                    4'h2: if (s2o || s1o) begin pe_v <= a; vdir <= neg0; end else spr[19][23:16] <= sat(a);   // [A] zie emulator
                    4'h3: if (s2o) begin pe_u <= a; udir <= neg0; end else spr[19][23:0] <= {3{sat(a)}};
                    4'h4: pe_f <= a;
                    4'h5: if (s2o) spr[19][7:0] <= sat(a); else spr[19][15:8] <= sat(a);
                    4'h6: if (s2o) spr[19][31:24] <= sat(a); else begin pe_z <= a; zovf <= a[31:27] != 0 && sm[12]; end
                    4'h7, 4'hF: pe_cnt <= a[31:16];
                    4'h8: begin pe_x <= a; pe_y <= b; links <= neg0; end
                    4'h9: begin pe_u <= b; udir <= neg1; end
                    4'hA: begin pe_v <= b; vdir <= neg1; spr[19][23:16] <= sat(a); end
                    4'hB: begin pe_v <= b; vdir <= neg1; spr[19][23:0] <= {3{sat(a)}}; end
                    4'hC: begin pe_v <= b; vdir <= neg1; pe_z <= a; zovf <= a[31:27] != 0 && sm[12]; end
                    4'hD: spr[19][15:0] <= {sat(a), sat(b)};
                    4'hE: begin pe_z <= a; zovf <= a[31:27] != 0 && sm[12]; spr[19][31:24] <= sat(b); end
                    default: ;
                endcase
                else if (is_par) begin
                    if (pe_cnt != 0) st <= RIJ1;
                    x <= {pe_x[31], pe_x[31:16]}; y <= y0; yin <= yin0; eerste <= 1;
                    su <= op[2] ? pe_u[31:16] : b[31:16]; sv <= pe_v[31:16];
                    rest <= (teken > 16'd4096) ? 13'd4096 : teken[12:0];
                    ca <= {{15{pe_x[31]}}, pe_x[31], pe_x[31:16]} << lb;
                    if (op[2]) pe_y <= b;
                    else begin
                        pe_u <= b;
                        pe_x[31:16] <= links ? pe_x[31:16] - teken : pe_x[31:16] + teken;
                        pe_cnt <= pe_cnt - teken;
                    end
                end else if (is_prm) begin
                    wa[0] <= a; wb[0] <= b; da[0] <= e0; db[0] <= e1; dc <= edc; herhaal <= op[0]; kp_wis <= 1;
                    pmax <= op[3] ? 3'd2 + {1'b0, op[2:1]} : {2'b0, op[1]};
                    pn <= (op[3] || op[1]) ? 3'd1 : 3'd0;
                    st <= (op[3] || op[1]) ? PAREN : (pe_cnt[15] || pe_cnt == 0 || edc[3:0] == 4'd11) ? RUST : PAAR;
                end else begin tri_start <= 1; kp_wis <= 1; dc <= edc; end
            end
            // schaduwregisters, na step en vóór tri; even dan oneven. Een beginwaarde gaat ook naar de Pixel Engine [S] 2.10
            if (begin_op) for (h = 0; h < 2; h = h + 1) if (h == 0 ? se : so) begin
                ww = (h == 0) ? sd0 : sd1; sn = {srij, h[0]};
                sch[sn] <= ww;
                if (edc[14] && (sn[3:0] == 4 || sn[3:0] == 6 || sn[3:0] == 7 || sn[3:0] == 8 || sn[3:0] == 10 || sn[3:0] == 11)) begin
                    sch[{sn[5:3], 3'd4 & {3{!sn[3]}}}] <= ww;                      // mono: alle drie; R2, G2 en B2 zijn een eigen drietal [A]
                    sch[{sn[5:3], sn[3] ? 3'd2 : 3'd6}] <= ww; sch[{sn[5:3], sn[3] ? 3'd3 : 3'd7}] <= ww;
                    if (sn[5:3] == 0) spr[19][23:0] <= {3{sat(ww)}};
                end else case (sn)
                    6'd2: begin pe_z <= ww; zovf <= ww[31:27] != 0 && sm[12]; end
                    6'd4: spr[19][23:16] <= sat(ww);
                    6'd5: spr[19][31:24] <= sat(ww);
                    6'd6: spr[19][15:8] <= sat(ww);
                    6'd7: spr[19][7:0] <= sat(ww);
                    6'd9: pe_f <= ww;
                    6'd12: pe_u <= ww;
                    6'd13: pe_v <= ww;
                    default: ;
                endcase
            end
        end
        prod <= mul_a * mul_b;
    end

    wire [31:0] mio_spr = spr[mio_n[5:0]];
    // ------------------------------------------------------------ toestand uitlezen [S] tabel 10
    always @* case (mio_n)
        8'd112: mio_q = {pe_x[31:16], 16'b0};
        8'd113: mio_q = {pe_y[31:16], 16'b0};
        8'd114: mio_q = {4'b0, zovf, pe_z[26:11], 11'b0};
        8'd117: mio_q = {8'b0, sat(pe_f), 16'b0};
        8'd119: mio_q = {5'b0, pe_u[26:8], 8'b0};
        8'd121: mio_q = {5'b0, pe_v[26:8], 8'b0};
        8'd123: mio_q = {udir, 31'b0};
        8'd125: mio_q = {vdir, 31'b0};
        8'd131: mio_q = {16'b0, drawctl[15:0]};
        8'd132: mio_q = {pe_x[31:16], 15'b0, links};
        8'd133: mio_q = {pe_cnt, 16'b0};
        default: mio_q = (mio_n < 8'd40) ? mio_spr : 32'b0;
    endcase
endmodule
`default_nettype wire
