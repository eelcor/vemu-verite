// meting_1768.sv - meetontwerp voor het DDR4 van de 1768: schrijft een patroon in een of beide kanalen, leest het terug met langlezer.sv en telt klokslagen en fouten.
// Bediening over de JTAG-kabel met fpga1768/jtag_brug.sv en bitnet/meting.py; alles behalve de regelaars loopt op 200 MHz uit een PLL.
// Opdrachten: 20 beginadres, 21 aantal woorden van 64 bytes per kanaal, 22 {kanalen[17:16], zaad[14:8], blok[2:0]}, 23 start: 1 schrijven, 2 lezen. 6 kiest het statuswoord.
// Status: 0 naam, 1 {klokslagen van het geheel, 0, kalibratie mislukt[1:0], gelukt[1:0], bezig[1:0]}; per kanaal k vanaf 4 + 4k: +0 {klokslagen, langste gat},
// +1 {foute woorden, paren met pariteitsfout}, +2 {ontvangen woorden, klokslagen tot het eerste paar}.
`default_nettype none
// Patroon van 512 bits bij een adres: xorshift van {zaad, adres}, per baan van 64 bits een andere vaste waarde erbij. Uitkomst een klokslag later.
module patroon (input wire clk, aan, input wire [24:0] adr, input wire [6:0] zaad, output wire [511:0] d);
    function [31:0] schud(input [31:0] a); reg [31:0] x; begin x = a ^ (a << 13); x = x ^ (x >> 17); schud = x ^ (x << 5); end endfunction
    reg [63:0] h;
    wire [31:0] s = schud({zaad, adr});
    always @(posedge clk) if (aan) h <= {schud(s), s};
    genvar i;
    generate for (i = 0; i < 8; i = i + 1) begin : baan wire [63:0] c = 64'h9E37_79B9_7F4A_7C15 * (i + 1); assign d[64*i +: 64] = h ^ c; end endgenerate
endmodule

module meet_kanaal (
    input  wire         clk, emif_rst_n, schrijf, lees,         // een klokslag lang
    input  wire  [24:0] adres,
    input  wire  [25:0] lengte,
    input  wire  [6:0]  zaad,
    input  wire  [2:0]  blok,
    output reg          bezig,
    output wire  [1:0]  cal,                                    // {mislukt, gelukt}
    output reg   [31:0] tijd, eerste, woorden, fouten, pfout, gat,
    input  wire         clk_ref, rzq,
    output wire  [0:0]  ck, ck_n, act_n, bg, cke, cs_n, odt, reset_n, par,
    output wire  [16:0] a,
    output wire  [1:0]  ba,
    input  wire  [0:0]  alert_n,
    inout  wire  [8:0]  dqs, dqs_n, dbi_n,
    inout  wire  [71:0] dq
);
    wire         u_clk, u_rst_n, u_ready, u_rv, l_read, cal_goed, cal_fout;
    wire [24:0]  l_addr;
    wire [6:0]   l_burst;
    wire [575:0] u_rdata;
    reg  [1:0]   cg = 0, cf = 0;
    always @(posedge clk) begin cg <= {cg[0], cal_goed}; cf <= {cf[0], cal_fout}; end
    assign cal = {cf[1], cg[1]};

    // ------------------------------------------------------------ schrijver, in de klok van de regelaar: elk woord een eigen aanvraag
    reg          s_t = 0, s1 = 0, s2 = 0, s_u = 0, s_a1 = 0, s_a2 = 0;
    reg          loopt = 0, v1 = 0, v2 = 0, u_an1 = 0, u_an = 0;
    reg  [24:0]  s_adr, a1, a2;
    reg  [25:0]  s_rest;
    wire [511:0] s_d;
    reg  [575:0] s_w;
    reg          a_write = 0;
    reg  [24:0]  a_addr;
    integer      k;
    wire         door = !a_write || u_ready;
    patroon ps (.clk(u_clk), .aan(door), .adr(s_adr), .zaad(zaad), .d(s_d));
    always @(posedge u_clk) begin
        u_an1 <= u_rst_n; u_an <= u_an1; s1 <= s_t; s2 <= s1;
        if (!loopt && s2 != s_u && u_an && !v1 && !v2 && !a_write) begin loopt <= 1; s_adr <= adres; s_rest <= lengte; end
        if (loopt && door) begin s_adr <= s_adr + 25'd1; s_rest <= s_rest - 26'd1; end
        if (door) begin
            v1 <= loopt; a1 <= s_adr;
            v2 <= v1; a2 <= a1; s_w[511:0] <= s_d;              // pariteit van een byte: die van het patroon
            for (k = 0; k < 64; k = k + 1) s_w[512 + k] <= ^s_d[8*k +: 8];
            a_write <= v2; a_addr <= a2;
        end
        if (loopt && door && s_rest == 26'd1) begin loopt <= 0; s_u <= !s_u; end
    end
    reg  [575:0] a_wdata;
    always @(posedge u_clk) if (door) a_wdata <= s_w;

    emif ddr (.global_reset_n(emif_rst_n), .pll_ref_clk(clk_ref), .oct_rzqin(rzq), .mem_ck(ck), .mem_ck_n(ck_n), .mem_a(a), .mem_act_n(act_n),
        .mem_ba(ba), .mem_bg(bg), .mem_cke(cke), .mem_cs_n(cs_n), .mem_odt(odt), .mem_reset_n(reset_n), .mem_par(par),
        .mem_alert_n(alert_n), .mem_dqs(dqs), .mem_dqs_n(dqs_n), .mem_dq(dq), .mem_dbi_n(dbi_n), .local_cal_success(cal_goed),
        .local_cal_fail(cal_fout), .emif_usr_reset_n(u_rst_n), .emif_usr_clk(u_clk), .amm_ready_0(u_ready), .amm_read_0(l_read), .amm_write_0(a_write),
        .amm_address_0(a_write ? a_addr : l_addr), .amm_readdata_0(u_rdata), .amm_writedata_0(a_wdata), .amm_burstcount_0(a_write ? 7'd1 : l_burst),
        .amm_byteenable_0({72{1'b1}}), .amm_readdatavalid_0(u_rv));

    // ------------------------------------------------------------ lezer en controle
    wire         l_klaar, geldig, half, laatste, mis;
    wire [1023:0] uit;
    langlezer lz (.clk(clk), .start(lees), .start_adr(adres), .start_lengte(lengte), .start_blok(blok), .start_klaar(l_klaar), .uit_geldig(geldig), .uit_half(half),
        .uit_laatste(laatste), .uit_fout(mis), .uit(uit), .uit_klaar(1'b1), .u_clk(u_clk), .u_rst_n(u_rst_n), .a_ready(u_ready), .a_rv(u_rv), .a_read(l_read),
        .a_addr(l_addr), .a_burst(l_burst), .a_rdata(u_rdata));
    reg  [24:0]  c_adr, c1;
    reg          g1 = 0, h1, g2 = 0, h2, g3 = 0, g4 = 0, wis = 0, leest = 0, wacht = 0;
    reg  [1023:0] u1, u2, x3;
    reg  [15:0]  o4;
    reg          f5a = 0, f5b = 0;
    reg  [7:0]   na = 0;
    reg  [31:0]  gat_nu;
    wire [511:0] p0, p1;
    patroon pa (.clk(clk), .aan(1'b1), .adr(c1), .zaad(zaad), .d(p0));
    patroon pb (.clk(clk), .aan(1'b1), .adr(c1 + 25'd1), .zaad(zaad), .d(p1));
    initial bezig = 0;
    always @(posedge clk) begin
        s_a1 <= s_u; s_a2 <= s_a1;
        g1 <= geldig; h1 <= half; u1 <= uit; c1 <= c_adr; if (geldig) c_adr <= c_adr + 25'd2;
        g2 <= g1; h2 <= h1; u2 <= u1;                            // p0 en p1 horen bij u2
        g3 <= g2; x3 <= {h2 ? 512'd0 : u2[1023:512] ^ p1, u2[511:0] ^ p0};
        g4 <= g3; for (k = 0; k < 16; k = k + 1) o4[k] <= x3[64*k +: 64] != 0;
        f5a <= g4 && o4[7:0] != 0; f5b <= g4 && o4[15:8] != 0;
        fouten <= fouten + {31'd0, f5a} + {31'd0, f5b};
        if (bezig) tijd <= tijd + 32'd1;
        if (leest && geldig) begin
            woorden <= woorden + (half ? 32'd1 : 32'd2); pfout <= pfout + {31'd0, mis}; gat_nu <= 0;
            if (woorden == 0) eerste <= tijd; else if (gat_nu > gat) gat <= gat_nu;
            if (laatste) begin leest <= 0; bezig <= 0; end
        end else gat_nu <= gat_nu + 32'd1;
        if (wacht && s_t == s_a2) begin wacht <= 0; bezig <= 0; end
        if ((schrijf || lees) && !bezig && lengte != 0) begin
            tijd <= 0; eerste <= 0; woorden <= 0; fouten <= 0; pfout <= 0; gat <= 0; gat_nu <= 0; bezig <= 1; c_adr <= adres;
            if (schrijf) begin s_t <= !s_t; wacht <= 1; end else leest <= 1;
        end
    end
endmodule

module meting_1768 #(parameter OPSTART = 16) (
    input  wire         clk_u59,                                 // 100 MHz
    output wire  [8:0]  leds,
    input  wire         altera_reserved_tck, altera_reserved_tms, altera_reserved_tdi, altera_reserved_ntrst,
    output wire         altera_reserved_tdo,
    input  wire         clk_y4, ddr_rzq,
    output wire  [0:0]  ddr_ck, ddr_ck_n, ddr_act_n, ddr_bg, ddr_cke, ddr_cs_n, ddr_odt, ddr_reset_n, ddr_par,
    output wire  [16:0] ddr_a,
    output wire  [1:0]  ddr_ba,
    input  wire  [0:0]  ddr_alert_n,
    inout  wire  [8:0]  ddr_dqs, ddr_dqs_n, ddr_dbi_n,
    inout  wire  [71:0] ddr_dq,
    input  wire         clk_y3, ddr2_rzq,
    output wire  [0:0]  ddr2_ck, ddr2_ck_n, ddr2_act_n, ddr2_bg, ddr2_cke, ddr2_cs_n, ddr2_odt, ddr2_reset_n, ddr2_par,
    output wire  [16:0] ddr2_a,
    output wire  [1:0]  ddr2_ba,
    input  wire  [0:0]  ddr2_alert_n,
    inout  wire  [8:0]  ddr2_dqs, ddr2_dqs_n, ddr2_dbi_n,
    inout  wire  [71:0] ddr2_dq
);
    wire tck, tms, tdi, tdo, clk, vast;
`ifdef QUARTUS
    twentynm_jtag tap (.tck(altera_reserved_tck), .tms(altera_reserved_tms), .tdi(altera_reserved_tdi), .tdo(altera_reserved_tdo), .ntrst(altera_reserved_ntrst),
        .tdouser(tdo), .tckutap(tck), .tmsutap(tms), .tdiutap(tdi));
    reg [7:0] p_tel = 0; reg p_rst = 1;                         // Quartus eist een echte reset op de PLL: 2,5 us na het laden
    always @(posedge clk_u59) begin if (!(&p_tel)) p_tel <= p_tel + 8'd1; p_rst <= !(&p_tel); end
    meet_pll pll (.rst(p_rst), .refclk(clk_u59), .locked(vast), .outclk_0(clk));
