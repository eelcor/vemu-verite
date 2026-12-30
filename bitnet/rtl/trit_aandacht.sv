// trit_aandacht.sv - attention met softmax, en de uitvoerlaag, op dezelfde 2P vermenigvuldigers. Bit voor bit gelijk aan attention() en het eind van stap() in bitnet/kern.c.
//
// Attention, per kop, in twee ronden over alle plaatsen tot nu toe, elk een plaats per klokslag:
//   1  score = q . k x schaal, in machten van 2 met 10 bits achter de komma; onthoudt de hoogste score en de grootste exponent van v
//   2  kans = 2^(score - hoogste); weging = kans x schaal van v; som += weging x v
// Uitvoerlaag: voor elk woord h . embedding in KOPPEN klokslagen, maal de schaal van dat woord.
`default_nettype none
module trit_aandacht #(parameter P = 32, KOPPEN = 6, CTX = 256, VOCAB = 4096, KVD = 12288, HD = 2 * P, VB = 36) (
    input  wire         clk, rst, go,
    input  wire [119:0] op,
    input  wire [15:0]  pos,
    output wire         vrij,
    output reg  [3:0]   qa,  input wire [16*HD-1:0] q,      // geheugens: antwoord na twee klokslagen
    output wire [15:0]  ka,  input wire [8*HD-1:0]  k,
    output wire [15:0]  va,  input wire [8*HD-1:0]  v,
    output wire         uit_loopt, input wire [8*HD-1:0] e, // embedding: het adres telt buiten mee, vanaf 0 na go
    output wire [15:0]  ta,  input wire [15:0]      es,
    output wire [8:0]   sreg, input wire [35:0]     s,
    input  wire         ks_we, vs_we,                       // schalen van k en v per plaats en kop
    input  wire [15:0]  ks_wa,
    input  wire [35:0]  ks_d,
    input  wire [3:0]   h_lees,
    output wire [31:0]  h_som,
    output wire signed [11:0] h_ve,
    output reg          wv,
    output reg  [7:0]   wa,
    output wire [VB*P-1:0] wd,
    input  wire         l_we,
    input  wire [9:0]   l_a,
    input  wire [16:0]  l_d,
    output reg          uit_v,
    output reg  [15:0]  uit_i,
    output reg  signed [47:0] uit_l,
    output reg  [15:0]  beste
);
    localparam KA = $clog2(KVD), CA = $clog2(CTX);
    localparam RUST = 0, ZET = 1, EEN = 2, EENL = 3, TWEE = 4, TWEEL = 5, SCHRIJF = 6, UIT = 7, UITL = 8;
    integer i;
    genvar g;

    // ------------------------------------------------------------ besturing
    reg  [3:0]   st;
    reg  [3:0]   h, wt;
    reg  [15:0]  n, adr, kv, t;
    reg  [8:0]   sr;
    reg  [7:0]   doel;
    reg  [15:1]  av;                                        // geldig per klokslag, voor beide ronden en de uitvoerlaag
    reg          half;
    wire         ronde2 = st == TWEE || st == TWEEL, uitv = st == UIT || st == UITL;
    wire         zend = st == EEN || st == TWEE || st == UIT;
    assign       vrij = st == RUST && !wv;
    assign       uit_loopt = st == UIT;
    assign       sreg = sr + h;
    assign       ta = t;
    always @(posedge clk) begin
        av <= rst ? 15'd0 : {av[14:1], zend};
        wv <= 0;
        if (rst) st <= RUST;
        else case (st)
            RUST: begin if (go) st <= op[8] ? UIT : ZET; h <= 0; wt <= 0; kv <= op[45:30]; sr <= op[21:13]; doel <= op[29:22]; t <= 0; qa <= 0; end
            ZET: begin wt <= wt + 1'b1; n <= 0; adr <= kv + h; if (wt == 5) st <= EEN; end      // q en zijn schaal ophalen
            EEN, TWEE: begin n <= n + 1'b1; adr <= adr + KOPPEN; if (n == pos) st <= st + 1'b1; end
            EENL: if (av == 0) begin st <= TWEE; n <= 0; adr <= kv + h; end
            TWEEL: if (av == 0) begin st <= SCHRIJF; half <= 0; end
            SCHRIJF: begin
                wv <= 1; wa <= doel; doel <= doel + 1'b1; half <= !half;
                if (half) begin h <= h + 1'b1; qa <= qa + 1'b1; wt <= 0; st <= h == KOPPEN - 1 ? RUST : ZET; end
            end
            UIT: begin
                qa <= qa == KOPPEN - 1 ? 4'd0 : qa + 1'b1;
                if (qa == KOPPEN - 1) begin t <= t + 1'b1; if (t == VOCAB - 1) st <= UITL; end
            end
            UITL: if (av == 0) st <= RUST;
            default: st <= RUST;
        endcase
    end
    assign ka = adr;

    // ------------------------------------------------------------ schalen per plaats, en de scores
    wire [35:0]  ks, vs;
    geh #(.DIEP(KVD), .W(36)) kg(.clk(clk), .en(1'b1), .ra(adr[KA-1:0]), .q(ks), .we(ks_we), .wa(ks_wa[KA-1:0]), .wd(ks_d));
    geh #(.DIEP(KVD), .W(36)) vg(.clk(clk), .en(1'b1), .ra(adr[KA-1:0]), .q(vs), .we(vs_we), .wa(ks_wa[KA-1:0]), .wd(ks_d));
    reg          sc_we;
    reg  [15:0]  sc_wa;
    reg  signed [25:0] sc_d;
    wire [25:0]  sc;
    geh #(.DIEP(CTX), .W(26)) sg(.clk(clk), .en(1'b1), .ra(n[CA-1:0]), .q(sc), .we(sc_we), .wa(sc_wa[CA-1:0]), .wd(sc_d));

    // ------------------------------------------------------------ vermenigvuldigers: invoer op klokslag m0, uitkomst op m0 + 2, optelboom op m0 + 5
    // ronde 1 en uitvoerlaag: m0 = 3 (q x k, h x e). Ronde 2: m0 = 12 (weging x v)
    reg  [17:0]  w11;
    wire signed [25:0] pr [0:HD-1];
    wire [VB*HD-1:0] som_v;
    generate for (g = 0; g < HD; g = g + 1) begin : vm
        reg  signed [17:0] a;
        reg  signed [7:0]  b;
        reg  signed [25:0] p1, p2;
        reg  signed [VB-1:0] som;
        always @(posedge clk) begin
            a <= ronde2 ? w11 : {{2{q[16*g + 15]}}, q[16*g +: 16]};
            b <= ronde2 ? v[8*g +: 8] : uitv ? e[8*g +: 8] : k[8*g +: 8];
            p1 <= a * b; p2 <= p1;
            if (st == EENL) som <= 0; else if (ronde2 && av[14]) som <= som + p2;
        end
        assign pr[g] = p2;
        assign som_v[VB*g +: VB] = som;
    end endgenerate
    reg          half_u;
    always @(posedge clk) half_u <= half;
    assign wd = half_u ? som_v[VB*P +: VB*P] : som_v[0 +: VB*P];
    localparam H4 = (HD + 3) / 4, H16 = (H4 + 3) / 4;
    reg  signed [31:0] b1 [0:H4+3], b2 [0:H16+3], z8;       // extra plaatsen blijven nul
    initial begin for (i = 0; i < H4 + 4; i = i + 1) b1[i] = 0; for (i = 0; i < H16 + 4; i = i + 1) b2[i] = 0; end
    always @(posedge clk) begin
        for (i = 0; i < H4; i = i + 1)  b1[i] <= pr[4*i] + pr[4*i + 1] + pr[4*i + 2] + pr[4*i + 3];
        for (i = 0; i < H16; i = i + 1) b2[i] <= b1[4*i] + b1[4*i + 1] + b1[4*i + 2] + b1[4*i + 3];
        z8 <= b2[0] + b2[1] + b2[2] + b2[3];
    end

    // ------------------------------------------------------------ ronde 1: schaal van q x schaal van k, dan de score
    reg  [23:0]        m3a, m3b;
    reg  [47:0]        m4, m5;
    reg  signed [11:0] e3, e4, e5, e6, e7, e8;
    reg  [24:0]        m6;
    reg  [23:0]        m7, m8;
    reg                nul6;
    wire [24:0]        r6 = {1'b0, m6[24:1]} + m6[0];
    wire [31:0]        zg = z8 < 0 ? -z8 : z8;
    reg  [55:0]        c9, c10, c11, c12;
    reg                t9, t10, t11, t12, t13, groot12;
    reg  signed [12:0] k9, k10, k11;
    reg                f12;
    wire signed [12:0] kn = -({e8[11], e8} + 13'sd10);
    reg  [25:0]        c13;
    wire [55:0]        c12r = f12 ? (c12 + 1'b1) >> 1 : c12;
    reg  signed [25:0] hoogst;
    reg  signed [11:0] ve;
    always @(posedge clk) begin
        m3a <= s[23:0]; m3b <= ks[23:0]; e3 <= $signed(s[35:24]) + $signed(ks[35:24]);
        m4 <= m3a * m3b; e4 <= e3; m5 <= m4; e5 <= e4;
        m6 <= m5[47] ? m5[47:23] : m5[46:22]; e6 <= e5 + (m5[47] ? 12'sd24 : 12'sd23);
        m7 <= r6[24] ? r6[24:1] : r6[23:0]; e7 <= e6 + $signed({11'd0, r6[24]});
        m8 <= m7; e8 <= e7;
        c9 <= zg * m8; t9 <= z8 < 0; k9 <= kn;
        c10 <= c9; t10 <= t9; k10 <= k9; c11 <= c10; t11 <= t10; k11 <= k10;
        c12 <= k11 > 62 ? 56'd0 : k11 > 0 ? c11 >> (k11 - 1'b1) : c11; f12 <= k11 > 0; t12 <= t11; groot12 <= k11 < 0 && c11 != 0;
        c13 <= groot12 || c12r > 56'd16777216 ? 26'd16777216 : c12r[25:0]; t13 <= t12;
        sc_d <= t13 ? -$signed(c13) : $signed(c13); sc_we <= av[13] && st <= EENL && st >= EEN;
        if (st == ZET) begin sc_wa <= 16'hffff; hoogst <= -26'sd33554432; ve <= -12'sd1024; end
        else begin
            if (av[13] && !ronde2) sc_wa <= sc_wa + 1'b1;
            if (sc_we && sc_d > hoogst) hoogst <= sc_d;
            if (av[2] && !ronde2 && vs[23:0] != 0 && $signed(vs[35:24]) > ve) ve <= vs[35:24];
        end
    end

    // ------------------------------------------------------------ ronde 2: machten van 2
    reg  [25:0]        a3;
    reg  [15:0]        a4, a5;
    wire [16:0]        ex;
    geh #(.DIEP(1024), .W(17)) tab(.clk(clk), .en(1'b1), .ra(a3[9:0]), .q(ex), .we(l_we), .wa(l_a), .wd(l_d));
    reg  [35:0]        v3, v4, v5, v6;
    reg  [16:0]        p6;
    reg  [40:0]        w7, w8, w9, w10;
    reg  signed [12:0] n7, n8, n9;
    reg  [31:0]        som;
    wire [40:0]        w10r = (w10 + 1'b1) >> 1;            // er wordt altijd minstens 24 geschoven
    reg  [31:0]        s_h [0:15];
    reg  signed [11:0] e_h [0:15];
    assign h_som = s_h[h_lees]; assign h_ve = e_h[h_lees];
    always @(posedge clk) begin
        a3 <= hoogst - $signed(sc); a4 <= a3[25:10]; a5 <= a4;
        v3 <= vs; v4 <= v3; v5 <= v4; v6 <= v5;
        p6 <= a5 > 17 ? 17'd0 : ex >> a5[4:0];
        w7 <= p6 * v6[23:0]; n7 <= 13'sd24 + ve - $signed(v6[35:24]); w8 <= w7; n8 <= n7; w9 <= w8; n9 <= n8;
        w10 <= n9 > 62 ? 41'd0 : w9 >> (n9 - 1'b1);
        w11 <= w10r[17:0];
        if (st == ZET) som <= 0; else if (av[6] && ronde2) som <= som + p6;
        if (st == SCHRIJF) begin s_h[h] <= som; e_h[h] <= ve; end
    end
    // v komt negen klokslagen na zijn schaal
    reg  [15:0]        adr_v;
    assign va = adr_v;
    always @(posedge clk) if (st == EENL) adr_v <= kv + h; else if (av[9] && ronde2) adr_v <= adr_v + KOPPEN;

    // ------------------------------------------------------------ uitvoerlaag: KOPPEN deelsommen per woord, maal zijn schaal, en de eerste met de grootste waarde
    reg  [12:1]        l_l, l_e;                            // laatste en eerste deel van een woord
    reg  signed [31:0] z9;
    reg  signed [47:0] y10, y11, y12, top;
    reg  [15:0]        es3, es4, es5, es6, es7, es8, es9;
    always @(posedge clk) begin
        l_l <= {l_l[11:1], st == UIT && qa == KOPPEN - 1}; l_e <= {l_e[11:1], qa == 0};
        es3 <= es; es4 <= es3; es5 <= es4; es6 <= es5; es7 <= es6; es8 <= es7; es9 <= es8;
        z9 <= l_e[8] ? z8 : z9 + z8;
        y10 <= z9 * $signed({1'b0, es9}); y11 <= y10; y12 <= y11;
        uit_v <= l_l[12] && !rst; uit_l <= y12; uit_i <= st == RUST ? 16'hffff : uit_i;
        if (go) begin uit_i <= 16'hffff; top <= {1'b1, 47'd0}; if (op[8]) beste <= 0; end
        else if (l_l[12]) begin uit_i <= uit_i + 1'b1; if (y12 > top) begin top <= y12; beste <= uit_i + 1'b1; end end
    end
endmodule
