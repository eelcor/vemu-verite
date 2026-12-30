// langlezer.sv - leest lange, opeenvolgende stukken uit een DDR4-kanaal, zo snel als de regelaar ze geeft. Voor de gewichten van een taalmodel.
//
// - Een opdracht is een beginadres en een aantal woorden van 64 bytes. De lezer knipt hem in aanvragen van 2^start_blok woorden (hooguit 64) en vraagt
//   ver vooruit: zolang er in de rij plaats is voor het antwoord. De regelaar moet dus nooit wachten, en er gaat niets verloren als de afnemer hapert.
// - Er kan een volgende opdracht bij terwijl de vorige nog loopt: start_klaar komt terug zodra de aanvragen van de vorige de deur uit zijn.
// - Uitvoer: paren van twee woorden (128 bytes) per klokslag, het laagste adres onderaan. Een woord per klokslag zou te smal zijn: 64 bytes x 200 MHz is
//   12,8 GB/s, minder dan een kanaal geeft. Heeft een opdracht een oneven aantal woorden, dan is het laatste paar half (uit_half, bovenste helft ongeldig).
// - Van de 576 bits per DDR4-woord zijn er 512 gegevens en 64 pariteit, een per byte, zoals in fpga1768/ddr4_mem.sv. uit_fout = pariteitsfout in dit paar.
// - Geen reset: alles begint leeg na het laden van de FPGA, zoals klok_fifo in ddr4_mem.sv.
`default_nettype none

// Rij tussen twee klokken in M20K's, tellers in Gray-code. De schrijver houdt zelf bij of er plaats is, met r_plek (leesteller, bij w_clk).
module lange_fifo #(parameter W = 8, LOG = 9) (
    input  wire         w_clk, duw,
    input  wire [W-1:0] d,
    output reg  [LOG:0] r_plek,
    input  wire         r_clk,
    output wire         geldig,
    output reg  [W-1:0] q,
    input  wire         klaar
);
    (* ramstyle = "M20K, no_rw_check" *) reg [W-1:0] mem [0:(1 << LOG) - 1];
    reg  [LOG:0] wb = 0, wg = 0, rb = 0, rg = 0, wg1 = 0, wg2 = 0, rg1 = 0, rg2 = 0;
    reg          v1 = 0, v2 = 0;
    reg  [W-1:0] q1;
    wire         en2 = !v2 || klaar, en1 = !v1 || en2, haal = en1 && wg2 != rg;
    wire [LOG:0] wn = wb + {{LOG{1'b0}}, duw}, rn = rb + {{LOG{1'b0}}, haal};
    function [LOG:0] bin(input [LOG:0] x); integer k; begin bin[LOG] = x[LOG]; for (k = LOG - 1; k >= 0; k = k - 1) bin[k] = bin[k + 1] ^ x[k]; end endfunction
    initial r_plek = 0;
    always @(posedge w_clk) begin
        if (duw) mem[wb[LOG-1:0]] <= d;
        wb <= wn; wg <= wn ^ (wn >> 1); rg1 <= rg; rg2 <= rg1; r_plek <= bin(rg2);
    end
    always @(posedge r_clk) begin
        rb <= rn; rg <= rn ^ (rn >> 1); wg1 <= wg; wg2 <= wg1;
        if (en1) begin q1 <= mem[rb[LOG-1:0]]; v1 <= haal; end
        if (en2) begin q <= q1; v2 <= v1; end
    end
    assign geldig = v2;
endmodule

module langlezer #(parameter LOG = 9) (                         // 2^LOG paren in de rij; 2^LOG >= 64
    input  wire          clk,
    input  wire          start,
    input  wire  [24:0]  start_adr,                             // in woorden van 64 bytes
    input  wire  [25:0]  start_lengte,                          // idem; 0 doet niets
    input  wire  [2:0]   start_blok,                            // aanvragen van 2^start_blok woorden, 1 tot en met 6 (0 wordt 1, 7 wordt 6); pas vanaf 2 op vol tempo
    output wire          start_klaar,
    output wire          uit_geldig, uit_half, uit_laatste, uit_fout,
    output wire [1023:0] uit,
    input  wire          uit_klaar,
    // naar de DDR4-regelaar (Avalon-MM)
    input  wire          u_clk, u_rst_n,
    input  wire          a_ready, a_rv,
    output reg           a_read,
    output reg   [24:0]  a_addr,
    output reg   [6:0]   a_burst,
    input  wire [575:0]  a_rdata
);
    // ------------------------------------------------------------ opdracht naar u_clk: de gegevens staan stil tot het antwoord er is
    reg         c_t = 0, c_a1 = 0, c_a2 = 0, u_t1 = 0, u_t2 = 0, u_t = 0;
    reg  [24:0] c_adr;
    reg  [25:0] c_len;
    reg  [2:0]  c_blok;
    assign start_klaar = c_t == c_a2;
    always @(posedge clk) begin
        c_a1 <= u_t; c_a2 <= c_a1;
        if (start && start_klaar && start_lengte != 0) begin c_t <= !c_t; c_adr <= start_adr; c_len <= start_lengte; c_blok <= start_blok == 0 ? 3'd1 : start_blok == 3'd7 ? 3'd6 : start_blok; end
    end

    // ------------------------------------------------------------ aanvragen
    localparam RUST = 2'd0, REKEN = 2'd1, KIJK = 2'd2, VRAAG = 2'd3;
    reg         u_an1 = 0, u_an = 0;
    reg  [1:0]  st = RUST;
    reg  [24:0] adr;
    reg  [25:0] rest;
    reg  [6:0]  blok, n;
    reg         einde;
    reg  [LOG:0] res = 0, vrij = 0;                             // besproken paren; vrij = nog te bespreken
    wire [LOG:0] r_plek;
    wire [LOG:0] paren = {{(LOG-5){1'b0}}, n[6:1]} + {{LOG{1'b0}}, n[0]};
    reg  [25:0] len_rij [0:3];                                  // lengtes van opdrachten waarvan nog antwoorden komen
    reg  [2:0]  lw = 0, lr = 0;
    reg         len_plek = 0;
    initial begin a_read = 0; end
    always @(posedge u_clk) begin
        u_an1 <= u_rst_n; u_an <= u_an1; u_t1 <= c_t; u_t2 <= u_t1;
        vrij <= (1 << LOG) - (res - r_plek); len_plek <= lw - lr != 3'd4;
        case (st)
            RUST: if (u_t2 != u_t && u_an && len_plek) begin
                adr <= c_adr; rest <= c_len; blok <= 7'd1 << c_blok; st <= REKEN; len_rij[lw[1:0]] <= c_len; lw <= lw + 3'd1;
            end
            REKEN: begin einde <= rest <= {19'd0, blok}; n <= rest <= {19'd0, blok} ? rest[6:0] : blok; st <= KIJK; end
            KIJK: if (vrij >= paren) begin
                a_read <= 1; a_addr <= adr; a_burst <= n; res <= res + paren; adr <= adr + {18'd0, n}; rest <= rest - {19'd0, n}; st <= VRAAG;
            end
            VRAAG: if (a_ready) begin a_read <= 0; st <= einde ? RUST : REKEN; if (einde) u_t <= !u_t; end
        endcase
    end

    // ------------------------------------------------------------ antwoorden: pariteit nakijken en twee aan twee de rij in
    reg         v1 = 0, v2 = 0, v3 = 0, boven = 0, telt = 0, l3, mis3;
    reg  [575:0] d1;
    reg  [511:0] d2, d3, laag;
    reg  [63:0] m2;
    reg         mis_laag;
    reg  [25:0] nog;                                            // woorden die van deze opdracht nog komen
    reg         duw = 0;
    reg  [1026:0] w;
    integer     k;
    wire        laatste = nog == 26'd1;
    always @(posedge u_clk) begin
        v1 <= a_rv && u_an; d1 <= a_rdata;
        v2 <= v1; d2 <= d1[511:0]; for (k = 0; k < 64; k = k + 1) m2[k] <= ^d1[8*k +: 8] ^ d1[512 + k];
        v3 <= v2; d3 <= d2; mis3 <= m2 != 0; l3 <= laatste;
        if (v2) nog <= nog - 26'd1;
        if (v2 ? laatste : !telt) begin
            telt <= lw != lr;
            if (lw != lr) begin nog <= len_rij[lr[1:0]]; lr <= lr + 3'd1; end
        end
        duw <= v3 && (boven || l3);
        if (v3) begin
            boven <= !boven && !l3; laag <= d3; mis_laag <= mis3;
            w <= boven ? {mis3 || mis_laag, 1'b0, l3, d3, laag} : {mis3, 1'b1, l3, 512'd0, d3};
        end
    end
    lange_fifo #(.W(1027), .LOG(LOG)) rij (.w_clk(u_clk), .duw(duw), .d(w), .r_plek(r_plek), .r_clk(clk), .geldig(uit_geldig),
        .q({uit_fout, uit_half, uit_laatste, uit}), .klaar(uit_klaar));
endmodule

// Beide kanalen naast elkaar: 256 bytes per klokslag, de helft van kanaal 1 onderaan. Past precies op rekenrij.sv met BANEN x BYTES = 256.
// Een bestand ligt dus om en om: 128 bytes in kanaal 1, 128 bytes op hetzelfde adres in kanaal 2, enzovoort. De lengte geldt per kanaal.
module langlezer2 #(parameter LOG = 9) (
    input  wire          clk, start,
    input  wire  [24:0]  start_adr,
    input  wire  [25:0]  start_lengte,
    input  wire  [2:0]   start_blok,
    output wire          start_klaar,
    output wire          uit_geldig, uit_half, uit_laatste, uit_fout,
    output wire [2047:0] uit,
    input  wire          uit_klaar,
    input  wire  [1:0]   u_clk, u_rst_n, a_ready, a_rv,
    output wire  [1:0]   a_read,
    output wire  [49:0]  a_addr,
    output wire  [13:0]  a_burst,
    input  wire [1151:0] a_rdata
);
    wire [1:0] k, v, h, l, f;
    assign start_klaar = &k, uit_geldig = &v, uit_half = h[0], uit_laatste = l[0], uit_fout = |f;
    genvar g;
    generate for (g = 0; g < 2; g = g + 1) begin : kan
        langlezer #(.LOG(LOG)) lees (.clk(clk), .start(start && start_klaar), .start_adr(start_adr), .start_lengte(start_lengte), .start_blok(start_blok), .start_klaar(k[g]),
            .uit_geldig(v[g]), .uit_half(h[g]), .uit_laatste(l[g]), .uit_fout(f[g]), .uit(uit[1024*g +: 1024]), .uit_klaar(uit_klaar && uit_geldig),
            .u_clk(u_clk[g]), .u_rst_n(u_rst_n[g]), .a_ready(a_ready[g]), .a_rv(a_rv[g]), .a_read(a_read[g]), .a_addr(a_addr[25*g +: 25]), .a_burst(a_burst[7*g +: 7]),
            .a_rdata(a_rdata[576*g +: 576]));
    end endgenerate
endmodule
`default_nettype wire
