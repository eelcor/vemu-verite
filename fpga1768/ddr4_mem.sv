// ddr4_mem.sv - tussengeheugen van 512 KB voor het DDR4 van de 1768, met een geheugenpoort (m_) zoals die van ram_1768.
//
// 4 wegen x 512 rijen x 256 bytes, terugschrijvend. Een aanvraag komt in een rij van 8 en loopt door de pijplijn: s1 adres naar de tags,
// s3 tags bekend, s4 raak of mis, s5 adres naar de gegevens, s8 antwoord. Antwoorden komen in volgorde terug, elke cyclus één bij treffers.
// Bij een misser wordt alles achter die aanvraag weggegooid; is de regel binnen, dan begint de pijplijn opnieuw bij de aanvraag die miste.
// Het DDR4 heeft 72 datalijnen: 512 bits gegevens per woord, en in de overige 64 een pariteitsbit per byte. Fouten worden geteld (pfout).
// Na het aanzetten staat er willekeur in het DDR4: tel pas fouten (opdracht 11 zet op nul) als het gebruikte stuk een keer beschreven is.
// De kant van de DDR4-regelaar (u_clk, 266 MHz) hangt met twee FIFO's aan de klok van de chip.
`default_nettype none
module ddr4_mem #(parameter LOGR = 9) (
    input  wire         clk, rst,
    input  wire         m_req, m_we, m_leeg,                 // m_leeg: adres buiten het geheugen, lezen geeft 0 en schrijven doet niets
    input  wire  [1:0]  m_wie,                               // komt met het antwoord terug
    input  wire  [30:0] m_addr,
    input  wire  [7:0]  m_be,
    input  wire  [63:0] m_wdata,
    output wire         m_gnt, m_rv,
    output wire  [1:0]  m_rwie,
    output reg   [63:0] m_rdata,
    input  wire         tel_wis,                             // tellers op nul
    output reg   [15:0] pfout, missers,
    // naar de DDR4-regelaar (Avalon-MM)
    input  wire         u_clk, u_rst_n,
    input  wire         a_ready, a_rv,
    output reg          a_read, a_write,
    output reg   [24:0] a_addr,
    output reg  [575:0] a_wdata,
    output wire  [6:0]  a_burst,
    input  wire [575:0] a_rdata
);
    localparam TB = 31 - 8 - LOGR;                           // tagbits
    localparam WIS = 3'd0, RUST = 3'd1, KIJK = 3'd2, KIJK2 = 3'd3, KIES = 3'd4, VRAAG = 3'd5, VUL = 3'd6, KLAAR = 3'd7;
    reg  [2:0]  st;

    // ------------------------------------------------------------ rij: rc = voorste die nog niet zeker is, rs = volgende voor de pijplijn
    reg  [103:0] rij [0:7];                                  // {wie, leeg, we, adres 30:3, be, data}
    reg  [2:0]  wp, rc, rs;
    reg  [3:0]  aantal;                                      // vanaf rc
    reg  [3:0]  wacht;                                       // vanaf rs
    assign m_gnt = !aantal[3] && st != WIS;
    wire        in = m_req && m_gnt;

    // ------------------------------------------------------------ pijplijn
    reg  [4:1]  v;
    reg  [2:0]  n1, n2, n3, n4;
    reg  [103:0] p1, p2, p3, p4;
    reg  [3:0]  raak4;
    wire [1:0]  weg4 = {raak4[3] | raak4[2], raak4[3] | raak4[1]};
    reg  [4*(TB+1)-1:0] t4;
    wire [4*(TB+1)-1:0] t3;
    wire [27:0] a3 = p3[99:72], a4 = p4[99:72];            // adres 30:3
    wire        we4 = p4[100], leeg4 = p4[101];
    wire        goed = v[4] && (leeg4 || raak4 != 0);
    wire        mis = v[4] && !goed;
    wire        neem = wacht != 0 && st == RUST && !mis;
    wire [LOGR-1:0] s4 = a4[5 +: LOGR];
    integer i;

    // tags: {geldig, tag} per weg
    reg         t_we;
    reg  [1:0]  t_weg;
    reg  [LOGR-1:0] t_rij;
    reg  [TB:0] t_d;
    genvar g;
    generate for (g = 0; g < 4; g = g + 1) begin : tags
        (* ramstyle = "M20K, no_rw_check" *) reg [TB:0] tag [0:(1 << LOGR) - 1];
        reg [TB:0] q1, q2;
        always @(posedge clk) begin
            if (t_we && (t_weg == g || st == WIS)) tag[t_rij] <= t_d;
            q1 <= tag[p1[77 +: LOGR]]; q2 <= q1;
        end
        assign t3[g*(TB+1) +: TB+1] = q2;
    end endgenerate

    // vuil per weg, en de volgorde van gebruik (boompje van 3 bits); alleen gelezen bij een misser
    reg  [3:0]  vuil_q;
    reg  [2:0]  boom_q;
    reg  [LOGR-1:0] m_rij;
    reg  [1:0]  weg;
    wire        schoon = st == KLAAR;
    generate for (g = 0; g < 4; g = g + 1) begin : vuilbits
        (* ramstyle = "MLAB, no_rw_check" *) reg bitje [0:(1 << LOGR) - 1];
        always @(posedge clk) begin
            if (schoon ? weg == g : goed && !leeg4 && we4 && weg4 == g) bitje[schoon ? m_rij : s4] <= !schoon;
            vuil_q[g] <= bitje[m_rij];
        end
    end endgenerate
    (* ramstyle = "MLAB, no_rw_check" *) reg b0 [0:(1 << LOGR) - 1], b1 [0:(1 << LOGR) - 1], b2 [0:(1 << LOGR) - 1];
    always @(posedge clk) begin
        if (goed && !leeg4) begin b0[s4] <= !weg4[1]; if (!weg4[1]) b1[s4] <= !weg4[0]; else b2[s4] <= !weg4[0]; end
        boom_q <= {b2[m_rij], b1[m_rij], b0[m_rij]};
    end

    // ------------------------------------------------------------ gegevens: 8 banen van 64 bits, één adres
    reg  [LOGR+3:0] d_a;                                     // {weg, rij, woord}
    reg  [7:0]  d_we, d_be;
    reg  [511:0] d_d;
    wire [511:0] d_q;
    reg  [8:5]  l_v;
    reg  [2:0]  l_baan [5:7];
    reg  [1:0]  l_wie [5:8];
    reg  [7:5]  l_leeg, e_v;
    generate for (g = 0; g < 8; g = g + 1) begin : baan
        ram_bank #(.A(LOGR + 4)) b (.clk(clk), .we(d_we[g]), .a(d_a), .be(d_be), .d(d_d[511 - 64 * g -: 64]), .q(d_q[511 - 64 * g -: 64]));
    end endgenerate
    assign m_rv = l_v[8];
    assign m_rwie = l_wie[8];

    // ------------------------------------------------------------ missers
    reg  [TB-1:0] m_tag, oud_tag;
    reg  [4*(TB+1)-1:0] m_t;
    reg  [2:0]  tel;
    wire [3:0]  geldig = {m_t[3*(TB+1)+TB], m_t[2*(TB+1)+TB], m_t[(TB+1)+TB], m_t[TB]};
    wire [1:0]  offer = !geldig[0] ? 2'd0 : !geldig[1] ? 2'd1 : !geldig[2] ? 2'd2 : !geldig[3] ? 2'd3 : boom_q[0] ? {1'b1, boom_q[2]} : {1'b0, boom_q[1]};
    reg         terug;                                       // de oude regel moet eerst naar het DDR4
    reg  [1:0]  e_tel;
    reg         c_duw, c_we;
    reg  [24:0] c_a;
    reg  [511:0] c_d;
    wire        c_ruim, r_leeg;
    wire [575:0] r_q;
    wire        r_haal = st == VUL && !r_leeg;
    function [63:0] par(input [511:0] x); integer k; for (k = 0; k < 64; k = k + 1) par[k] = ^x[8 * k +: 8]; endfunction
    reg         q_v;
    reg  [575:0] q_d;
    always @(posedge clk) begin                              // pariteit een cyclus later nakijken
        q_v <= r_haal; q_d <= r_q;
        if (q_v && par(q_d[511:0]) != q_d[575:512] && !(&pfout)) pfout <= pfout + 16'd1;
        if (rst || tel_wis) pfout <= 0;
    end

    always @(posedge clk) begin
        // rij
        if (in) begin rij[wp] <= {m_wie, m_leeg, m_we, m_addr[30:3], m_be, m_wdata}; wp <= wp + 3'd1; end
        aantal <= aantal + {3'b0, in} - {3'b0, goed};
        wacht <= wacht + {3'b0, in} - {3'b0, neem};
        if (neem) rs <= rs + 3'd1;
        if (goed) rc <= rc + 3'd1;
        // pijplijn
        v <= {v[3:1], neem};
        p1 <= rij[rs]; p2 <= p1; p3 <= p2; p4 <= p3; n1 <= rs; n2 <= n1; n3 <= n2; n4 <= n3;
        for (i = 0; i < 4; i = i + 1) raak4[i] <= t3[i*(TB+1) +: TB+1] == {1'b1, a3[27 -: TB]};
        t4 <= t3;
        // s5: gegevens
        d_we <= 0; d_be <= p4[71:64]; d_d <= {8{p4[63:0]}}; d_a <= {weg4, s4, a4[4:3]};
        if (goed && we4 && !leeg4) d_we <= 8'd1 << a4[2:0];
        l_v <= {l_v[7:5], goed && !we4}; l_baan[5] <= a4[2:0]; l_baan[6] <= l_baan[5]; l_baan[7] <= l_baan[6];
        l_wie[5] <= p4[103:102]; for (i = 6; i <= 8; i = i + 1) l_wie[i] <= l_wie[i - 1];
        l_leeg <= {l_leeg[6:5], leeg4};
        m_rdata <= l_leeg[7] ? 64'd0 : d_q[511 - 64 * l_baan[7] -: 64];
        // oude regel lezen en wegsturen
        e_v <= {e_v[6:5], 1'b0};
        c_duw <= 0; c_we <= 1; c_d <= d_q;
        if (e_v[7]) begin c_duw <= 1; c_a <= {oud_tag, m_rij, e_tel}; e_tel <= e_tel + 2'd1; end

        t_we <= 0;
        if (tel_wis) missers <= 0;
        if (mis) begin
            st <= KIJK; m_rij <= s4; m_tag <= a4[27 -: TB]; m_t <= t4; missers <= missers + 16'd1;
            v <= 0; rs <= n4; wacht <= aantal + {3'b0, in};
        end
        case (st)
            WIS: begin t_we <= 1; t_d <= 0; t_rij <= t_rij + 1'b1; if (t_we && (&t_rij)) begin st <= RUST; t_we <= 0; end end
            KIJK: st <= KIJK2;                               // vuil_q en boom_q komen eraan
            KIJK2: st <= KIES;
            KIES: begin weg <= offer; terug <= geldig[offer] && vuil_q[offer]; oud_tag <= m_t[offer*(TB+1) +: TB]; tel <= 0; e_tel <= 0; if (c_ruim) st <= VRAAG; end
            VRAAG: begin                                     // vraag eerst de nieuwe regel, lees intussen de oude
                tel <= tel + 3'd1;
                if (tel == 0) begin c_duw <= 1; c_we <= 0; c_a <= {m_tag, m_rij, 2'b00}; end
                if (terug && !tel[2]) begin d_a <= {weg, m_rij, tel[1:0]}; e_v[5] <= 1; end
                if (tel == 3'd4) begin st <= VUL; tel <= 0; end
            end
            VUL: if (!r_leeg) begin
                d_a <= {weg, m_rij, tel[1:0]}; d_we <= 8'hFF; d_be <= 8'hFF; d_d <= r_q[511:0]; tel <= tel + 3'd1;
                if (tel[1:0] == 2'd3) begin st <= KLAAR; t_we <= 1; t_weg <= weg; t_rij <= m_rij; t_d <= {1'b1, m_tag}; end
            end
            KLAAR: st <= RUST;
            default: ;
        endcase
        if (rst) begin
            st <= WIS; t_we <= 0; t_rij <= {LOGR{1'b1}}; wp <= 0; rc <= 0; rs <= 0; aantal <= 0; wacht <= 0; v <= 0; l_v <= 0; e_v <= 0; c_duw <= 0; missers <= 0; d_we <= 0;
        end
    end

    // ------------------------------------------------------------ naar de klok van de regelaar en terug
    wire [601:0] o_q;
    wire        o_leeg;
    reg         u_an = 0, u_an1 = 0;
    reg  [575:0] w_d;
    reg         w_v = 0, w_we;
    reg  [24:0] w_a;
    always @(posedge clk) begin w_v <= c_duw && !rst; w_we <= c_we; w_a <= c_a; w_d <= {par(c_d), c_d}; end
    wire        o_haal = u_an && !o_leeg && (!(a_read || a_write) || a_ready);
    klok_fifo #(.W(602), .LOG(4), .RUIM(6)) heen (.w_clk(clk), .duw(w_v), .d({w_we, w_a, w_d}), .ruim(c_ruim), .r_clk(u_clk), .haal(o_haal), .q(o_q), .leeg(o_leeg));
    assign a_burst = a_read ? 7'd4 : 7'd1;
    always @(posedge u_clk) begin
        u_an1 <= u_rst_n; u_an <= u_an1;
        if (!(a_read || a_write) || a_ready) begin a_read <= o_haal && !o_q[601]; a_write <= o_haal && o_q[601]; {a_addr, a_wdata} <= o_q[600:0]; end
        if (!u_an) begin a_read <= 0; a_write <= 0; end
    end
    reg         b_v = 0;
    reg  [575:0] b_d;
    always @(posedge u_clk) begin b_v <= a_rv && u_an; b_d <= a_rdata; end
    klok_fifo #(.W(576), .LOG(4), .RUIM(1)) retour (.w_clk(u_clk), .duw(b_v), .d(b_d), .ruim(), .r_clk(clk), .haal(r_haal), .q(r_q), .leeg(r_leeg));
endmodule

// Een kanaal: tussengeheugen, de regelaar van Intel en de stand {pariteitsfouten, missers, 0, kalibratie mislukt, gelukt}.
module ddr4_kanaal #(parameter LOGR = 9) (
    input  wire         clk, rst, emif_rst_n,
    input  wire         m_req, m_we, m_leeg,
    input  wire  [1:0]  m_wie,
    input  wire  [30:0] m_addr,
    input  wire  [7:0]  m_be,
    input  wire  [63:0] m_wdata,
    output wire         m_gnt, m_rv,
    output wire  [1:0]  m_rwie,
    output wire  [63:0] m_rdata,
    input  wire         tel_wis,
    output wire  [63:0] stand,
    input  wire         clk_ref, rzq,                        // pennen
    output wire  [0:0]  ck, ck_n, act_n, bg, cke, cs_n, odt, reset_n, par,
    output wire  [16:0] a,
    output wire  [1:0]  ba,
    input  wire  [0:0]  alert_n,
    inout  wire  [8:0]  dqs, dqs_n, dbi_n,
    inout  wire  [71:0] dq
);
    wire        u_clk, u_rst_n, u_ready, u_rv, u_read, u_write, cal_goed, cal_fout;
    wire [24:0] u_addr;
    wire [575:0] u_wdata, u_rdata;
    wire [6:0]  u_burst;
    wire [15:0] pfout, missers;
    reg  [1:0]  cal_g, cal_f;
    always @(posedge clk) begin cal_g <= {cal_g[0], cal_goed}; cal_f <= {cal_f[0], cal_fout}; end
    assign stand = {pfout, missers, 30'd0, cal_f[1], cal_g[1]};
    ddr4_mem #(.LOGR(LOGR)) ram (.clk(clk), .rst(rst), .m_req(m_req), .m_we(m_we), .m_leeg(m_leeg), .m_wie(m_wie), .m_addr(m_addr), .m_be(m_be), .m_wdata(m_wdata),
        .m_gnt(m_gnt), .m_rv(m_rv), .m_rwie(m_rwie), .m_rdata(m_rdata), .tel_wis(tel_wis), .pfout(pfout), .missers(missers),
        .u_clk(u_clk), .u_rst_n(u_rst_n), .a_ready(u_ready), .a_rv(u_rv), .a_read(u_read), .a_write(u_write), .a_addr(u_addr), .a_wdata(u_wdata), .a_burst(u_burst),
        .a_rdata(u_rdata));
    emif ddr (.global_reset_n(emif_rst_n), .pll_ref_clk(clk_ref), .oct_rzqin(rzq), .mem_ck(ck), .mem_ck_n(ck_n), .mem_a(a), .mem_act_n(act_n),
        .mem_ba(ba), .mem_bg(bg), .mem_cke(cke), .mem_cs_n(cs_n), .mem_odt(odt), .mem_reset_n(reset_n), .mem_par(par),
        .mem_alert_n(alert_n), .mem_dqs(dqs), .mem_dqs_n(dqs_n), .mem_dq(dq), .mem_dbi_n(dbi_n), .local_cal_success(cal_goed),
        .local_cal_fail(cal_fout), .emif_usr_reset_n(u_rst_n), .emif_usr_clk(u_clk), .amm_ready_0(u_ready), .amm_read_0(u_read), .amm_write_0(u_write),
        .amm_address_0(u_addr), .amm_readdata_0(u_rdata), .amm_writedata_0(u_wdata), .amm_burstcount_0(u_burst), .amm_byteenable_0({72{1'b1}}), .amm_readdatavalid_0(u_rv));
endmodule

// FIFO tussen twee klokken: tellers in Gray-code. `ruim` = er kunnen minstens RUIM woorden bij. Zonder reset: begint leeg na het laden.
module klok_fifo #(parameter W = 8, LOG = 4, RUIM = 1) (
    input  wire         w_clk, duw,
    input  wire [W-1:0] d,
    output reg          ruim,
    input  wire         r_clk, haal,
    output wire [W-1:0] q,
    output wire         leeg
);
    (* ramstyle = "MLAB, no_rw_check" *) reg [W-1:0] mem [0:(1 << LOG) - 1];
    reg  [LOG:0] wb = 0, wg = 0, rb = 0, rg = 0, wg1 = 0, wg2 = 0, rg1 = 0, rg2 = 0;
    wire [LOG:0] wn = wb + {{LOG{1'b0}}, duw}, rn = rb + {{LOG{1'b0}}, haal};
    function [LOG:0] bin(input [LOG:0] x); integer k; begin bin[LOG] = x[LOG]; for (k = LOG - 1; k >= 0; k = k - 1) bin[k] = bin[k + 1] ^ x[k]; end endfunction
    reg  [LOG:0] vol;
    initial ruim = 0;
    always @(posedge w_clk) begin
        if (duw) mem[wb[LOG-1:0]] <= d;
        wb <= wn; wg <= wn ^ (wn >> 1); rg1 <= rg; rg2 <= rg1;
        vol <= wn - bin(rg2); ruim <= vol <= (1 << LOG) - RUIM - 1;
    end
    always @(posedge r_clk) begin rb <= rn; rg <= rn ^ (rn >> 1); wg1 <= wg; wg2 <= wg1; end
    assign q = mem[rb[LOG-1:0]];
    assign leeg = wg2 == rg;
endmodule
`default_nettype wire
