// vga.sv - VGA met 256 KB in vier vlakken: registers, schrijf- en leesmodi, en een tekenaar die elk beeld als RGB565 naar een beeldgeheugen schrijft.
//
// Er is geen beeldscherm. Bij het begin van elk beeld tekent de tekenaar het hele beeld in een paar milliseconden, met de registers zoals ze op dat moment staan.
// Kleuren of beeldadressen die halverwege het beeld veranderen, zijn dus niet te zien; een gesplitst scherm (line compare) wel. Knipperen doet hij niet.
// Elke beeldpunt van het programma wordt er één: een herhaalde lijn (200 lijnen op 400) of een dubbele punt wordt niet nog eens getekend.
// De indeling van het geheugen is die van QEMU: ook bij chain-4 en odd/even telt de plaats door zonder gaten. De registers volgen de IBM VGA.
`default_nettype none
module vga (
    input  wire         clk, rst_n,
    input  wire  [15:0] duur,                                // klokken per beeldlijn: kloksnelheid / 31469
    // poorten 3B0-3DF
    input  wire  [15:0] p,
    input  wire         rd, wr,                              // al uitgekozen op dit gebied
    input  wire  [7:0]  wd,
    output reg   [7:0]  q,
    // geheugen A0000-BFFFF, 32 bits; m_req blijft staan tot m_klaar
    input  wire         m_req, m_we,
    input  wire  [16:2] m_a,
    input  wire  [3:0]  m_be,
    input  wire  [31:0] m_wd,
    output reg          m_klaar,
    output reg   [31:0] m_q,
    // stand voor de host
    output wire  [15:0] scherm, cursor,
    output wire         tekst,                               // tekst van 80x25: die kan de host zelf tekenen
    // tekenaar, in de klok van het beeldgeheugen
    input  wire         g_clk, g_rst,
    input  wire         g_stop,                              // nu geen nieuw beeld beginnen
    output reg          b_req,
    output wire  [31:0] b_addr,
    output wire  [63:0] b_wd,                                // eerste punt in bits 63:48
    input  wire         b_gnt,
    output reg   [31:0] zicht,                               // het laatste beeld dat af is
    output reg   [10:0] breed, hoog,                         // en zijn maat in punten
    output reg   [7:0]  beeld_n                              // telt de beelden die af zijn en waarin iets veranderd kan zijn
);
    // ------------------------------------------------------------ registers
    reg  [7:0]   crtc [0:24];
    reg  [7:0]   seq1, seq2, seq3, seq4, gc0, gc1, gc2, gc3, gc4, gc5, gc6, gc7, gc8, att10, att11, att12, att13, att14, misc, dac_m;
    reg  [5:0]   pal [0:15];
    reg  [17:0]  dac [0:255], dac2 [0:255];                  // twee kopieën: een voor de processor, een voor de tekenaar
    reg  [4:0]   crtc_i;
    reg  [5:0]   att_i;
    reg  [2:0]   seq_i;
    reg  [3:0]   gc_i;
    reg          att_d, dac_lees;
    reg  [7:0]   dw_i, dr_i;
    reg  [1:0]   dw_k, dr_k;
    reg  [5:0]   dw_r, dw_g, dq_r, dq_g, dq_b;
    reg  [15:0]  pix;
    reg  [9:0]   lijn;
    reg          begin_t, anders;                            // begin_t wisselt bij elk nieuw beeld; anders = er is geschreven sinds het vorige
    wire         c_crtc = p[15:4] == (misc[0] ? 12'h03D : 12'h03B);
    wire [9:0]   vtot = {crtc[7][5], crtc[7][0], crtc[6]}, vde = {crtc[7][6], crtc[7][1], crtc[18]}, vrs = {crtc[7][7], crtc[7][2], crtc[16]};
    assign scherm = {crtc[12], crtc[13]};
    assign cursor = {crtc[14], crtc[15]};
    assign tekst = !gc6[0] && crtc[1] == 8'd79 && vde == 10'd399 && crtc[9][4:0] == 5'd15;
    wire         in_retrace = lijn >= vrs && lijn < vrs + 10'd2;
    integer      r;
    reg          ram_we;
    reg  [15:0] zwart;                                       // begin van het donkere stuk van de lijn, een vijfde
    always @(posedge clk) zwart <= duur - (duur >> 3) - (duur >> 4) - (duur >> 6);
    always @(posedge clk) begin
        if (pix == duur - 1) begin
            pix <= 0;
            if (lijn >= vtot + 10'd1) begin lijn <= 0; begin_t <= !begin_t; end else lijn <= lijn + 10'd1;
        end else pix <= pix + 16'd1;
        q <= 8'hFF;
        {dq_r, dq_g, dq_b} <= dac[dr_i];
        if (c_crtc) case (p[3:0])
            4'h4: q <= {3'd0, crtc_i};
            4'h5: q <= crtc_i <= 5'd24 ? crtc[crtc_i] : 8'h00;
            4'hA: q <= {4'd0, in_retrace, 2'd0, lijn > vde || pix >= zwart};
            default: ;
        endcase
        else if (p[15:4] == 12'h03C) case (p[3:0])
            4'h0: q <= {2'b00, att_i};
            4'h1: case (att_i[4:0]) 5'h10: q <= att10; 5'h11: q <= att11; 5'h12: q <= att12; 5'h13: q <= att13; 5'h14: q <= att14; default: q <= att_i[4] ? 8'h00 : {2'b00, pal[att_i[3:0]]}; endcase
            4'h2: q <= 8'h10;
            4'h4: q <= {5'd0, seq_i};
            4'h5: case (seq_i) 3'd0: q <= 8'h03; 3'd1: q <= seq1; 3'd2: q <= seq2; 3'd3: q <= seq3; 3'd4: q <= seq4; default: q <= 8'h00; endcase
            4'h6: q <= dac_m;
            4'h7: q <= dac_lees ? 8'h03 : 8'h00;
            4'h8: q <= dw_i;
            4'h9: q <= {2'b00, dr_k == 0 ? dq_r : dr_k == 1 ? dq_g : dq_b};
            4'hC: q <= misc;
            4'hE: q <= {4'd0, gc_i};
            4'hF: case (gc_i) 4'd0: q <= gc0; 4'd1: q <= gc1; 4'd2: q <= gc2; 4'd3: q <= gc3; 4'd4: q <= gc4; 4'd5: q <= gc5; 4'd6: q <= gc6; 4'd7: q <= gc7; 4'd8: q <= gc8; default: q <= 8'h00; endcase
            default: ;
        endcase
        if (rd && c_crtc && p[3:0] == 4'hA) att_d <= 0;
        if (rd && p == 16'h03C9) begin dr_k <= dr_k == 2 ? 2'd0 : dr_k + 2'd1; if (dr_k == 2) dr_i <= dr_i + 8'd1; end
        if (wr && c_crtc) case (p[3:0])
            4'h4: crtc_i <= wd[4:0];
            4'h5: if (crtc_i <= 5'd24) begin
                if (!crtc[17][7] || crtc_i > 5'd7) crtc[crtc_i] <= wd; else if (crtc_i == 5'd7) crtc[7][4] <= wd[4];     // 0-7 zijn op slot, op een bit van 7 na
            end
            default: ;
        endcase
        if (wr && p[15:4] == 12'h03C) case (p[3:0])
            4'h0: begin
                att_d <= !att_d;
                if (!att_d) att_i <= wd[5:0];
                else case (att_i[4:0]) 5'h10: att10 <= wd; 5'h11: att11 <= wd; 5'h12: att12 <= wd; 5'h13: att13 <= wd; 5'h14: att14 <= wd; default: if (!att_i[4]) pal[att_i[3:0]] <= wd[5:0]; endcase
            end
            4'h2: misc <= wd;
            4'h4: seq_i <= wd[2:0];
            4'h5: case (seq_i) 3'd1: seq1 <= wd; 3'd2: seq2 <= wd; 3'd3: seq3 <= wd; 3'd4: seq4 <= wd; default: ; endcase
            4'h6: dac_m <= wd;
            4'h7: begin dr_i <= wd; dr_k <= 0; dac_lees <= 1; end
            4'h8: begin dw_i <= wd; dw_k <= 0; dac_lees <= 0; end
            4'h9: begin                                      // de drie delen gaan samen de tabel in
                dw_k <= dw_k == 2 ? 2'd0 : dw_k + 2'd1;
                if (dw_k == 0) dw_r <= wd[5:0]; else if (dw_k == 1) dw_g <= wd[5:0];
                else begin dac[dw_i] <= {dw_r, dw_g, wd[5:0]}; dac2[dw_i] <= {dw_r, dw_g, wd[5:0]}; dw_i <= dw_i + 8'd1; end
            end
            4'hE: gc_i <= wd[3:0];
            4'hF: case (gc_i) 4'd0: gc0 <= wd; 4'd1: gc1 <= wd; 4'd2: gc2 <= wd; 4'd3: gc3 <= wd; 4'd4: gc4 <= wd; 4'd5: gc5 <= wd; 4'd6: gc6 <= wd; 4'd7: gc7 <= wd; 4'd8: gc8 <= wd; default: ; endcase
            default: ;
        endcase
        if (wr || ram_we) anders <= 1; else if (pix == 0 && lijn == 0) anders <= 0;
        if (!rst_n) begin                                    // als tekstmodus 3, zodat B8000 meteen werkt
            pix <= 0; lijn <= 0; begin_t <= 0; anders <= 1; att_d <= 0; misc <= 8'h67; dac_m <= 8'hFF; dr_i <= 0; dr_k <= 0; dw_i <= 0; dw_k <= 0; dac_lees <= 0; crtc_i <= 0; seq_i <= 0; gc_i <= 0; att_i <= 0;
            for (r = 0; r < 25; r = r + 1) crtc[r] <= 8'h00;
            crtc[1] <= 8'h4F; crtc[6] <= 8'hBF; crtc[7] <= 8'h1F; crtc[9] <= 8'h4F; crtc[16] <= 8'h9C; crtc[17] <= 8'h0E; crtc[18] <= 8'h8F; crtc[19] <= 8'h28; crtc[23] <= 8'hA3; crtc[24] <= 8'hFF;
            seq1 <= 0; seq2 <= 8'h03; seq3 <= 0; seq4 <= 8'h02; gc0 <= 0; gc1 <= 0; gc2 <= 0; gc3 <= 0; gc4 <= 0; gc5 <= 8'h10; gc6 <= 8'h0E; gc7 <= 0; gc8 <= 8'hFF;
            att10 <= 8'h0C; att11 <= 0; att12 <= 8'h0F; att13 <= 8'h08; att14 <= 0;
            for (r = 0; r < 16; r = r + 1) pal[r] <= 6'(r);
        end
    end

    // ------------------------------------------------------------ geheugen: chain-4 doet vier bytes tegelijk, de andere standen een byte per keer
    localparam RUST = 3'd0, STAP = 3'd1, L1 = 3'd2, L2 = 3'd3, L3 = 3'd4, SLOT = 3'd5;
    reg  [2:0]   fase;
    reg  [3:0]   rest;                                       // bytes die nog moeten
    reg  [15:0]  ram_a;
    reg  [3:0]   ram_vlak;
    reg  [31:0]  ram_d;
    wire [31:0]  ram_q;
    reg  [31:0]  grendel;
    wire         chain4 = seq4[3], oneven = m_we ? !seq4[2] : gc5[4];      // schrijven en lezen hebben elk hun eigen bit
    wire [1:0]   b = rest[0] ? 2'd0 : rest[1] ? 2'd1 : rest[2] ? 2'd2 : 2'd3;
    reg          raak;                                       // valt het adres in het ingestelde venster?
    reg  [16:0]  a_v;
    always @* case (gc6[3:2])
        2'd0: begin raak = 1; a_v = {m_a, b}; end
        2'd1: begin raak = !m_a[16]; a_v = {1'b0, m_a[15:2], b}; end
        2'd2: begin raak = m_a[16:15] == 2'b10; a_v = {2'b00, m_a[14:2], b}; end
        default: begin raak = m_a[16:15] == 2'b11; a_v = {2'b00, m_a[14:2], b}; end
    endcase
    // Een VGA telt bij dubbelwoorden of woorden met gaten; hier en in QEMU schuift de plaats bij het schrijven en lezen, dan kan de tekenaar gewoon doortellen
    wire [16:0]  a_m = {a_v[16:2], a_v[1] && !chain4, a_v[0] && !chain4 && !gc6[1]};
    wire [15:0]  plaats = crtc[20][6] ? {1'b0, a_m[16:2]} : oneven && !crtc[23][6] ? a_m[16:1] : a_m[15:0];
    wire [7:0]   byte_w = m_wd[8 * b +: 8];
    // de vier vlakken door de rekenkant van de VGA
    function automatic [7:0] draai(input [7:0] x, input [2:0] n); reg [15:0] t; begin t = {x, x} >> n; draai = t[7:0]; end endfunction
    function automatic [31:0] reken(input [31:0] d, l, input [7:0] m); begin
        case (gc3[4:3]) 2'd1: d = d & l; 2'd2: d = d | l; 2'd3: d = d ^ l; default: ; endcase
        reken = (d & {4{m}}) | (l & ~{4{m}});
    end endfunction
    wire [31:0]  rauw = chain4 ? m_wd : {4{byte_w}};
    wire [7:0]   gedraaid = draai(byte_w, gc3[2:0]);
    function automatic [31:0] vul(input [3:0] x); vul = {{8{x[3]}}, {8{x[2]}}, {8{x[1]}}, {8{x[0]}}}; endfunction
    reg  [31:0]  nieuw;
    integer      v;
    always @* begin
        nieuw = grendel;
        case (gc5[1:0])
            2'd0: begin
                for (v = 0; v < 4; v = v + 1) nieuw[8 * v +: 8] = gc1[v] ? {8{gc0[v]}} : draai(rauw[8 * v +: 8], gc3[2:0]);
                nieuw = reken(nieuw, grendel, gc8);
            end
            2'd1: nieuw = grendel;
            2'd2: nieuw = reken(vul(byte_w[3:0]), grendel, gc8);
            2'd3: nieuw = reken(vul(gc0[3:0]), grendel, gc8 & gedraaid);
        endcase
    end
    // lezen
    wire [31:0]  gelijk = (ram_q ^ vul(gc2[3:0])) & vul(gc7[3:0]);
    wire [7:0]   byte_r = !raak ? 8'hFF : gc5[3] && !chain4 ? ~(gelijk[31:24] | gelijk[23:16] | gelijk[15:8] | gelijk[7:0]) : ram_q[8 * (oneven ? {gc4[1], b[0]} : gc4[1:0]) +: 8];
    always @(posedge clk) begin
        ram_we <= 0; m_klaar <= 0;
        case (fase)
            RUST: if (m_req && !m_klaar) begin rest <= m_be; fase <= STAP; end
            STAP: begin
                ram_a <= plaats; ram_d <= nieuw;
                if (rest == 0) fase <= SLOT;
                else if (m_we) begin
                    ram_vlak <= seq2[3:0] & (chain4 ? rest : oneven ? (b[0] ? 4'b1010 : 4'b0101) : 4'b1111); ram_we <= raak;
                    if (chain4) rest <= 0; else rest[b] <= 0;
                end else fase <= L1;
            end
            L1: fase <= L2;                                  // adres staat; het geheugen antwoordt twee klokken later
            L2: fase <= L3;
            L3: begin
                grendel <= raak ? ram_q : grendel;
                if (chain4) begin m_q <= raak ? ram_q : ~32'd0; rest <= 0; end else begin m_q[8 * b +: 8] <= byte_r; rest[b] <= 0; end
                fase <= STAP;
            end
            default: begin m_klaar <= 1; fase <= RUST; end
        endcase
        if (!rst_n) begin fase <= RUST; ram_we <= 0; end
    end

    wire [15:0]  t_a;
    wire [31:0]  t_q;
    genvar       g;
    generate for (g = 0; g < 4; g = g + 1) begin : vlak
        vga_ram ram (.clk(clk), .we(ram_we && ram_vlak[g]), .a(ram_a), .d(ram_d[8 * g +: 8]), .q(ram_q[8 * g +: 8]), .b_clk(g_clk), .b_a(t_a), .b_q(t_q[8 * g +: 8]));
    end endgenerate

    // ------------------------------------------------------------ tekenaar: per teken een plaats in het geheugen, bij tekst daarna het lettertype
    // De registers staan stil genoeg: ze worden bij het begin van een beeld overgenomen.
    localparam KADER0 = 32'h0100_0000, KADER1 = 32'h0110_0000;       // twee beelden van 1 MB in kanaal 1, 2048 bytes per lijn, buiten het bereik van de Vérité
    localparam T_RUST = 4'd0, T_BEELD = 4'd1, T_LIJN = 4'd2, T_A = 4'd3, T_W1 = 4'd4, T_W2 = 4'd5, T_CEL = 4'd6, T_F1 = 4'd7, T_F2 = 4'd8, T_FONT = 4'd9, T_PUNT = 4'd10, T_EIND = 4'd11, T_LEEG = 4'd12, T_DEEL = 4'd13;
    reg  [3:0]   ts;
    reg          s1, s2, s3, a1, a2, r_anders, r_telt;
    reg          r_graf, r_256, r_cga, r_9, r_ds, r_zwart, r_lg, r_blink, r_p54, r_pan_los, r_rij0, r_rij1, r_byte, r_cur;
    reg  [4:0]   r_max, r_c0, r_c1, rij;
    reg  [6:0]   nc, kolom;                                  // tekens per lijn
    reg  [9:0]   r_vde, r_lc, sl;
    reg  [15:0]  r_begin, r_curs, ma, ma_rij;
    reg  [8:0]   r_stap;
    reg  [3:0]   r_pan, pan, r_vlak;
    reg  [3:0]   r_c54;
    reg  [2:0]   fa, fb;
    reg  [5:0]   r_pal [0:15];
    reg  [7:0]   r_dm, r_teken, r_attr;
    reg          dubbel;                                     // tweede keer dezelfde rij (double scan)
    reg  [10:0]  x, y, w_n, h_n;                             // maat op 16 naar boven afgerond
    reg  [10:0]  w_echt, h_echt;
    reg          kant;                                       // welk kader nu getekend wordt
    reg  [15:0]  adres;
    reg  [31:0]  cel;
    reg  [8:0]   bits;                                       // lettertekens: voorgrond of achtergrond
    reg  [3:0]   n_p, i_p;                                   // punten in dit teken
    assign t_a = adres;
    // herhaalde lijnen: zonder rijtellers in het adres levert elke rij van een teken hetzelfde op
    wire [5:0]   herhaal = r_graf && r_rij0 && r_rij1 ? ({1'b0, r_max} + 6'd1) << r_ds : r_ds ? 6'd2 : 6'd1;
    // CGA-standen: de rijteller komt in het adres, op bit 13 en 14 (per byte) of, omdat woorden hier maar een plaats tellen, op 12 en 13
    wire [15:0]  met_rij = {ma[15], r_byte && !r_rij1 ? rij[1] : ma[14], r_byte ? (r_rij0 ? ma[13] : rij[0]) : (r_rij1 ? ma[13] : rij[1]), !r_byte && !r_rij0 ? rij[0] : ma[12], ma[11:0]};
    wire         gedaan = x == w_n;
    wire         ruim;                                       // plaats voor een heel teken in de uitvoerrij
    wire         door = y + 11'd1 == h_n;
    wire [9:0]   sl_n = sl + {4'd0, herhaal};
    wire         splits = sl <= r_lc && sl_n > r_lc;
    wire         rij_om = r_graf && r_rij0 && r_rij1 ? 1'b1 : rij == r_max;
    wire         cursor_hier = r_cur && r_curs == ma && rij >= r_c0 && rij <= r_c1;
    // de kleur van punt i_p
    reg  [7:0]   kl;
    wire [2:0]   i7 = 3'd7 - i_p[2:0];
    wire [31:0]  cel_m = cel;
    wire [3:0]   vier = {cel_m[24 + i7], cel_m[16 + i7], cel_m[8 + i7], cel_m[i7]};
    wire [7:0]   cg_l = i_p[2] ? cel_m[15:8] : cel_m[7:0], cg_h = i_p[2] ? cel_m[31:24] : cel_m[23:16];
    wire [2:0]   i3 = {2'd3 - i_p[1:0], 1'b0};
    wire [3:0]   cga = {cg_h[i3 + 3'd1], cg_h[i3], cg_l[i3 + 3'd1], cg_l[i3]};
    wire [3:0]   tk = bits[4'd8 - i_p] ? r_attr[3:0] : {r_attr[7] && !r_blink, r_attr[6:4]};
    wire [3:0]   nr = (r_graf ? (r_cga ? cga : vier) : tk) & r_vlak;
    wire [5:0]   pq = r_pal[nr];
    always @* kl = r_256 ? cel_m[8 * i_p[1:0] +: 8] : {r_c54[3:2], r_p54 ? r_c54[1:0] : pq[5:4], pq[3:0]};
    // naar de kleurentabel, dan per vier punten in de rij
    reg          k1_v, k2_v, k1_z, k2_z;
    reg  [7:0]   k1;
    reg  [15:0]  rgb;
    reg  [47:0]  drie;
    reg  [1:0]   tel4;
    reg  [63:0]  fifo [0:31];
    reg  [5:0]   f_w, f_r;
    reg  [63:0]  f_q;
    reg  [31:0]  u_a;
    reg  [8:0]   u_x;
    wire         punt = ts == T_PUNT && !gedaan && i_p >= pan && i_p != n_p;
    reg          k3_v;
    wire         vol4 = k3_v && tel4 == 3;
    reg  [5:0]   c_r, c_g, c_b;
    assign ruim = f_w - f_r < 6'd24;
    assign b_addr = u_a;
    assign b_wd = f_q;
    always @(posedge g_clk) begin
        k1_v <= punt; k1 <= kl & r_dm; k1_z <= r_zwart;
        k2_v <= k1_v; k2_z <= k1_z; {c_r, c_g, c_b} <= dac2[k1];
        k3_v <= k2_v; rgb <= k2_z ? 16'd0 : {c_r[5:1], c_g, c_b[5:1]};
        if (k3_v) begin tel4 <= tel4 + 2'd1; drie <= {drie[31:0], rgb}; end
        if (vol4) begin fifo[f_w[4:0]] <= {drie, rgb}; f_w <= f_w + 6'd1; end
        // uitvoer: een woord per keer aanbieden
        if (!b_req || b_gnt) begin
            b_req <= f_r != f_w; f_q <= fifo[f_r[4:0]]; if (f_r != f_w) f_r <= f_r + 6'd1;
        end
        if (b_req && b_gnt) begin
            if (u_x + 9'd1 == w_n[10:2]) begin u_x <= 0; u_a <= {u_a[31:11] + 21'd1, 11'd0}; end else begin u_x <= u_x + 9'd1; u_a <= u_a + 32'd8; end
        end
        if (ts == T_BEELD) begin tel4 <= 0; f_w <= 0; f_r <= 0; u_x <= 0; u_a <= kant ? KADER1 : KADER0; end
        if (g_rst) begin b_req <= 0; f_w <= 0; f_r <= 0; k1_v <= 0; k2_v <= 0; k3_v <= 0; end
    end

    reg          wil;                                        // er is een nieuw beeld te tekenen
    reg  [4:0]   wacht;
    integer      j;
    always @(posedge g_clk) begin
        {s3, s2, s1} <= {s2, s1, begin_t}; {a2, a1} <= {a1, anders};
        if (s2 != s3) begin wil <= 1; r_anders <= r_anders || a2; end
        case (ts)
            T_RUST: if (wil && !g_stop) begin
                wil <= 0; ts <= T_BEELD; r_anders <= 0;
                r_graf <= gc6[0]; r_256 <= gc5[6]; r_cga <= gc5[5]; r_9 <= !seq1[0] && !gc6[0]; r_ds <= crtc[9][7]; r_zwart <= seq1[5] || !att_i[5];
                r_lg <= att10[2]; r_blink <= att10[3]; r_p54 <= att10[7]; r_pan_los <= att10[5]; r_rij0 <= crtc[23][0]; r_rij1 <= crtc[23][1]; r_byte <= crtc[23][6];
                r_max <= crtc[9][4:0]; r_c0 <= crtc[10][4:0]; r_c1 <= crtc[11][4:0]; r_cur <= !crtc[10][5] && !gc6[0];
                nc <= crtc[1] > 8'd99 ? 7'd100 : crtc[1][6:0] + 7'd1; r_vde <= vde > 10'd511 ? 10'd511 : vde; r_lc <= {crtc[9][6], crtc[7][4], crtc[24]};
                r_begin <= {crtc[12], crtc[13]}; r_curs <= {crtc[14], crtc[15]}; r_stap <= {crtc[19], 1'b0};
                r_pan <= att13[3:0]; r_vlak <= att12[3:0]; r_c54 <= att14[3:0]; r_dm <= dac_m; fa <= {seq3[5], seq3[3:2]}; fb <= {seq3[4], seq3[1:0]};
                for (j = 0; j < 16; j = j + 1) r_pal[j] <= pal[j];
                r_telt <= r_anders;
            end
            T_BEELD: begin
                ma_rij <= r_begin; rij <= 0; dubbel <= 0; sl <= 0; y <= 0; h_echt <= 0;
                pan <= r_256 ? {2'd0, r_pan[2:1]} : r_9 ? (r_pan[3] ? 4'd0 : r_pan + 4'd1) : {1'b0, r_pan[2:0]};
                w_echt <= r_256 ? {2'd0, nc, 2'd0} : r_9 ? {1'b0, nc, 3'd0} + {4'd0, nc} : {1'b0, nc, 3'd0};
                n_p <= r_256 ? 4'd4 : r_9 ? 4'd9 : 4'd8; ts <= T_DEEL;
            end
            // hoogte = lijnen / herhaling, naar boven afgerond: tellen kost een paar honderd klokken en geen deler
            T_DEEL: if (sl <= r_vde) begin sl <= sl_n; h_echt <= h_echt + 11'd1; end
                else begin sl <= 0; ts <= T_LIJN; w_n <= {w_echt[10:4] + {6'd0, w_echt[3:0] != 0}, 4'd0}; h_n <= {h_echt[10:4] + {6'd0, h_echt[3:0] != 0}, 4'd0}; end
            T_LIJN: begin x <= 0; ma <= ma_rij; kolom <= 0; ts <= T_A; end
            T_A: if (gedaan) ts <= T_EIND; else if (ruim) begin adres <= r_graf ? met_rij : ma; ts <= T_W1; end
            T_W1: ts <= T_W2;
            T_W2: ts <= T_CEL;
            T_CEL: begin
                cel <= t_q; i_p <= 0; r_teken <= t_q[7:0]; r_attr <= t_q[15:8]; ts <= T_PUNT;
                if (!r_graf) begin adres <= {t_q[11] ? {fa[1:0], fa[2]} : {fb[1:0], fb[2]}, t_q[7:0], rij}; ts <= T_F1; end
            end
            T_F1: ts <= T_F2;
            T_F2: ts <= T_FONT;
            T_FONT: begin bits <= cursor_hier ? 9'h1FF : {t_q[23:16], t_q[16] && r_lg && r_teken[7:5] == 3'b110}; ts <= T_PUNT; end
            T_PUNT: begin
                if (i_p == n_p || gedaan) begin pan <= 0; ma <= ma + 16'd1; ts <= T_A; end
                else begin i_p <= i_p + 4'd1; if (punt) x <= x + 11'd1; end
            end
            T_EIND: begin
                y <= y + 11'd1; sl <= sl_n; ts <= door ? T_LEEG : T_LIJN; wacht <= 0;
                pan <= (splits || sl > r_lc) && r_pan_los ? 4'd0 : r_256 ? {2'd0, r_pan[2:1]} : r_9 ? (r_pan[3] ? 4'd0 : r_pan + 4'd1) : {1'b0, r_pan[2:0]};
                if (rij_om) begin rij <= 0; ma_rij <= ma_rij + {7'd0, r_stap}; end else rij <= rij + 5'd1;
                if (splits) begin rij <= 0; ma_rij <= 0; end
            end
            T_LEEG: begin                                    // wachten tot het laatste woord weg is
                wacht <= f_r == f_w && !b_req ? wacht + 5'd1 : 5'd0;
                if (&wacht) begin zicht <= kant ? KADER1 : KADER0; breed <= w_echt; hoog <= h_echt; beeld_n <= beeld_n + {7'd0, r_telt}; kant <= !kant; ts <= T_RUST; end
            end
            default: ts <= T_RUST;
        endcase
        if (g_rst) begin ts <= T_RUST; wil <= 0; kant <= 0; zicht <= 0; breed <= 0; hoog <= 0; beeld_n <= 0; r_anders <= 1; s1 <= 0; s2 <= 0; s3 <= 0; a1 <= 0; a2 <= 0; end
    end
endmodule

// 64 KB: een kant leest en schrijft in de ene klok, de andere kant leest in de andere. Het antwoord komt twee klokken na het adres.
module vga_ram (input wire clk, we, input wire [15:0] a, input wire [7:0] d, output reg [7:0] q, input wire b_clk, input wire [15:0] b_a, output reg [7:0] b_q);
    (* ramstyle = "M20K, no_rw_check" *) reg [7:0] mem [0:65535];
    reg [7:0] q1, b1;
    always @(posedge clk) begin if (we) mem[a] <= d; q1 <= mem[a]; q <= q1; end
    always @(posedge b_clk) begin b1 <= mem[b_a]; b_q <= b1; end
endmodule
`default_nettype wire
