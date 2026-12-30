// trit_schaal.sv - rekent met schalen m x 2^e (m 24 bits met de hoogste bit aan, of 0; e 12 bits), precies als s_van, s_maal, s_deel en s_1wortel in bitnet/kern.c.
//
// Elke klokslag kan er een opdracht in. Klaar na 10 klokslagen (maal en de rest), 38 (deel) of 39 (wortel, een tegelijk). Een opdracht wacht zelf tot zijn getallen er zijn.
// Alle uitkomsten gaan door dezelfde afronding op 24 bits; een rooster (cal) houdt bij wanneer die bezet is. Plaats 0-127: tussenwaarden, 128 en hoger: vaste getallen.
`default_nettype none
module trit_schaal (
    input  wire         clk, rst, go,
    input  wire [119:0] op,
    output wire         kan, vrij,
    input  wire [8:0]   lees,                               // deze schaal wil V of A lezen
    output wire         lees_open,                          // en die is nog niet klaar (of er loopt nog een deler voor V)
    input  wire [35:0]  mx_nu,                              // grootste waarde van vak op[44:40]
    input  wire [55:0]  som2,
    input  wire [15:0]  es, posk,
    output wire [3:0]   h,
    input  wire [31:0]  h_som,
    input  wire signed [11:0] h_ve,
    input  wire [8:0]   c_ra,
    output wire [35:0]  c_q,
    input  wire [4:0]   r_vak,                              // per vak: r = top x 2^40 / grootste, en hoeveel er vooraf geschoven wordt
    output wire [26:0]  r_r,
    output wire signed [6:0] r_k,
    output reg          ks_we, vs_we,
    output reg  [15:0]  ks_wa,
    output reg  [35:0]  ks_d,
    input  wire         l_we,
    input  wire [8:0]   l_a,
    input  wire [35:0]  l_d,
    output wire         uit_we,
    output wire [8:0]   uit_a,
    output wire [35:0]  uit_d
);
    localparam MAAL = 0, DEEL = 1, WORTEL = 2, VANMX = 3, SOM = 4, KSOM = 5, KVE = 6, WOORD = 7, HOOGST = 8, SCHUIF = 9, OMKEER = 10, NAARK = 11, NAARV = 12;
    localparam LF = 6, LD = 34, LW = 35;
    integer i;
    function automatic [5:0] bits(input [61:0] v); integer n; begin bits = 0; for (n = 0; n < 62; n = n + 1) if (v[n]) bits = n[5:0] + 6'd1; end endfunction

    // ------------------------------------------------------------ uitgifte
    wire [4:0]   fn = op[12:8];
    wire [8:0]   d = op[21:13], a = op[30:22], b = op[39:31];
    reg  [127:0] open;
    reg  [LW:0]  cal;
    reg  [4:0]   r_open;
    reg          w_bezig;
    reg  [3:1]   gaat;
    wire         schrijft = fn <= SCHUIF;
    wire [5:0]   lat = fn == DEEL ? LD : fn == WORTEL ? LW : LF;
    wire         o_a = !a[8] && !a[7] && open[a[6:0]], o_b = !b[8] && !b[7] && open[b[6:0]], o_d = !d[8] && !d[7] && open[d[6:0]];
    assign       kan = !o_a && !o_b && !(schrijft && (o_d || cal[lat])) && !(fn == WORTEL && w_bezig) && r_open != 31;
    assign       vrij = open == 0 && r_open == 0 && gaat == 0;
    assign       lees_open = (!lees[8] && !lees[7] && open[lees[6:0]]) || r_open != 0;
    wire         r_klaar;
    always @(posedge clk) begin
        if (rst) begin open <= 0; cal <= 0; r_open <= 0; gaat <= 0; end
        else begin
            gaat <= {gaat[2:1], go};
            cal <= (cal >> 1) | (go && schrijft ? {{LW{1'b0}}, 1'b1} << (lat - 1'b1) : {(LW+1){1'b0}});
            if (uit_we && uit_a < 128) open[uit_a[6:0]] <= 0;
            if (go && schrijft) open[d[6:0]] <= 1;
            r_open <= r_open + (go && fn == OMKEER) - r_klaar;
        end
    end

    // ------------------------------------------------------------ registers: drie leespoorten
    wire [35:0] ra, rb;
    wire        we = uit_we || l_we;
    wire [8:0]  wa = uit_we ? uit_a : l_a;
    wire [35:0] wd = uit_we ? uit_d : l_d;
    geh #(.DIEP(512), .W(36)) ga(.clk(clk), .en(1'b1), .ra(a), .q(ra), .we(we), .wa(wa), .wd(wd));
    geh #(.DIEP(512), .W(36)) gb(.clk(clk), .en(1'b1), .ra(b), .q(rb), .we(we), .wa(wa), .wd(wd));
    geh #(.DIEP(512), .W(36)) gc(.clk(clk), .en(1'b1), .ra(c_ra), .q(c_q), .we(we), .wa(wa), .wd(wd));
    wire [23:0]        am = ra[23:0], bm = rb[23:0];
    wire signed [11:0] ae = ra[35:24], be = rb[35:24];

    // ------------------------------------------------------------ meelopende gegevens
    reg  [5:1]   v;                                         // geldig, per klokslag na de uitgifte
    reg  [4:0]   f1, f2, f3, f4, f5;
    reg  [8:0]   d1, d2, d3, d4, d5;
    reg  [4:0]   k1, k2, k3, k4, k5;                        // vak
    reg  [11:0]  n1, n2;
    reg  [3:0]   t1, t2;
    reg  [15:0]  pl1, pl2;
    reg  [35:0]  mx1, mx2;
    always @(posedge clk) begin
        v <= rst ? 5'd0 : {v[4:1], go};
        {f5, f4, f3, f2, f1} <= {f4, f3, f2, f1, fn}; {d5, d4, d3, d2, d1} <= {d4, d3, d2, d1, d}; {k5, k4, k3, k2, k1} <= {k4, k3, k2, k1, op[44:40]};
        n1 <= op[56:45]; n2 <= n1; t1 <= op[60:57]; t2 <= t1; pl1 <= op[76:61]; pl2 <= pl1;
        mx1 <= mx_nu; mx2 <= mx1;
        ks_we <= v[2] && f2 == NAARK; vs_we <= v[2] && f2 == NAARV; ks_wa <= pl2 + posk; ks_d <= ra;
    end
    assign h = n2[3:0];

    // ------------------------------------------------------------ alles behalve deel en wortel: waarde en exponent op klokslag 5
    reg  [47:0]        p3, p4, p5;
    reg  [35:0]        n3;
    reg  [60:0]        n4;
    reg  [61:0]        n5;
    reg                r4;
    reg  [61:0]        w3, w4, w5;
    reg  signed [11:0] e3, e4, e5, x3;
    wire               groter = ae > be || (ae == be && am > bm) || bm == 0;
    wire signed [11:0] neg3 = -x3;
    wire [60:0]        som_bij = r4 ? (n4 + 1'b1) >> 1 : n4;
    always @(posedge clk) begin
        p3 <= am * bm; p4 <= p3; p5 <= p4;
        n3 <= n2 * am; x3 <= ae;                            // n x schaal, als geheel getal, hooguit 2^60
        r4 <= x3 < 0;
        n4 <= x3 >= 0 ? (n3 != 0 && (x3 > 60 || ({25'd0, n3} >> (60 - x3)) != 0) ? 61'd1 << 60 : {25'd0, n3} << x3) : neg3 > 62 ? 61'd0 : {25'd0, n3} >> (neg3 - 1);
        n5 <= {6'd0, som2} + som_bij;
        case (f2)
            VANMX:   begin w3 <= mx2; e3 <= 0; end
            KSOM:    begin w3 <= h_som; e3 <= 0; end
            KVE:     begin w3 <= 1; e3 <= h_ve + 12'sd24; end
            WOORD:   begin w3 <= es; e3 <= 0; end
            HOOGST:  begin w3 <= groter ? am : bm; e3 <= groter ? ae : be; end
            SCHUIF:  begin w3 <= am; e3 <= ae + $signed({6'd0, bits({26'd0, mx2})}) - 12'sd15; end
            SOM:     begin w3 <= 0; e3 <= 0; end
            default: begin w3 <= 0; e3 <= ae + be; end
        endcase
        w4 <= w3; w5 <= w4; e4 <= e3; e5 <= e4;
    end

    // ------------------------------------------------------------ deler: 27 bits, een per klokslag, elke klokslag een nieuwe
    reg  [27:0]        dr3, dr4, dr5;
    reg                db3, db4, db5, do3, do4, do5, dz3, dz4, dz5;
    reg  [35:0]        dd3, dd4, dd5;
    reg  signed [6:0]  dk3, dk4, dk5;
    reg  signed [11:0] de3, de4, de5;
    wire signed [6:0]  dkm = -dk3;
    always @(posedge clk) begin
        do3 <= f2 == OMKEER; do4 <= do3; do5 <= do4; dz3 <= am == 0 || bm == 0; dz4 <= dz3; dz5 <= dz4;
        dr3 <= f2 == OMKEER ? ((28'd1 << t2) - 1'b1) << 13 : {5'd0, am[23:1]}; dr4 <= dr3; dr5 <= dr4;
        db3 <= f2 != OMKEER && am[0]; db4 <= db3; db5 <= db4;
        de3 <= ae - be - 12'sd26; de4 <= de3; de5 <= de4;
        dd3 <= f2 == OMKEER ? mx2 : {12'd0, bm}; dk3 <= f2 == OMKEER ? $signed({1'b0, bits({26'd0, mx2})}) - 7'sd30 : 7'sd0; dk4 <= dk3; dk5 <= dk4;
        dd4 <= dk3 > 0 ? dd3 >> (dk3 - 1'b1) : dd3 << dkm; dd5 <= dk4 > 0 ? (dd4 + 1'b1) >> 1 : dd4;
    end
    reg  [30:0]        q_r [0:27];                          // rest: blijft onder de deler, en die is hooguit 2^30
    reg  [30:0]        q_d [0:27];
    reg  [26:0]        q_q [0:27];
    reg  [27:0]        q_v, q_o, q_z, q_b;
    reg  signed [11:0] q_e [0:27];
    reg  [8:0]         q_a [0:27];
    reg  [4:0]         q_k [0:27];
    reg  signed [6:0]  q_s [0:27];
    wire [31:0]        t_r [0:26];
    wire [26:0]        t_q;
    genvar g;
    generate for (g = 0; g < 27; g = g + 1) begin : dl
        wire [31:0] r = {q_r[g], q_b[g]};
        assign t_q[g] = r >= {1'b0, q_d[g]};
        assign t_r[g] = r - (t_q[g] ? {1'b0, q_d[g]} : 32'd0);
    end endgenerate
    always @(posedge clk) begin
        q_v <= rst ? 28'd0 : {q_v[26:0], v[5] && (f5 == DEEL || f5 == OMKEER)};
        q_o <= {q_o[26:0], do5}; q_z <= {q_z[26:0], dz5}; q_b <= {27'd0, db5};
        q_r[0] <= {3'd0, dr5}; q_d[0] <= dd5[30:0]; q_q[0] <= 0; q_e[0] <= de5; q_a[0] <= d5; q_k[0] <= k5; q_s[0] <= dk5;
        for (i = 0; i < 27; i = i + 1) begin
            q_r[i+1] <= t_r[i][30:0]; q_d[i+1] <= q_d[i]; q_q[i+1] <= {q_q[i][25:0], t_q[i]}; q_e[i+1] <= q_e[i]; q_a[i+1] <= q_a[i]; q_k[i+1] <= q_k[i]; q_s[i+1] <= q_s[i];
        end
    end
    reg  [26:0]        rf_r [0:31];
    reg  signed [6:0]  rf_k [0:31];
    assign             r_klaar = q_v[27] && q_o[27];
    always @(posedge clk) if (r_klaar) begin rf_r[q_k[27]] <= q_q[27]; rf_k[q_k[27]] <= q_s[27]; end
    assign r_r = rf_r[r_vak]; assign r_k = rf_k[r_vak];

    // ------------------------------------------------------------ wortel: 31 bits, een per klokslag
    reg  [61:0]        x_v;
    reg  [30:0]        x_q;
    reg  [33:0]        x_r;
    reg  [5:0]         x_n;
    reg  signed [11:0] x_e;
    reg  [8:0]         x_d;
    wire [33:0]        x_rn = {x_r[31:0], x_v[61:60]}, x_t = {1'b0, x_q, 2'b01};
    wire signed [11:0] x_en = ae - (ae[0] ? 12'sd37 : 12'sd38);
    always @(posedge clk) begin
        if (rst) begin w_bezig <= 0; x_n <= 0; end
        else begin
            if (go && fn == WORTEL) w_bezig <= 1; else if (x_n == 1) w_bezig <= 0;
            if (v[2] && f2 == WORTEL) x_n <= 32; else if (x_n != 0) x_n <= x_n - 1'b1;
        end
        if (v[2] && f2 == WORTEL) begin x_v <= ae[0] ? {1'b0, am, 37'd0} : {am, 38'd0}; x_q <= 0; x_r <= 0; x_e <= x_en >>> 1; x_d <= d2; end
        else if (x_n > 1) begin
            x_v <= x_v << 2; x_q <= {x_q[29:0], x_rn >= x_t}; x_r <= x_rn >= x_t ? x_rn - x_t : x_rn;
        end
    end

    // ------------------------------------------------------------ s_van: afronden op 24 bits
    reg                nv0, nv1, nv2, nv3;
    reg  [61:0]        ng0, ng1;
    reg  signed [11:0] ne0, ne1, ne2, ne3;
    reg  [8:0]         na0, na1, na2, na3;
    reg  [5:0]         nb1;
    reg                nr2;
    reg  [24:0]        ng2;
    reg  [23:0]        ng3;
    wire signed [6:0]  nk = $signed({1'b0, nb1}) - 7'sd24, nkm = -nk;
    wire [24:0]        nr = nr2 ? {1'b0, ng2[24:1]} + ng2[0] : ng2;
    always @(posedge clk) begin
        nv0 <= !rst && ((v[5] && (f5 == MAAL || (f5 >= VANMX && f5 <= SCHUIF))) || (q_v[27] && !q_o[27]) || x_n == 1);
        if (x_n == 1)                  begin ng0 <= x_q; ne0 <= x_e; na0 <= x_d; end
        else if (q_v[27] && !q_o[27])  begin ng0 <= q_z[27] ? 62'd0 : {35'd0, q_q[27]}; ne0 <= q_e[27]; na0 <= q_a[27]; end
        else                           begin ng0 <= f5 == MAAL ? {14'd0, p5} : f5 == SOM ? n5 : w5; ne0 <= e5; na0 <= d5; end
        nv1 <= nv0 && !rst; ng1 <= ng0; ne1 <= ne0; na1 <= na0; nb1 <= bits(ng0);
        nv2 <= nv1 && !rst; na2 <= na1; ne2 <= ng1 == 0 ? 12'sd0 : ne1 + nk; nr2 <= nk > 0; ng2 <= nk > 0 ? ng1 >> (nk - 1'b1) : ng1 << nkm;
        nv3 <= nv2 && !rst; na3 <= na2; ne3 <= ne2 + $signed({11'd0, nr[24]}); ng3 <= nr[24] ? nr[24:1] : nr[23:0];
    end
    assign uit_we = nv3; assign uit_a = na3; assign uit_d = {ne3, ng3};
endmodule
