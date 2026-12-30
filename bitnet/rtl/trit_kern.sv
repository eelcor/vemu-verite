// trit_kern.sv - het hele taalmodel trit: token erin, uitkomst per woord eruit, bit voor bit gelijk aan stap() in bitnet/kern.c.
//
// Vier rekendelen werken op gedeelde geheugens, en een programma zonder sprongen (gemaakt door rtl/pak.c) start ze op volgorde:
//   S  schalen: maal, deel en wortel op losse getallen m x 2^e (trit_schaal)
//   V  vectoren, P getallen per klokslag: normaliseren, afronden, schaal toepassen, kwadraat, draaien
//   M  de ternaire rekenrij, P rijen tegelijk (rekenrij.sv)
//   A  2P vermenigvuldigers voor q.k, de softmax, de weging van v, en h.embedding (trit_aandacht)
// Een opdracht begint als zijn eigen deel vrij is, de schalen die hij leest er zijn, en de delen waar hij om vraagt (bits 7:4) klaar zijn.
// Zo rekent S door terwijl V en M werken. Vaste regels: V wacht altijd op V, M op M, en A en V of M lopen nooit tegelijk.
//
// Een kop is altijd 2P getallen breed; D = KOPPEN x 2P. Alle geheugens worden vooraf gevuld via de laadpoort: vak, rij en deel (40 bits per deel).
// Opdracht (120 bits), laagste bits eerst:
//   3:0 deel (0 einde, 1 S, 2 V, 3 M, 4 A, 5 stop hier als er geen uitkomst per woord nodig is)   7:4 wacht op V, M, A, S
//   S  12:8 soort  21:13 doel  30:22 a  39:31 b  44:40 vak van de grootste  56:45 aantal n  60:57 top = 2^n - 1  76:61 plaats in de kv-schalen
//   V  10:8 soort  12:11 bron  20:13 bronwoord  26:21 woorden-1  29:27 doel  37:30 doelwoord  42:38 vak lezen  47:43 vak schrijven  48 per kop
//      49 tel x erbij  58:50 schaal  68:59 g-woord  72:69 begrens op 2^n - 1 (0 = niet)  88:73 plaats in kv  93:89 breuk  94 vak niet per kop
//   M  20:8 eerste gewichtwoord  31:21 rijen  35:32 kolomgroepen  43:36 doelwoord  48:44 vak  49 per kop
//   A  8 uitvoerlaag  21:13 schaal van q  29:22 doelwoord  45:30 plaats in kv
`default_nettype none

// Een geheugen met een schrijf- en een leespoort; lezen duurt twee klokslagen. Dit moet een eigen module zijn: staat het geheugen in een generate-lus,
// dan bouwt Quartus het bit voor bit op (tientallen GB). Zonder max_depth kiest hij voor diepe geheugens een indeling die bijna twee keer zoveel blokken kost.
module geh_diep #(parameter DIEP = 256, W = 40, A = 8) (input wire clk, en, we, input wire [A-1:0] ra, wa, input wire [W-1:0] wd, output reg [W-1:0] q);
    (* ramstyle = "M20K", max_depth = 512 *) reg [W-1:0] m [0:DIEP-1];
    reg [W-1:0] q1;
    always @(posedge clk) begin
        if (we) m[wa] <= wd;
        if (en) begin q1 <= m[ra]; q <= q1; end
    end
endmodule
module geh_klein #(parameter DIEP = 16, W = 40, A = 4) (input wire clk, en, we, input wire [A-1:0] ra, wa, input wire [W-1:0] wd, output reg [W-1:0] q);
    (* ramstyle = "MLAB" *) reg [W-1:0] m [0:DIEP-1];
    reg [W-1:0] q1;
    always @(posedge clk) begin
        if (we) m[wa] <= wd;
        if (en) begin q1 <= m[ra]; q <= q1; end
    end
endmodule

// S geheugens naast elkaar met dezelfde adressen; elk deel van W bits heeft een eigen schrijfsein (een M20K is 40 breed).
module geh #(parameter S = 1, DIEP = 256, W = 40, A = DIEP > 1 ? $clog2(DIEP) : 1) (
    input  wire           clk, en,
    input  wire [A-1:0]   ra,
    output wire [S*W-1:0] q,
    input  wire [S-1:0]   we,
    input  wire [A-1:0]   wa,
    input  wire [S*W-1:0] wd
);
    genvar i;
    generate for (i = 0; i < S; i = i + 1) begin : d
        if (DIEP >= 128) begin : g
            geh_diep  #(.DIEP(DIEP), .W(W), .A(A)) r(.clk(clk), .en(en), .we(we[i]), .ra(ra), .wa(wa), .wd(wd[W*i +: W]), .q(q[W*i +: W]));
        end else begin : g
            geh_klein #(.DIEP(DIEP), .W(W), .A(A)) r(.clk(clk), .en(en), .we(we[i]), .ra(ra), .wa(wa), .wd(wd[W*i +: W]), .q(q[W*i +: W]));
        end
    end endgenerate
endmodule

module trit_kern #(parameter P = 32, BYTES = 26, KOPPEN = 6, LAGEN = 8, CTX = 256, VOCAB = 4096, FFN = 1536, WDIEP = 4096, GDIEP = 1024, PDIEP = 2048,
    parameter D = KOPPEN * 2 * P) (
    input  wire         clk, rst,
    // laden; alleen als de kern stilstaat
    input  wire         l_we,
    input  wire [3:0]   l_vak,                              // 0 gewichten, 1 embedding, 2 schaal per woord, 3 g, 4 schalen, 5 programma, 6 draaiing, 7 machten van 2
    input  wire [15:0]  l_rij,
    input  wire [7:0]   l_deel,
    input  wire [39:0]  l_d,
    // een token
    input  wire         start, wil_uit,                     // wil_uit = 0: alleen onthouden, geen uitkomst per woord
    input  wire [15:0]  token, plaats,
    output reg          bezig,
    // uitkomst per woord, op volgorde; daarna staan beste en de schaal vast
    output wire         uit_v,
    output wire [15:0]  uit_i,
    output wire signed [47:0] uit_l,
    output wire [15:0]  beste,
    output reg  [35:0]  uit_schaal,                         // {e, m}
    output reg  [2:0]   fout                                // blijft staan: reststroom vol, schaal buiten bereik, ongeldig gewicht
);
    localparam HD = 2 * P, VB = 36, L = 5 * BYTES;
    localparam WS = (8 * BYTES * P + 39) / 40, ES = (8 * HD + 39) / 40, GS = (16 * P + 39) / 40, RS = (32 * P + 39) / 40, HS = (8 * P + 39) / 40;
    localparam KVD = LAGEN * CTX * KOPPEN;
    integer i;
    wire            m_fout, m_neem, a_wv;
    wire [8:0]      a_sreg;
    wire [P-1:0]    vol;
    reg             ph6, ph7;
    genvar g;

    // ------------------------------------------------------------ programma en uitgifte
    reg  [15:0] pc, tok, pos, posk, tokk;
    reg         wil, pv1, pv2, pv3;
    wire [119:0] op_q;
    reg  [119:0] op;                                        // de opdracht die aan de beurt is, in gewone registers: van hieruit hangt veel van elkaar af
    wire        v_vrij, m_vrij, a_vrij, s_vrij, s_kan, s_reg_open;
    wire        kan;
    wire        neem = pv3 && kan, schuif = !pv3 || kan, door = !pv2 || schuif;
    geh #(.S(3), .DIEP(PDIEP)) prog(.clk(clk), .en(door), .ra(pc[$clog2(PDIEP)-1:0]), .q(op_q), .we({3{l_we && l_vak == 5}} & (3'd1 << l_deel)), .wa(l_rij[$clog2(PDIEP)-1:0]), .wd({3{l_d}}));
    wire [3:0]  dl = op[3:0];
    wire        is_s = dl == 1, is_v = dl == 2, is_m = dl == 3, is_a = dl == 4, uit = dl == 0 || (dl == 5 && !wil);
    wire        alles = v_vrij && m_vrij && a_vrij && s_vrij;
    wire [8:0]  lees_s = is_v ? op[58:50] : op[21:13];
    assign      kan = (!op[4] || v_vrij) && (!op[5] || m_vrij) && (!op[6] || a_vrij) && (!op[7] || s_vrij) &&
                      (is_s ? s_kan : is_v ? v_vrij && a_vrij && !s_reg_open : is_m ? m_vrij && a_vrij : is_a ? v_vrij && m_vrij && a_vrij && !s_reg_open : !uit || alles);
    wire        go_s = neem && is_s, go_v = neem && is_v, go_m = neem && is_m, go_a = neem && is_a;
    always @(posedge clk) begin
        if (rst) begin bezig <= 0; pv1 <= 0; pv2 <= 0; pv3 <= 0; end
        else if (start && !bezig) begin bezig <= 1; pc <= 0; pv1 <= 0; pv2 <= 0; pv3 <= 0; tok <= token; pos <= plaats; wil <= wil_uit; posk <= plaats * KOPPEN; tokk <= token * KOPPEN; end
        else if (bezig) begin
            if (door) begin pc <= pc + 1'b1; pv1 <= 1; pv2 <= pv1; end
            if (schuif) begin op <= op_q; pv3 <= pv2; end
            if (neem && uit) begin bezig <= 0; pv1 <= 0; pv2 <= 0; pv3 <= 0; end
        end
    end

    // ------------------------------------------------------------ gedeelde geheugens
    // vectoren (36 bits per getal), reststroom x (32), q of h voor A (16), k en v (8), embedding, g, draaiing
    reg  [7:0]          vr_ra;
    wire [VB*P-1:0]     vr_q;
    reg  [VB*P-1:0]     u;                                  // de ene schrijfpoort: uitkomst van V, A of M
    reg                 u_v, u_eerst, u_eind;
    reg  [2:0]          u_doel;                             // 0 vectoren, 1 x, 2 vector van de rekenrij, 3 q, 4 k, 5 v
    reg  [7:0]          u_adr;
    reg  [4:0]          u_vak;
    geh #(.S(P), .DIEP(256), .W(VB)) vram(.clk(clk), .en(1'b1), .ra(vr_ra), .q(vr_q), .we({P{u_v && u_doel == 0}}), .wa(u_adr), .wd(u));
    wire [32*P-1:0]     x_q, x_d;
    reg  [5:0]          x_ra;
    geh #(.S(P), .DIEP(64), .W(32)) xram(.clk(clk), .en(1'b1), .ra(x_ra), .q(x_q), .we({P{u_v && u_doel == 1}}), .wa(u_adr[5:0]), .wd(x_d));
    wire [16*P-1:0]     u16;
    wire [8*P-1:0]      u8;
    generate for (g = 0; g < P; g = g + 1) begin : us
        assign x_d[32*g +: 32] = u[VB*g +: 32]; assign u16[16*g +: 16] = u[VB*g +: 16]; assign u8[8*g +: 8] = u[VB*g +: 8];
    end endgenerate
    wire [3:0]          a_qa;
    wire [16*HD-1:0]    q_q;
    geh #(.S(2), .DIEP(16), .W(16*P)) qram(.clk(clk), .en(1'b1), .ra(a_qa), .q(q_q), .we({2{u_v && u_doel == 3}} & {u_adr[0], !u_adr[0]}), .wa(u_adr[4:1]), .wd({2{u16}}));
    localparam KA = $clog2(KVD), EA = $clog2(VOCAB * KOPPEN);
    wire [15:0]         a_ka, a_va;
    wire                a_uit;
    wire [2*40*HS-1:0]  k_q, v_q;
    reg  [15:0]         kv_wa;
    reg  [40*HS-1:0]    u8b;                                // schrijven in k en v: een klokslag na u, want deze geheugens liggen over de hele chip
    reg  [15:0]         kv_w;
    reg  [2*HS-1:0]     k_we, v_we;
    wire [2*HS-1:0]     kv_h = {{HS{u_adr[0]}}, {HS{!u_adr[0]}}};
    always @(posedge clk) begin
        u8b <= {{(40*HS-8*P){1'b0}}, u8}; kv_w <= kv_wa + u_adr[7:1];
        k_we <= {(2*HS){u_v && u_doel == 4}} & kv_h; v_we <= {(2*HS){u_v && u_doel == 5}} & kv_h;
    end
    geh #(.S(2*HS), .DIEP(KVD)) kram(.clk(clk), .en(1'b1), .ra(a_ka[KA-1:0]), .q(k_q), .we(k_we), .wa(kv_w[KA-1:0]), .wd({2{u8b}}));
    geh #(.S(2*HS), .DIEP(KVD)) vvram(.clk(clk), .en(1'b1), .ra(a_va[KA-1:0]), .q(v_q), .we(v_we), .wa(kv_w[KA-1:0]), .wd({2{u8b}}));
    wire [8*HD-1:0]     k_w = {k_q[40*HS +: 8*P], k_q[0 +: 8*P]}, v_w = {v_q[40*HS +: 8*P], v_q[0 +: 8*P]};
    wire [40*ES-1:0]    e_q;
    reg  [15:0]         e_ra;                               // komt klaar uit een register, zie bij V
    geh #(.S(ES), .DIEP(VOCAB * KOPPEN)) emb(.clk(clk), .en(1'b1), .ra(e_ra[EA-1:0]), .q(e_q), .we({ES{l_we && l_vak == 1}} & ({{(ES-1){1'b0}}, 1'b1} << l_deel)), .wa(l_rij[EA-1:0]), .wd({ES{l_d}}));
    wire [39:0]         es_q;
    wire [15:0]         a_ta;
    wire [15:0]         es_ra = a_vrij ? tok : a_ta;
    geh #(.DIEP(VOCAB)) embs(.clk(clk), .en(1'b1), .ra(es_ra[$clog2(VOCAB)-1:0]), .q(es_q), .we(l_we && l_vak == 2), .wa(l_rij[$clog2(VOCAB)-1:0]), .wd(l_d));
    reg  [9:0]          g_ra;
    wire [40*GS-1:0]    g_q;
    geh #(.S(GS), .DIEP(GDIEP)) gram(.clk(clk), .en(1'b1), .ra(g_ra[$clog2(GDIEP)-1:0]), .q(g_q), .we({GS{l_we && l_vak == 3}} & ({{(GS-1){1'b0}}, 1'b1} << l_deel)), .wa(l_rij[$clog2(GDIEP)-1:0]), .wd({GS{l_d}}));
    wire [40*RS-1:0]    r_q;                                // per getal van een halve kop: {sin, cos}, 2.14
    geh #(.S(RS), .DIEP(CTX)) rope(.clk(clk), .en(1'b1), .ra(pos[$clog2(CTX)-1:0]), .q(r_q), .we({RS{l_we && l_vak == 6}} & ({{(RS-1){1'b0}}, 1'b1} << l_deel)), .wa(l_rij[$clog2(CTX)-1:0]), .wd({RS{l_d}}));

    // ------------------------------------------------------------ grootste waarde per vak, van alles wat door de schrijfpoort gaat
    reg  [35:0]     mx [0:31];
    reg  [35:0]     g1 [0:P-1], g2 [0:7], g3 [0:1];
    reg  [35:0]     g4;
    reg  [4:0]      gv, ge;
    reg  [4:0]      gk [0:4];
    wire            merk_vrij = !u_v && gv[4:1] == 0;
    localparam      Q8 = P / 8;                             // P is 8, 16 of 32
    always @(posedge clk) begin
        gv <= rst ? 5'd0 : {gv[3:1], u_v, 1'b0}; ge <= {ge[3:1], u_eerst, 1'b0};
        gk[1] <= u_vak; gk[2] <= gk[1]; gk[3] <= gk[2]; gk[4] <= gk[3];
        for (i = 0; i < P; i = i + 1) g1[i] <= u[VB*i + VB-1] ? -u[VB*i +: VB] : u[VB*i +: VB];
        for (i = 0; i < 8; i = i + 1) g2[i] <= grootst4(g1[i*Q8], Q8 > 1 ? g1[(i*Q8 + 1) % P] : 36'd0, Q8 > 2 ? g1[(i*Q8 + 2) % P] : 36'd0, Q8 > 2 ? g1[(i*Q8 + 3) % P] : 36'd0);
        for (i = 0; i < 2; i = i + 1) g3[i] <= grootst4(g2[4*i], g2[4*i + 1], g2[4*i + 2], g2[4*i + 3]);
        g4 <= g3[0] > g3[1] ? g3[0] : g3[1];
        if (gv[4]) mx[gk[4]] <= ge[4] || g4 > mx[gk[4]] ? g4 : mx[gk[4]];
    end
    function automatic [35:0] grootst4(input [35:0] a, b, c, d);
        reg [35:0] x, y;
        begin x = a > b ? a : b; y = c > d ? c : d; grootst4 = x > y ? x : y; end
    endfunction

    // ------------------------------------------------------------ S
    reg  [55:0]     som2;                                   // som van kwadraten van V
    wire [35:0]     sc_q;                                   // derde leespoort van de schalen, voor V en A
    reg  [8:0]      sc_ra;
    wire            ks_we, vs_we;
    wire [15:0]     ks_wa;
    wire [35:0]     ks_d;
    wire [26:0]     r_r;
    wire signed [6:0] r_k;
    reg  [4:0]      r_vak;
    wire [3:0]      a_h;
    wire [31:0]     a_som;
    wire signed [11:0] a_ve;
    wire            su_we;
    wire [8:0]      su_a;
    wire [35:0]     su_d;
    trit_schaal schaal(.clk(clk), .rst(rst), .go(go_s), .op(op), .kan(s_kan), .vrij(s_vrij), .lees(lees_s), .lees_open(s_reg_open),
        .mx_nu(mx[op[44:40]]), .som2(som2), .es(es_q[15:0]), .posk(posk), .h(a_h), .h_som(a_som), .h_ve(a_ve),
        .c_ra(sc_ra), .c_q(sc_q), .r_vak(r_vak), .r_r(r_r), .r_k(r_k), .ks_we(ks_we), .vs_we(vs_we), .ks_wa(ks_wa), .ks_d(ks_d),
        .l_we(l_we && l_vak == 4), .l_a(l_rij[8:0]), .l_d(l_d[35:0]), .uit_we(su_we), .uit_a(su_a), .uit_d(su_d));
    always @(posedge clk) if (su_we && su_a == 9'd127) uit_schaal <= su_d;

    // ------------------------------------------------------------ V: opdracht en teller
    // soort: 0 normaliseren (x g, en de som van kwadraten), 1 afronden, 2 schaal toepassen, 3 kwadraat van wat boven nul is, 4 draaien
    // bron: 0 vectoren, 1 x, 2 embedding
    localparam T = 13;                                      // de uitkomst staat in u op klokslag T
    reg  [119:0]    vo;
    reg             v_loopt;
    reg  [5:0]      vw;
    wire [5:0]      vwn = v_loopt ? vw + 1'b1 : 6'd0;       // vw van de volgende klokslag
    reg  [T:1]      vv;
    reg  [5:0]      w [1:T];
    wire [2:0]      vs  = vo[10:8];
    wire [1:0]      vbr = vo[12:11];
    wire            vkop = vo[48], vkv = vo[48] && !vo[94], vplus = vo[49];
    assign          v_vrij = !v_loopt && vv == 0 && merk_vrij;
    always @(posedge clk) begin
        if (!v_loopt && vv == 0) vo <= op;                  // staat dus klaar bij go_v
        vw <= vwn; kv_wa <= vo[88:73] + posk;               // buiten go_v gehouden: dat sein komt laat
        e_ra <= go_a ? 16'd0 : a_uit ? e_ra + 1'b1 : tokk + vwn[5:1];
        x_ra <= vo[49] && (v_loopt || vv != 0) ? w[9] : vwn; // bij optellen pas aan het eind nodig
        if (rst) begin v_loopt <= 0; vv <= 0; end
        else begin
            if (go_v) v_loopt <= 1; else if (vw == vo[26:21]) v_loopt <= 0;
            vv <= {vv[T-1:1], v_loopt};
        end
        w[1] <= vw; for (i = 2; i <= T; i = i + 1) w[i] <= w[i-1];
    end
    always @* begin
        vr_ra = vo[20:13] + vw;
        g_ra  = vo[68:59] + w[3];
        sc_ra = a_vrij ? vo[58:50] + (vkop ? {4'd0, w[3][5:1]} : 9'd0) : a_sreg;
        r_vak = vo[42:38] + (vkop ? w[2][5:1] : 5'd0);
    end

    // ------------------------------------------------------------ V: rekenen, op grootte en teken
    function automatic [5:0] bits36(input [35:0] v); integer n; begin bits36 = 0; for (n = 0; n < 36; n = n + 1) if (v[n]) bits36 = n[5:0] + 6'd1; end endfunction
    reg  signed [6:0] kp3;
    reg  [5:0]      kn4;
    reg             kf5;
    reg  [26:0]     rr3, rr4, rr5;
    reg  [6:0]      kn6, kn7, kn8, kn9;                     // schuif achteraf; 127 = alles weg
    reg             kf10;
    reg  signed [6:0] kpn;                                  // voor normaliseren: vast tijdens de opdracht
    wire signed [12:0] kpas = -({sc_q[35], sc_q[35:24]} + {8'd0, vo[93:89]});
    wire [35:0]     top = vo[72:69] == 0 ? {1'b0, {35{1'b1}}} : (36'd1 << vo[72:69]) - 1'b1;
    reg  [35:0]     topr;
    reg             ph5;                                    // draaien: tweede helft
    always @(posedge clk) begin
        kpn <= $signed({1'b0, bits36(mx[vo[42:38]])}) - 7'sd15;
        kp3 <= vs == 0 ? kpn : vs == 1 ? r_k : 7'sd0;
        kn4 <= kp3 > 0 ? kp3[5:0] : 6'd0; kf5 <= kn4 != 0;
        rr3 <= r_r; rr4 <= rr3; rr5 <= rr4;
        kn6 <= vs == 1 ? 7'd40 : vs != 2 ? 7'd0 : sc_q[23:0] == 0 || kpas > 62 ? 7'd127 : kpas < 0 ? 7'd0 : kpas[6:0];
        kn7 <= kn6; kn8 <= kn7; kn9 <= kn8; kf10 <= kn9 != 0;
        topr <= top;
        if (rst || (start && !bezig)) fout <= 0;
        else begin
            if (vv[5] && vs == 2 && sc_q[23:0] != 0 && kpas < 0) fout[1] <= 1;
            if (vv[12] && vplus && vol != 0) fout[0] <= 1;
            if (m_neem && m_fout) fout[2] <= 1;
        end
    end
    wire [VB*P-1:0] v_uit;
    wire [32*P-1:0] kwad;
    generate for (g = 0; g < P; g = g + 1) begin : ln
        wire signed [35:0] bron = vbr == 0 ? vr_q[VB*g +: VB] : vbr == 1 ? {{4{x_q[32*g + 31]}}, x_q[32*g +: 32]} :
            {{28{e_q[8*g + (w[2][0] ? 8*P : 0) + 7]}}, e_q[8*g + (w[2][0] ? 8*P : 0) +: 8]};
        reg  [35:0] m3, m4, m5, m6, m11, m12a;
        reg  [11:3] s;
        reg  [26:0] b6;
        reg  [62:0] p7, p8, p9, p10;
        wire signed [15:0] gg = g_q[16*g +: 16];
        always @(posedge clk) begin
            s <= {s[10:3], bron[35]};
            if (vs == 0) s[6] <= s[5] ^ gg[15];
            m3 <= !bron[35] ? bron : vs == 3 ? 36'd0 : -bron;
            m4 <= kp3 < 0 ? m3 << (-kp3) : m3;
            m5 <= kn4 != 0 ? m4 >> (kn4 - 1'b1) : m4;
            m6 <= kf5 ? (m5 + 1'b1) >> 1 : m5;
            b6 <= vs == 0 ? (gg[15] ? {11'd0, -gg} : {11'd0, gg}) : vs == 1 ? rr5 : vs == 2 ? {3'd0, sc_q[23:0]} : m5[26:0];
            p7 <= m6 * b6; p8 <= p7; p9 <= p8;
            p10 <= kn9 == 0 ? p9 : kn9 > 62 ? 63'd0 : p9 >> (kn9 - 1'b1);
        end
        wire [62:0] af = kf10 ? (p10 + 1'b1) >> 1 : p10;
        // draaien: a en b zijn twee opeenvolgende woorden; eerst a cos - b sin, dan a sin + b cos
        reg  signed [17:0] d3, d4, ra, rb;
        reg  signed [33:0] r6a, r6b, r7a, r7b;
        reg  signed [34:0] r8;
        reg  [34:0] r9;
        reg  [20:0] r10;
        reg         rs9, rs10;
        wire signed [15:0] c = r_q[32*g +: 16], sn = r_q[32*g + 16 +: 16];
        always @(posedge clk) begin
            d3 <= vr_q[VB*g +: 18]; d4 <= d3;
            if (!w[4][0]) begin ra <= d4; rb <= d3; end     // een even woord op klokslag 4: het oneven staat dan op 3; daarna twee klokslagen vast
            r6a <= ra * (ph5 ? sn : c); r6b <= rb * (ph5 ? c : sn);
            r7a <= r6a; r7b <= r6b;
            r8 <= ph7 ? r7a + r7b : r7a - r7b;
            r9 <= r8 < 0 ? -r8 : r8; rs9 <= r8 < 0;
            r10 <= (r9 + 35'd8192) >> 14; rs10 <= rs9;
        end
        // samen: grootte op klokslag 11, begrensd met teken op 12, x erbij op 13
        reg         s11;
        reg  signed [36:0] v12;
        always @(posedge clk) begin
            if (vs == 4) begin m11 <= {15'd0, r10}; s11 <= rs10; end
            else begin m11 <= af[62:35] != 0 || af[35:0] > topr ? topr : af[35:0]; s11 <= s[10]; end
            v12 <= s11 ? -$signed({1'b0, m11}) : $signed({1'b0, m11});
        end
        wire signed [36:0] met = v12 + $signed(x_q[32*g +: 32]);
        assign vol[g] = met[36:31] != {6{met[36]}};
        assign v_uit[VB*g +: VB] = !vplus ? v12[35:0] : vol[g] ? {{5{met[36]}}, {31{!met[36]}}} : met[35:0];
        reg  [31:0] k7;
        always @(posedge clk) k7 <= m6[15:0] * m6[15:0];
        assign kwad[32*g +: 32] = k7;
    end endgenerate
    always @(posedge clk) begin ph5 <= w[4][0]; ph6 <= ph5; ph7 <= ph6; end
    // som van kwadraten
    reg  [31:0] h8 [0:P-1];
    reg  [35:0] h9 [0:7];
    reg  [39:0] h10;
    always @(posedge clk) begin
        for (i = 0; i < P; i = i + 1) h8[i] <= kwad[32*i +: 32];
        for (i = 0; i < 8; i = i + 1) h9[i] <= h8[i*Q8] + (Q8 > 1 ? {4'd0, h8[(i*Q8 + 1) % P]} : 36'd0) + (Q8 > 2 ? {4'd0, h8[(i*Q8 + 2) % P]} : 36'd0) + (Q8 > 2 ? {4'd0, h8[(i*Q8 + 3) % P]} : 36'd0);
        h10 <= {4'd0, h9[0]} + h9[1] + h9[2] + h9[3] + h9[4] + h9[5] + h9[6] + h9[7];
        if (go_v && op[10:8] == 0) som2 <= 0; else if (vv[10] && vs == 0) som2 <= som2 + h10;
    end

    // ------------------------------------------------------------ M: gewichten naar de rekenrij
    reg  [119:0]    mo;
    reg             m_loopt, m_start, m_lees, mv0, mv1, mv2;
    reg  [15:0]     m_ra, m_rb, m_eind;                     // m_rb: een klokslag na m_ra, want dit adres gaat naar meer dan duizend geheugens
    wire            m_klaar, m_uit, m_laatste;
    localparam      MAXR = FFN > D ? FFN : D, MAXK = ((MAXR + 4*P - 1) / (4*P)) * L, SB = $clog2(MAXK * 128 + 1) + 1, BR = $clog2(MAXR + 1), BK = $clog2(MAXK + 1), GR = (MAXK + L - 1) / L, AG = GR > 1 ? $clog2(GR) : 1;
    wire [SB*P-1:0] m_som;
    wire [BR-1:0]   m_rij;
    wire            m_door = !mv2 || m_klaar;
    wire [40*WS-1:0] w_q;
    geh #(.S(WS), .DIEP(WDIEP)) wram(.clk(clk), .en(m_door), .ra(m_rb[$clog2(WDIEP)-1:0]), .q(w_q), .we({WS{l_we && l_vak == 0}} & ({{(WS-1){1'b0}}, 1'b1} << l_deel)), .wa(l_rij[$clog2(WDIEP)-1:0]), .wd({WS{l_d}}));
    reg             xb_we;
    reg  [AG-1:0]   xb_a;
    reg  [8*L-1:0]  xb, xc;                                 // xc: extra trap onderweg naar de rekenrij; M begint pas als de schrijfpoort al langer stil is
    reg             xc_we;
    reg  [AG-1:0]   xc_a;
    always @(posedge clk) begin xc_we <= xb_we && !rst; xc_a <= xb_a; xc <= xb; end
    wire [31:0]     m_kol = mo[35:32] * L, m_nr = mo[31:21];
    rekenrij #(.BANEN(P), .BYTES(BYTES), .MAXKOL(MAXK), .MAXRIJ(MAXR), .LOGF(4)) rij(.clk(clk), .rst(rst), .x_we(xc_we), .x_bank(1'b0), .x_adr(xc_a), .x_data(xc), .x_bezig(),
        .start(m_start), .start_bank(1'b0), .start_rij(m_nr[BR-1:0]), .start_kol(m_kol[BK-1:0]), .start_klaar(), .maat_fout(),
        .gew_geldig(mv2), .gew(w_q[8*BYTES*P-1:0]), .gew_klaar(m_klaar),
        .uit_geldig(m_uit), .uit_som(m_som), .uit_masker(), .uit_rij(m_rij), .uit_laatste(m_laatste), .uit_fout(m_fout), .uit_klaar(m_neem));
    assign          m_vrij = !m_loopt && merk_vrij;
    wire [VB*P-1:0] a_wd;
    wire [7:0]      a_wa;
    assign          m_neem = m_uit && !vv[12] && !a_wv;
    wire [15:0]     m_grp = m_rij / P;
    // woorden: rijgroepen x kolomgroepen
    reg  [15:0]     m_over;                                 // nog te lezen
    wire [15:0]     m_aantal = ((op[31:21] + P - 1) / P) * op[35:32];
    always @(posedge clk) begin
        m_start <= go_m;
        if (m_door) m_rb <= m_ra;
        if (go_m) mo <= op;
        if (!m_loopt) begin m_ra <= op[20:8]; m_over <= m_aantal; end     // telt pas als m_loopt aan is
        else if (m_door && m_over != 0) begin m_ra <= m_ra + 1'b1; m_over <= m_over - 1'b1; end
        if (rst) begin m_loopt <= 0; mv0 <= 0; mv1 <= 0; mv2 <= 0; end
        else begin
            if (go_m) m_loopt <= 1; else if (m_neem && m_laatste) m_loopt <= 0;
            if (m_door) begin mv0 <= m_loopt && m_over != 0; mv1 <= mv0; mv2 <= mv1; end
        end
        // vector voor de rekenrij: vier woorden van P in een groep van L kolommen, de rest nul
        xb_we <= u_v && u_doel == 2 && (u_adr[1:0] == 3 || u_eind); xb_a <= u_adr >> 2;
        if (u_v && u_doel == 2) xb <= (u_adr[1:0] == 0 ? {(8*L){1'b0}} : xb) | ({{(8*L-8*P){1'b0}}, u8} << (8*P*u_adr[1:0]));
    end

    // ------------------------------------------------------------ de schrijfpoort: V gaat voor, dan A, dan M
    always @(posedge clk) begin
        u_v <= !rst && (vv[12] || a_wv || m_uit);
        if (vv[12]) begin
            u <= v_uit; u_doel <= vo[29:27]; u_adr <= vo[37:30] + w[12]; u_vak <= vo[47:43] + (vkv ? w[12][5:1] : 5'd0);
            u_eerst <= vkv ? !w[12][0] : w[12] == 0; u_eind <= w[12] == vo[26:21];
        end else if (a_wv) begin u <= a_wd; u_doel <= 0; u_adr <= a_wa; u_vak <= 5'd31; u_eerst <= 1; u_eind <= 0; end
        else begin
            for (i = 0; i < P; i = i + 1) u[VB*i +: VB] <= {{(VB-SB){m_som[SB*i + SB-1]}}, m_som[SB*i +: SB]};
            u_doel <= 0; u_adr <= mo[43:36] + m_grp[7:0]; u_vak <= mo[48:44] + (mo[49] ? m_grp[5:1] : 5'd0); u_eerst <= mo[49] ? !m_grp[0] : m_grp == 0; u_eind <= 0;
        end
    end

    // ------------------------------------------------------------ A
    trit_aandacht #(.P(P), .KOPPEN(KOPPEN), .CTX(CTX), .VOCAB(VOCAB), .KVD(KVD)) aand(.clk(clk), .rst(rst), .go(go_a), .op(op), .pos(pos), .vrij(a_vrij),
        .qa(a_qa), .q(q_q), .ka(a_ka), .k(k_w), .va(a_va), .v(v_w), .uit_loopt(a_uit), .e(e_q[8*HD-1:0]), .ta(a_ta), .es(es_q[15:0]),
        .sreg(a_sreg), .s(sc_q), .ks_we(ks_we), .vs_we(vs_we), .ks_wa(ks_wa), .ks_d(ks_d), .h_lees(a_h), .h_som(a_som), .h_ve(a_ve),
        .wv(a_wv), .wa(a_wa), .wd(a_wd), .l_we(l_we && l_vak == 7), .l_a(l_rij[9:0]), .l_d(l_d[16:0]),
        .uit_v(uit_v), .uit_i(uit_i), .uit_l(uit_l), .beste(beste));
endmodule
