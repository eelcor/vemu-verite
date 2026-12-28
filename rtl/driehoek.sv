// driehoek.sv - driehoeksengine van de Vérité V2x00 [S] 2.10: driehoek, lijn, span en dot als reeks fragmenten.
//
// Gelijk aan tri_raster() in src/verite.c; daar staan de registerindeling, de rasterregel en de aannames [A].
// - Bij start gaan alle registers in een eigen kopie, zodat de kern de volgende driehoek al kan klaarzetten.
// - Voorbereiding: subpixelcorrectie in Y voor de drie randen en voor Z, Q, U en V. Daarna wordt er alleen nog opgeteld.
// - Per rij vier cycli voorbereiding (grenzen, subpixelcorrectie in X), daarna één pixel per cyclus als f_klaar hoog is.
`default_nettype none
module driehoek (
    input  wire         clk, rst,
    input  wire         start,                  // alleen als druk laag is
    input  wire  [15:0] dc,                     // drawctl bij tri
    input  wire [1535:0] regs,                  // schaduwregisters %128-%175, %128 in de laagste bits
    input  wire  [31:0] pe_col, pe_f, pe_z, pe_u, pe_v,      // toestand van de Pixel Engine: geldt voor wat niet itereert
    input  wire  [23:0] pe_spec,
    input  wire         pe_zovf, zgrens,        // zgrens = ZOverflow telt mee (SrcMode b12)
    output wire         druk,
    output wire         f_v,
    input  wire         f_klaar,
    output wire signed [15:0] f_x, f_y,
    output wire  [31:0] f_col,
    output wire  [23:0] f_spec,
    output wire  [7:0]  f_mist,
    output wire  [15:0] f_z,
    output wire         f_zovf, f_persp,
    output wire  [31:0] f_u, f_w, f_q
);
    localparam RUST = 4'd0, V1 = 4'd1, V2 = 4'd2, V3 = 4'd3, V4 = 4'd4, RIJ1 = 4'd5, RIJ2 = 4'd6, RIJ3 = 4'd7, RIJ4 = 4'd8, PIX = 4'd9;
    // parameters: 0 Z, 1 Q, 2 U, 3 V (met subpixelcorrectie), 4 R, 5 A, 6 G, 7 B, 8 R2, 9 F, 10 G2, 11 B2
    function [3:0] nr(input integer k);         // plaats in de registerindeling
        case (k) 0: nr = 4'd2; 1: nr = 4'd3; 2: nr = 4'd12; 3: nr = 4'd13; default: nr = k[3:0]; endcase
    endfunction
    function [7:0] sat(input [31:0] x); sat = x[31] ? 8'd0 : (x[30:24] != 0) ? 8'd255 : x[23:16]; endfunction
    function signed [16:0] boven(input signed [32:0] x);     // naar boven afgerond, 16.16 naar geheel
        reg signed [32:0] t;
        begin t = x + 33'sd65535; boven = t[32:16]; end
    endfunction

    wire [31:0] t [0:47];
    genvar g;
    generate for (g = 0; g < 48; g = g + 1) begin : uit assign t[g] = regs[32 * g +: 32]; end endgenerate
    wire [11:0] aan = {{2{dc[10]}}, dc[11], dc[10], {2{dc[8]}}, dc[9], dc[8], dc[7:4]};
    reg  [31:0] stil [0:11];                                 // waarde als een parameter niet itereert
    always @* begin
        stil[0] = pe_z; stil[1] = 0; stil[2] = pe_u; stil[3] = pe_v;
        stil[4] = {8'b0, pe_col[23:16], 16'b0}; stil[5] = {8'b0, pe_col[31:24], 16'b0}; stil[6] = {8'b0, pe_col[15:8], 16'b0}; stil[7] = {8'b0, pe_col[7:0], 16'b0};
        stil[8] = {8'b0, pe_spec[23:16], 16'b0}; stil[9] = pe_f; stil[10] = {8'b0, pe_spec[15:8], 16'b0}; stil[11] = {8'b0, pe_spec[7:0], 16'b0};
    end

    reg  [3:0]  st;
    reg  [31:0] e [0:11], p [0:11], hx [0:11], hy [0:11];    // lange rand, pixel, stap per pixel, stap per rij
    reg  [31:0] xl, xt, xb, ml, mt, mb;                      // lange rand en de bovenste en onderste korte rand, met hun hellingen
    reg  signed [32:0] y0, y1, y2;
    reg  signed [16:0] y, ym, ye, x;
    reg  [15:0] c0, c1;                                      // subpixelcorrectie in Y
    reg  [12:0] n;                                           // pixels te gaan
    reg  [1:0]  vorm;                                        // 0 driehoek, 1 lijn, 2 span, 3 dot
    reg         links, wissel, af, z_it, zv, persp;
    assign druk = st != RUST;

    reg  [16:0] afst;                                        // van de lange rand naar de eerste pixel, 0 tot en met 1,0
    // vier vermenigvuldigers: 17 bits zonder teken x 32 bits met teken
    reg  [16:0] ma [0:3];
    reg  [31:0] mb_ [0:3];
    reg  [31:0] mp [0:3];
    reg  signed [49:0] mt_ [0:3];
    integer i;
    always @* for (i = 0; i < 4; i = i + 1) begin
        ma[i] = (st == RIJ3) ? afst : {1'b0, (st == V3 && i == 2) ? c1 : c0};
        mb_[i] = (st == RIJ3) ? hx[i] : (st == V3) ? (i == 0 ? ml : i == 1 ? mt : mb) : hy[i];
        mt_[i] = $signed({1'b0, ma[i]}) * $signed(mb_[i]);
    end

    wire        top = y < ym;
    wire [31:0] xs = top ? xt : xb;
    reg  signed [16:0] ra, rb;                               // grenzen van de rij: ra <= x < rb
    wire signed [17:0] breed = {rb[16], rb} - {ra[16], ra};
    wire signed [16:0] eerste = links ? rb - 17'sd1 : ra;
    wire [32:0] naar = {eerste, 16'b0} - {xl[31], xl};
    wire        rij_af = (st == PIX && f_klaar && n == 13'd1) || (st == RIJ2 && (breed <= 0 || breed > 18'sd4096));

    integer k;
    always @(posedge clk) begin
        for (k = 0; k < 4; k = k + 1) mp[k] <= mt_[k][47:16];
        case (st)
            RUST: if (start) begin
                for (k = 0; k < 12; k = k + 1) begin
                    e[k] <= aan[k] ? t[nr(k)] : stil[k];
                    hx[k] <= aan[k] ? t[16 + nr(k)] : 32'd0; hy[k] <= aan[k] ? t[32 + nr(k)] : 32'd0;
                end
                xl <= t[0]; xt <= (t[32][3:1] == 3'd2) ? t[16] : t[0]; xb <= t[16]; ml <= t[14]; mt <= t[30]; mb <= t[46];
                y0 <= t[32][0] ? -$signed({t[1][31], t[1]}) : {t[1][31], t[1]};
                y1 <= t[32][0] ? -$signed({t[17][31], t[17]}) : {t[17][31], t[17]};
                y2 <= t[32][0] ? -$signed({t[33][31], t[33]}) : {t[33][31], t[33]};
                y <= {t[1][31], t[1][31:16]}; x <= {t[0][31], t[0][31:16]} + 17'sd1; n <= 13'd1;       // dot: xTop + 1 [A]
                links <= t[32][31]; wissel <= t[32][5] || dc[12]; af <= t[32][0] && !t[32][2]; vorm <= t[32][2:1];
                z_it <= dc[4]; zv <= pe_zovf; persp <= dc[5];
                if (!t[32][3]) st <= (t[32][2:1] == 2'd3) ? RIJ4 : (t[32][2:1] == 2'd2) ? RIJ1 : V1;   // aaedge bestaat niet
            end
            V1: begin
                y <= boven(y0); ym <= boven(y1); ye <= boven(y2); c0 <= -y0[15:0]; c1 <= -y1[15:0];
                st <= (y2 <= y0 || {y2[32], y2} - {y0[32], y0} > 34'sd268435456) ? RUST : V2;
            end
            V2: st <= V3;
            V3: begin for (k = 0; k < 4; k = k + 1) e[k] <= e[k] + mp[k]; st <= V4; end
            V4: begin xl <= xl + mp[0]; xt <= xt + mp[1]; xb <= xb + mp[2]; st <= RIJ1; end
            RIJ1: begin
                ra <= boven({(links ? xs[31] : xl[31]), (links ? xs : xl)}); rb <= boven({(links ? xl[31] : xs[31]), (links ? xl : xs)});
                if (vorm != 2 && y == ye) st <= RUST;
                else if (vorm == 1) begin x <= {xl[31], xl[31:16]}; n <= 13'd1; st <= RIJ4; end
                else st <= RIJ2;
            end
            RIJ2: begin
                x <= eerste; n <= breed[12:0]; afst <= links ? -naar[16:0] : naar[16:0];
                st <= RIJ3;
            end
            RIJ3: st <= RIJ4;
            RIJ4: begin
                for (k = 0; k < 12; k = k + 1) p[k] <= e[k] + ((k < 4 && !vorm[0]) ? mp[k] : 32'd0);
                st <= PIX;
            end
            PIX: if (f_klaar) begin
                for (k = 0; k < 12; k = k + 1) p[k] <= p[k] + hx[k];
                x <= links ? x - 17'sd1 : x + 17'sd1; n <= n - 13'd1;
            end
            default: ;
        endcase
        if (rij_af) begin                                    // volgende rij
            st <= vorm[1] ? RUST : RIJ1; y <= y + 17'sd1; xl <= xl + ml;
            if (top) xt <= xt + mt; else xb <= xb + mb;
            for (k = 0; k < 12; k = k + 1) e[k] <= e[k] + hy[k];
        end
        if (rst) st <= RUST;
    end

    wire signed [16:0] rijnr = af ? -y : y;
    assign f_v = st == PIX;
    assign f_x = wissel ? rijnr[15:0] : x[15:0];
    assign f_y = wissel ? x[15:0] : rijnr[15:0];
    assign f_col = {sat(p[5]), sat(p[4]), sat(p[6]), sat(p[7])};
    assign f_spec = {sat(p[8]), sat(p[10]), sat(p[11])};
    assign f_mist = sat(p[9]);
    assign f_z = p[0][26:11];
    assign f_zovf = z_it ? p[0][31:27] != 0 && zgrens : zv;
    assign f_persp = persp;
    assign {f_q, f_u, f_w} = {p[1], p[2], p[3]};

endmodule
`default_nettype wire
