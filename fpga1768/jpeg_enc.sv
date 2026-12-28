// jpeg_enc.sv - JPEG-encoder (baseline, YCbCr 4:2:0) voor een RGB565-beeld in het geheugen.
//
// De encoder schrijft alleen de entropiecode (met 00 na elke FF); de host zet er de kop en het slot omheen, zie tools/mjpeg.py.
// Een beeld gaat in stukken van 16x16 pixels (MCU's), elk zes blokken van 8x8: 4 Y, Cb, Cr. Vier trappen werken tegelijk, met telkens twee buffers ertussen:
//   ophalen (64 woorden) -> monsters en DCT over de rijen -> DCT over de kolommen en kwantisatie -> Huffman-codering
// Rijen en kolommen kosten elk 64 cycli per blok; de codering slaat nullen over en kost ongeveer 3 cycli per coëfficiënt dat niet nul is.
// Breedte en hoogte: veelvouden van 16.
`default_nettype none
module jpeg_enc #(parameter MAX = 18) (                      // ten hoogste 2^MAX bytes uitvoer; daarna wordt niets meer geschreven
    input  wire         clk, rst,
    input  wire         q_we,                                // kwantisatie: {kleur, plaats}, 65536/q
    input  wire  [6:0]  q_a,
    input  wire  [16:0] q_d,
    input  wire         gam_we,                              // kleurtabel: {rood, groen, blauw} voor waarde gam_a; schrijven telt alleen tussen twee beelden
    input  wire  [5:0]  gam_a,
    input  wire  [23:0] gam_d,
    input  wire         gam,                                 // bij de start: de kleuren van dit beeld door de tabel halen
    input  wire         start,
    input  wire  [31:0] bron, doel,                          // 8-byte uitgelijnd
    input  wire  [15:0] stap_i,                              // bytes per beeldregel
    input  wire  [7:0]  nx_i, ny_i,                          // blokken van 16 pixels
    output reg          bezig, vol,
    output reg   [31:0] lengte,
    output reg          m_req, m_we,
    output reg   [31:0] m_addr,
    output reg   [63:0] m_wdata,
    input  wire         m_gnt, m_rv,
    input  wire  [63:0] m_rdata
);
    wire        nieuw = start && !bezig;
    // Elke buffer: bezet = aan de vullende trap gegeven, klaar = gevuld. De trap erna geeft hem vrij.
    reg  [1:0]  p_bezet, p_klaar, t_bezet, t_klaar, k_bezet, k_klaar;

    // ------------------------------------------------------------ 1. ophalen: 64 woorden per MCU, even en oneven regels apart
    reg  [15:0] stap;                                        // vastgehouden bij de start
    reg  [7:0]  nx, ny, mx, my;
    reg  [31:0] a_rij, a_mcu, a_reg;                         // begin van de MCU-rij, van de MCU, en van de regel erin
    reg  [6:0]  n_vr;
    reg  [5:0]  n_ant;
    reg         vb, ab, haal_l, haal_af;                     // buffer om te vragen, buffer waar het antwoord in gaat, bezig met vragen, alles gevraagd
    reg  [63:0] pix0 [0:63], pix1 [0:63];                    // {buffer, regel / 2, woord}
    always @(posedge clk) if (m_rv) begin
        if (n_ant[2]) pix1[{ab, n_ant[5:3], n_ant[1:0]}] <= m_rdata; else pix0[{ab, n_ant[5:3], n_ant[1:0]}] <= m_rdata;
    end

    // ------------------------------------------------------------ 2a. monsters: elke cyclus een monster; bij kleur de som van vier pixels
    reg         s_l, sb, tb;                                 // loopt; buffer met pixels; buffer voor de rijen
    reg  [2:0]  s_blok;                                      // 0-3 Y, 4 Cb, 5 Cr
    reg  [5:0]  s_t;
    wire        s_kl = s_blok[2];
    wire [3:0]  px = s_kl ? {s_t[2:0], 1'b0} : {s_blok[0], s_t[2:0]}, py = s_kl ? {s_t[5:3], 1'b0} : {s_blok[1], s_t[5:3]};
    wire        s_af = s_l && s_t == 6'd63;
    wire        s_vrij = !t_bezet[tb];
    reg  [63:0] w0, w1;
    reg  [1:0]  x1;
    reg         y1;
    reg  [6:1]  sv;                                          // geldig, per stap
    reg  [2:0]  sk [1:6];                                    // {Cr, kleur, buffer} van het monster
    reg  [47:0] q2;                                          // drie pixels opzij gelegd (0 bij Y)
    reg  [15:0] q2a;
    reg  [9:0]  r3, g3, b3;
    reg  signed [19:0] y4;
    reg  signed [15:0] mon;
    wire [15:0] h0a = w0[8'd63 - {2'b0, x1, 4'd0} -: 16], h1a = w1[8'd63 - {2'b0, x1, 4'd0} -: 16];
    wire [15:0] h0b = x1[1] ? w0[15:0] : w0[47:32], h1b = x1[1] ? w1[15:0] : w1[47:32];
    // van 565 naar 3 x 8 bits: rechtstreeks of via de tabel; de drie extra pixels doen bij Y niet mee, ook niet als de tabel van zwart iets anders maakt
    reg          gam_l;
    wire [23:0]  k8 [0:3];
    always @(posedge clk) if (nieuw) gam_l <= gam;
    genvar gk;
    generate for (gk = 0; gk < 4; gk = gk + 1) begin : kl
        wire [15:0] p = gk == 0 ? q2a : q2[16 * (3 - gk) +: 16];
        wire [23:0] t;
        reg  [23:0] recht;
        reg         mee;
        jpeg_tabel tab (.clk(clk), .we(gam_we && !bezig), .wa(gam_a), .d(gam_d), .p(p), .q(t));
        always @(posedge clk) begin recht <= {rood(p), groen(p), blauw(p)}; mee <= gk == 0 || sk[2][1]; end
        assign k8[gk] = !mee ? 24'd0 : gam_l ? t : recht;
    end endgenerate
    function [7:0] rood(input [15:0] p); rood = {p[15:11], p[15:13]}; endfunction
    function [7:0] groen(input [15:0] p); groen = {p[10:5], p[10:9]}; endfunction
    function [7:0] blauw(input [15:0] p); blauw = {p[4:0], p[4:2]}; endfunction
    wire signed [19:0] r_s = {10'd0, r3}, g_s = {10'd0, g3}, b_s = {10'd0, b3};
    integer n;
    always @(posedge clk) begin
        w0 <= pix0[{sb, py[3:1], px[3:2]}]; w1 <= pix1[{sb, py[3:1], px[3:2]}]; x1 <= px[1:0]; y1 <= py[0];
        sv <= {sv[5:1], s_l}; sk[1] <= {s_blok[0], s_kl, tb}; for (n = 2; n < 7; n = n + 1) sk[n] <= sk[n - 1];
        q2a <= !sk[1][1] && y1 ? h1a : h0a; q2 <= sk[1][1] ? {h0b, h1a, h1b} : 48'd0;
        r3 <= k8[0][23:16] + k8[1][23:16] + k8[2][23:16] + k8[3][23:16];
        g3 <= k8[0][15:8] + k8[1][15:8] + k8[2][15:8] + k8[3][15:8];
        b3 <= k8[0][7:0] + k8[1][7:0] + k8[2][7:0] + k8[3][7:0];
        case (sk[4][2:1])
            2'b01:   y4 <= -20'sd43 * r_s - 20'sd85 * g_s + 20'sd128 * b_s;
            2'b11:   y4 <= 20'sd128 * r_s - 20'sd107 * g_s - 20'sd21 * b_s;
            default: y4 <= 20'sd77 * r_s + 20'sd150 * g_s + 20'sd29 * b_s - 20'sd32768;
        endcase
        mon <= sk[5][1] ? (y4 + 20'sd512) >>> 10 : (y4 + 20'sd128) >>> 8;
        if (rst || nieuw) sv <= 0;
    end

    // ------------------------------------------------------------ 2b. DCT over de rijen; vier bits achter de komma
    wire        r_v;
    wire [5:0]  r_o;                                         // {rij, u}
    wire signed [31:0] r_d;
    wire [1:0]  r_k;                                         // {kleur, buffer}
    jpeg_dct #(.N(8)) rijen (.clk(clk), .rst(rst || nieuw), .in_v(sv[6]), .in_d(mon), .in_k(sk[6][1:0]), .uit_v(r_v), .uit_o(r_o), .uit_d(r_d), .uit_k(r_k));
    reg  signed [15:0] tus [0:127];
    reg         t_kl [0:1];
    always @(posedge clk) if (r_v) begin tus[{r_k[0], r_o}] <= r_d[15:0]; t_kl[r_k[0]] <= r_k[1]; end

    // ------------------------------------------------------------ 3. DCT over de kolommen, en kwantiseren
    reg         c_l, cb, kb;                                 // loopt; buffer van de rijen; buffer voor de coëfficiënten
    reg  [5:0]  c_t;
    wire        c_af = c_l && c_t == 6'd63;
    reg         c1;
    reg  [1:0]  ck1;
    reg  signed [15:0] tq;
    always @(posedge clk) begin tq <= tus[{cb, c_t[2:0], c_t[5:3]}]; ck1 <= {t_kl[cb], kb}; c1 <= c_l; if (rst || nieuw) c1 <= 0; end
    wire        o_v;
    wire [5:0]  o_o;                                         // {kolom, v}
    wire signed [31:0] o_d;
    wire [1:0]  o_k;
    jpeg_dct #(.N(12)) kolommen (.clk(clk), .rst(rst || nieuw), .in_v(c1), .in_d(tq), .in_k(ck1), .uit_v(o_v), .uit_o(o_o), .uit_d(o_d), .uit_k(o_k));
    reg  [16:0] qt [0:127];
    reg  [16:0] q4;
    reg  [15:0] abs4;
    reg         neg4, neg5, d4, d5, d6, b4, b5, b6;
    reg  [5:0]  o4, o5, o6;
    reg  [32:0] pr5;
    reg  signed [11:0] k6;
    wire [32:0] rond = pr5 + 33'd524288;
    wire [10:0] grootte = rond[32:20] > 13'd1023 ? (neg5 && o5 == 0 ? 11'd1024 : 11'd1023) : rond[30:20];
    reg  signed [11:0] kof [0:127];
    reg  [63:0] niet0 [0:1];                                 // welke coëfficiënten niet nul zijn
    always @(posedge clk) begin
        if (q_we) qt[q_a] <= q_d;
        q4 <= qt[{o_k[1], o_o[2:0], o_o[5:3]}]; abs4 <= o_d[15] ? -o_d[15:0] : o_d[15:0]; neg4 <= o_d[15]; d4 <= o_v; o4 <= {o_o[2:0], o_o[5:3]}; b4 <= o_k[0];
        pr5 <= abs4 * q4; neg5 <= neg4; d5 <= d4; o5 <= o4; b5 <= b4;
        k6 <= neg5 ? -{1'b0, grootte} : {1'b0, grootte}; d6 <= d5; o6 <= o5; b6 <= b5;
        if (d6) begin kof[{b6, o6}] <= k6; niet0[b6][o6] <= k6 != 0; end
        if (rst || nieuw) begin d4 <= 0; d5 <= 0; d6 <= 0; end
    end

    // ------------------------------------------------------------ 4a. coderen: de volgende coëfficiënt zoeken die niet nul is
    localparam Z_WACHT = 2'd0, Z_KIES = 2'd1, Z_PLAATS = 2'd2, Z_STUUR = 2'd3;
    reg  [1:0]  z;
    reg         hb, z_leeg;                                  // buffer met coëfficiënten
    reg         los, los_b;                                  // die buffer mag vrij zodra de laatste coëfficiënt gelezen is, een stap van de codering later
    reg  [2:0]  h_blok;
    reg  [63:0] rest, een;                                   // in zigzagvolgorde: wat nog moet, en de eerste daarvan
    reg  [5:0]  plek, voor;                                  // gevonden plaats, plaats van de vorige
    wire [63:0] zz_m;
    genvar      g;
    generate for (g = 0; g < 64; g = g + 1) begin : zig
        wire [5:0] nz;
        jpeg_zz zz (.k(g[5:0]), .n(nz));
        assign zz_m[g] = niet0[hb][nz];
    end endgenerate
    function [5:0] nummer(input [63:0] x);
        integer m;
        begin nummer = 0; for (m = 0; m < 64; m = m + 1) if (x[m]) nummer = nummer | m[5:0]; end
    endfunction
    wire        door;                                        // de codering schuift op
    wire [5:0]  gat = plek - voor - 6'd1;                    // nullen ertussen
    reg  [5:0]  gat_q;
    // teken = {laatste van het beeld, Cr, kleur, dc, eob, zrl, nullen, plaats, buffer}
    wire        z_zrl = z == Z_STUUR && !z_leeg && gat_q > 6'd15;
    wire        z_v = z == Z_STUUR, z_dc = z_v && plek == 0 && !z_leeg;
    wire        z_eind = z_v && door && !z_zrl && (z_leeg || plek == 6'd63);        // dit was het laatste teken van het blok
    reg  [15:0] over;                                        // blokken van het beeld die nog komen, in MCU's
    wire        z_slot = z_eind && h_blok == 3'd5 && over == 16'd1;

    // ------------------------------------------------------------ 4b. coderen: vijf stappen, alles schuift tegelijk op
    reg  [5:1]  hv;
    wire [5:0]  nat;
    jpeg_zz zz (.k(plek), .n(nat));
    reg  [6:0]  h1_a;
    reg  [4:0]  hs [1:4];                                    // {Cr, kleur, dc, eob, zrl}
    reg  [3:0]  hl [1:4];
    reg         h5_kl;
    reg  signed [11:0] kq;
    reg  signed [11:0] vorig [0:2];
    reg  signed [12:0] w3, w4;
    reg  [3:0]  maat, xn;
    reg  [10:0] xb;
    wire [1:0]  ci = hs[2][3] ? {1'b1, hs[2][4]} - 2'd1 : 2'd0;       // 0 Y, 1 Cb, 2 Cr
    wire [12:0] wabs = w3[12] ? -w3 : w3;
    function [3:0] cat(input [12:0] x);
        integer m;
        begin cat = 0; for (m = 0; m < 12; m = m + 1) if (x[m]) cat = m + 1; end
    endfunction
    wire [7:0]  sym = hs[4][1] ? 8'h00 : hs[4][0] ? 8'hF0 : {hs[4][2] ? 4'd0 : hl[4], maat};
    wire [3:0]  xn_n = hs[4][1] || hs[4][0] ? 4'd0 : maat;
    wire [20:0] hq;
    jpeg_huf huf (.clk(clk), .ce(door), .dc(hs[4][2]), .kleur(hs[4][3]), .sym(sym), .q(hq));
    wire        neem;                                        // de inpakker neemt nieuwe bits aan
    wire        stuur = hv[5] && neem;
    assign      door = !hv[5] || neem;
    always @(posedge clk) begin
        if (door) begin
            hv <= {hv[4:1], z_v}; h1_a <= {hb, nat}; hs[1] <= {h_blok[0], h_blok[2], z_dc, z_leeg, z_zrl}; hl[1] <= gat_q[3:0];
            for (n = 2; n < 5; n = n + 1) begin hs[n] <= hs[n - 1]; hl[n] <= hl[n - 1]; end
            kq <= kof[h1_a];
            w3 <= hs[2][2] ? {kq[11], kq} - {vorig[ci][11], vorig[ci]} : {kq[11], kq};
            if (hv[2] && hs[2][2]) vorig[ci] <= kq;
            w4 <= w3; maat <= cat(wabs);
            xn <= xn_n; xb <= (w4[12] ? w4[10:0] - 11'd1 : w4[10:0]) & ~(11'h7FF << xn_n);
        end
        if (nieuw) begin vorig[0] <= 0; vorig[1] <= 0; vorig[2] <= 0; end
        if (rst || nieuw) hv <= 0;
    end

    // ------------------------------------------------------------ inpakken tot bytes en woorden
    localparam E_CODE = 2'd0, E_SLOT = 2'd1, E_LEEG = 2'd2;
    reg  [1:0]  e;                                           // het einde van de stroom
    reg         z_klaar;                                     // het laatste teken is de codering in
    reg  [39:0] acc;
    reg  [5:0]  an;
    reg         nul;                                         // na FF volgt 00
    reg  [63:0] wd;
    reg  [2:0]  wn;
    reg         wv;                                          // vol woord wacht op schrijven
    wire [39:0] acc_s = acc >> (an - 6'd8);
    wire        kan = !wv;
    wire        byte_v = kan && (nul || an >= 6'd8);
    wire [7:0]  byt = nul ? 8'h00 : acc_s[7:0];
    assign neem = an < 6'd8 && !nul;
    reg  [31:0] w_adr;
    wire        leeg_af = e == E_LEEG && kan && !nul && an < 6'd8 && wn == 0 && !m_req;
    wire        lees_req = haal_l && !n_vr[6];
    wire        m_vrij = !m_req || m_gnt;
    wire        schrijf = wv && m_vrij;
    always @(posedge clk) begin
        if (stuur) begin acc <= (acc << (hq[20:16] + {1'b0, xn})) | ({24'd0, hq[15:0]} << xn) | {29'd0, xb}; an <= an + {1'b0, hq[20:16]} + {2'b0, xn}; end
        else if (e == E_SLOT && neem) begin acc <= (acc << 7) | 40'h7F; an <= an + 6'd7; end      // aanvullen met enen; een onvolledige byte vervalt
        else if (byte_v && !nul) an <= an - 6'd8;
        if (byte_v) begin nul <= !nul && byt == 8'hFF; wd <= {wd[55:0], byt}; wn <= wn + 3'd1; lengte <= lengte + 32'd1; if (wn == 3'd7) wv <= 1; end
        else if (e == E_LEEG && kan && !nul && an < 6'd8 && wn != 0) begin wd <= {wd[55:0], 8'h00}; wn <= wn + 3'd1; if (wn == 3'd7) wv <= 1; end
        if (schrijf) wv <= 0;
        if (rst || nieuw) begin an <= 0; nul <= 0; wn <= 0; wv <= 0; lengte <= 0; end
    end

    // ------------------------------------------------------------ besturing en geheugen
    always @(posedge clk) begin
        // geheugen: schrijven gaat voor, anders loopt de codering vast
        if (m_req && m_gnt) m_req <= 0;
        if (schrijf) begin
            if (lengte >> MAX != 0) vol <= 1; else m_req <= 1;
            m_we <= 1; m_addr <= w_adr; m_wdata <= wd; w_adr <= w_adr + 32'd8;
        end else if (lees_req && m_vrij) begin
            m_req <= 1; m_we <= 0; m_addr <= a_reg + {27'd0, n_vr[1:0], 3'd0};
            n_vr <= n_vr + 7'd1; if (n_vr[1:0] == 2'd3) a_reg <= a_reg + {16'd0, stap};
        end
        if (m_rv) begin n_ant <= n_ant + 6'd1; if (n_ant == 6'd63) begin p_klaar[ab] <= 1; ab <= !ab; end end

        // 1. de volgende MCU
        if (haal_l && n_vr[6]) begin
            haal_l <= 0; vb <= !vb; mx <= mx + 8'd1; a_mcu <= a_mcu + 32'd32; a_reg <= a_mcu + 32'd32;
            if (mx + 8'd1 == nx) begin
                mx <= 0; my <= my + 8'd1; if (my + 8'd1 == ny) haal_af <= 1;
                a_rij <= a_rij + {12'd0, stap, 4'd0}; a_mcu <= a_rij + {12'd0, stap, 4'd0}; a_reg <= a_rij + {12'd0, stap, 4'd0};
            end
        end else if (bezig && !haal_l && !haal_af && !p_bezet[vb]) begin haal_l <= 1; n_vr <= 0; p_bezet[vb] <= 1; end

        // 2. monsters
        if (s_l) s_t <= s_t + 6'd1;
        if (s_af) begin
            s_l <= 0; tb <= !tb; s_blok <= s_blok + 3'd1;
            if (s_blok == 3'd5) begin s_blok <= 0; p_bezet[sb] <= 0; p_klaar[sb] <= 0; sb <= !sb; end
        end else if (!s_l && p_klaar[sb] && s_vrij) begin s_l <= 1; s_t <= 0; t_bezet[tb] <= 1; end
        if (r_v && r_o == 6'd63) t_klaar[r_k[0]] <= 1;

        // 3. kolommen
        if (c_l) c_t <= c_t + 6'd1;
        if (c_af) begin c_l <= 0; t_bezet[cb] <= 0; t_klaar[cb] <= 0; cb <= !cb; kb <= !kb; end
        else if (!c_l && t_klaar[cb] && !k_bezet[kb]) begin c_l <= 1; c_t <= 0; k_bezet[kb] <= 1; end
        if (d6 && o6 == 6'd63) k_klaar[b6] <= 1;

        // 4. coderen; de buffer gaat pas vrij als het laatste teken gelezen is
        case (z)
            Z_WACHT: if (k_klaar[hb]) begin rest <= {zz_m[63:1], 1'b1}; voor <= 6'd63; z <= Z_KIES; end      // de DC gaat altijd mee
            Z_KIES: begin een <= rest & (~rest + 64'd1); z_leeg <= rest == 0; z <= Z_PLAATS; end
            Z_PLAATS: begin plek <= nummer(een); rest <= rest & ~een; gat_q <= nummer(een) - voor - 6'd1; z <= Z_STUUR; end
            default: if (door) begin
                if (z_zrl) gat_q <= gat_q - 6'd16;
                else begin voor <= plek; z <= z_eind ? Z_WACHT : Z_KIES; end
            end
        endcase
        if (door && los) begin los <= 0; k_bezet[los_b] <= 0; k_klaar[los_b] <= 0; end
        if (z_eind) begin
            hb <= !hb; los <= 1; los_b <= hb; h_blok <= h_blok + 3'd1;
            if (h_blok == 3'd5) begin h_blok <= 0; over <= over - 16'd1; end
            if (z_slot) z_klaar <= 1;
        end
        case (e)
            E_CODE: if (z_klaar && hv == 0) begin e <= E_SLOT; z_klaar <= 0; end
            E_SLOT: if (neem) e <= E_LEEG;
            E_LEEG: if (leeg_af) begin bezig <= 0; e <= E_CODE; end
            default: e <= E_CODE;
        endcase

        if (nieuw) begin
            bezig <= 1; vol <= 0; stap <= stap_i; nx <= nx_i; ny <= ny_i; mx <= 0; my <= 0; w_adr <= doel; a_rij <= bron; a_mcu <= bron; a_reg <= bron; over <= nx_i * ny_i;
        end
        if (rst || nieuw) begin
            p_bezet <= 0; p_klaar <= 0; t_bezet <= 0; t_klaar <= 0; k_bezet <= 0; k_klaar <= 0; vb <= 0; ab <= 0; sb <= 0; tb <= 0; cb <= 0; kb <= 0; hb <= 0;
            los <= 0; haal_l <= 0; haal_af <= 0; n_vr <= 0; n_ant <= 0; s_l <= 0; s_blok <= 0; c_l <= 0; z <= Z_WACHT; h_blok <= 0; z_klaar <= 0; e <= E_CODE;
        end
        if (rst) begin bezig <= 0; vol <= 0; m_req <= 0; end
    end
endmodule

// kleurtabel voor een pixel: elk van de drie kleuren uit een eigen klein geheugen, uitslag een klok later
module jpeg_tabel (input wire clk, we, input wire [5:0] wa, input wire [23:0] d, input wire [15:0] p, output reg [23:0] q);
    (* ramstyle = "MLAB, no_rw_check" *) reg [7:0] r [0:31];
    (* ramstyle = "MLAB, no_rw_check" *) reg [7:0] g [0:63];
    (* ramstyle = "MLAB, no_rw_check" *) reg [7:0] b [0:31];
    always @(posedge clk) begin
        if (we) begin r[wa[5:1]] <= d[23:16]; g[wa] <= d[15:8]; b[wa[5:1]] <= d[7:0]; end
        q <= {r[p[15:11]], g[p[10:5]], b[p[4:0]]};
    end
endmodule

// Acht waarden erin, een per cyclus (gaten mogen); acht uitkomsten eruit op volgorde van u, na afronden op N bits. in_k reist mee.
module jpeg_dct #(parameter N = 8) (
    input  wire         clk, rst, in_v,
    input  wire  signed [15:0] in_d,
    input  wire  [1:0]  in_k,
    output reg          uit_v,
    output reg   [5:0]  uit_o,                               // {vector, u}
    output reg   signed [31:0] uit_d,
    output reg   [1:0]  uit_k
);
    reg  signed [15:0] sch [0:7], vec [0:7];
    reg  [2:0]  in_n, u, nr;
    reg         reken, d1, d2;
    reg  [5:0]  o1, o2;
    reg  [1:0]  k0, k1, k2;
    wire [103:0] cw;
    jpeg_cos co (.u(u), .c(cw));
    reg  signed [28:0] pr [0:7];
    reg  signed [31:0] s2a, s2b;
    wire signed [31:0] som = s2a + s2b;
    integer n;
    always @(posedge clk) begin
        if (in_v) begin sch[7] <= in_d; for (n = 0; n < 7; n = n + 1) sch[n] <= sch[n + 1]; in_n <= in_n + 3'd1; end
        if (reken) u <= u + 3'd1;
        if (reken && u == 3'd7) begin reken <= 0; nr <= nr + 3'd1; end
        if (in_v && in_n == 3'd7) begin for (n = 0; n < 7; n = n + 1) vec[n] <= sch[n + 1]; vec[7] <= in_d; reken <= 1; u <= 0; k0 <= in_k; end
        for (n = 0; n < 8; n = n + 1) pr[n] <= vec[n] * $signed(cw[13 * (7 - n) +: 13]);
        d1 <= reken; o1 <= {nr, u}; k1 <= k0;
        s2a <= pr[0] + pr[1] + pr[2] + pr[3]; s2b <= pr[4] + pr[5] + pr[6] + pr[7]; d2 <= d1; o2 <= o1; k2 <= k1;
        uit_d <= (som + (32'sd1 <<< (N - 1))) >>> N; uit_v <= d2; uit_o <= o2; uit_k <= k2;
        if (rst) begin in_n <= 0; nr <= 0; reken <= 0; u <= 0; d1 <= 0; d2 <= 0; uit_v <= 0; end
    end
endmodule
`default_nettype wire