`else
    assign {tck, tms, tdi, altera_reserved_tdo} = {altera_reserved_tck, altera_reserved_tms, altera_reserved_tdi, tdo};
    reg s_clk = 0; always #2.5 s_clk = !s_clk;
    assign clk = s_clk, vast = 1'b1;
`endif
    reg  [OPSTART-1:0] op_start = 0;
    reg  [1:0]  vq = 0;
    reg         rst = 1, emif_rst_n = 0;
    always @(posedge clk) begin
        vq <= {vq[0], vast}; if (!vq[1]) op_start <= 0; else if (!(&op_start)) op_start <= op_start + 1'b1;
        rst <= !(&op_start); emif_rst_n <= !rst;                 // beide regelaars delen een reset, zie fpga1768/verite_1768.sv
    end

    wire        op_v, j_req, j_we;
    wire [7:0]  op;
    wire [31:0] arg;
    reg  [63:0] status;
    reg         j_rv = 0;
    always @(posedge clk) j_rv <= j_req && !j_we;
    jtag_brug brug (.tck(tck), .tms(tms), .tdi(tdi), .tdo(tdo), .clk(clk), .rst(rst), .op_v(op_v), .op(op), .arg(arg), .status(status), .m_req(j_req), .m_we(j_we), .m_addr(), .m_wdata(),
        .m_gnt(1'b1), .m_rv(j_rv), .m_rdata(64'd0), .q_v(), .q_d());

    reg  [24:0] adres = 0;
    reg  [25:0] lengte = 0;
    reg  [17:0] keus = 0;
    reg  [3:0]  kies = 0;
    reg  [1:0]  schrijf = 0, lees = 0;
    reg  [31:0] totaal = 0;
    wire [1:0]  bezig, k1_cal, k2_cal;
    wire        rust = bezig == 0 && schrijf == 0 && lees == 0;
    wire [31:0] tijd1, eerste1, woorden1, fouten1, pfout1, gat1, tijd2, eerste2, woorden2, fouten2, pfout2, gat2;
    always @(posedge clk) begin
        schrijf <= 0; lees <= 0;
        if (op_v && op == 8'd6) kies <= arg[3:0];
        if (op_v && rust) case (op)                              // tijdens een meting blijven adres, lengte en zaad staan
            8'd20: adres <= arg[24:0];
            8'd21: lengte <= arg[25:0];
            8'd22: keus <= arg[17:0];
            8'd23: begin schrijf <= arg[0] ? keus[17:16] : 2'd0; lees <= arg[1] && !arg[0] ? keus[17:16] : 2'd0; totaal <= 0; end
            default: ;
        endcase
        else if (bezig != 0) totaal <= totaal + 32'd1;
        case (kies)
            4'd0: status <= 64'h4444_524D_4554_454E;             // DDRMETEN
            4'd1: status <= {totaal, 26'd0, k2_cal[1], k1_cal[1], k2_cal[0], k1_cal[0], rust ? 2'd0 : bezig | schrijf | lees};
            4'd4: status <= {tijd1, gat1};     4'd5: status <= {fouten1, pfout1};   4'd6: status <= {woorden1, eerste1};
            4'd8: status <= {tijd2, gat2};     4'd9: status <= {fouten2, pfout2};   4'd10: status <= {woorden2, eerste2};
            default: status <= 0;
        endcase
    end
    meet_kanaal k1 (.clk(clk), .emif_rst_n(emif_rst_n), .schrijf(schrijf[0]), .lees(lees[0]), .adres(adres), .lengte(lengte), .zaad(keus[14:8]), .blok(keus[2:0]), .bezig(bezig[0]), .cal(k1_cal),
        .tijd(tijd1), .eerste(eerste1), .woorden(woorden1), .fouten(fouten1), .pfout(pfout1), .gat(gat1),
        .clk_ref(clk_y4), .rzq(ddr_rzq), .ck(ddr_ck), .ck_n(ddr_ck_n), .act_n(ddr_act_n), .bg(ddr_bg), .cke(ddr_cke), .cs_n(ddr_cs_n), .odt(ddr_odt), .reset_n(ddr_reset_n), .par(ddr_par),
        .a(ddr_a), .ba(ddr_ba), .alert_n(ddr_alert_n), .dqs(ddr_dqs), .dqs_n(ddr_dqs_n), .dbi_n(ddr_dbi_n), .dq(ddr_dq));
    meet_kanaal k2 (.clk(clk), .emif_rst_n(emif_rst_n), .schrijf(schrijf[1]), .lees(lees[1]), .adres(adres), .lengte(lengte), .zaad(keus[14:8]), .blok(keus[2:0]), .bezig(bezig[1]), .cal(k2_cal),
        .tijd(tijd2), .eerste(eerste2), .woorden(woorden2), .fouten(fouten2), .pfout(pfout2), .gat(gat2),
        .clk_ref(clk_y3), .rzq(ddr2_rzq), .ck(ddr2_ck), .ck_n(ddr2_ck_n), .act_n(ddr2_act_n), .bg(ddr2_bg), .cke(ddr2_cke), .cs_n(ddr2_cs_n), .odt(ddr2_odt), .reset_n(ddr2_reset_n), .par(ddr2_par),
        .a(ddr2_a), .ba(ddr2_ba), .alert_n(ddr2_alert_n), .dqs(ddr2_dqs), .dqs_n(ddr2_dqs_n), .dbi_n(ddr2_dbi_n), .dq(ddr2_dq));
    assign leds = {fouten1 != 0 || fouten2 != 0, pfout1 != 0 || pfout2 != 0, bezig, k2_cal, k1_cal, vast};
endmodule
`default_nettype wire
