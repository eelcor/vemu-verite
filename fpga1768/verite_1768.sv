// verite_1768.sv - de chip op een Microsoft Catapult 1768 (Arria 10), met een JTAG-brug en 4 MB blok-RAM, of met DDR4 staat aan het DDR4
// op de kaart: dan ziet de chip ook 4 MB, en de host twee kanalen van 2 GB. Geen beelduitvoer:
// de host leest het beeld uit het geheugen. De chip begint op adres 0x100 zodra besturing bit 0 hoog is.
// Met de macro PC zit er een z86 bij (pc/), die de chip via PCI bestuurt; besturing bit 0 zet dan de pc aan en opdracht 5 doet niets.
// Met de macro DOS (en DDR4) staat er een losse DOS-pc naast de chip (pc/pc_dos.sv), met geheugen en schijf in kanaal 2: opdracht 12 toets, 13 aan (bit 0),
// 14 grootte van de schijf in sectoren, 15 cilinders; status 8 {begin beeld, cursor, eip}, 9 {geschreven sectoren, poort 80, stil, aan}, 10 kenmerk, 12 woorden in de wachtrij, 13 {klokken dat de Voodoo bezig is, klokken dat de bus op hem wacht}, 14 {woorden naar de Voodoo, nu in zijn rij},
// 11 VGA {beeldnummer, tekst van 80x25, breed, hoog}. De VGA zet zijn beelden in kanaal 1 vanaf 16 MB; opdracht 10 met 0 comprimeert het laatste, op maat.
// Met de macro's DOS en VRTPCI hangt de chip als PCI-kaart aan de DOS-pc: hij heeft dan 8 MB (kanaal 1, vanaf 0), gaat aan met opdracht 13 (3 en 5 doen niets), en
// status 6, 11 en opdracht 10 volgen het beeld dat aanstaat: dat van de VGA of dat van de Vérité (status 11 bit 48). Status 10 geeft dan versie 3.
// Met de macro GELUID zit er een Sound Blaster 16 in die pc (pc/geluid.sv); status 10 heeft dan bit 8 en status 15 telt de regels geluid in de ring op FF00000 (host: 8FF00000).
// Met VOODOO er ook bij hangt er een Voodoo 1 (pc/voodoo.sv, zSST) naast de Vérité, met zijn 8 MB in kanaal 1 vanaf 24 MB. Zet een programma hem aan, dan gaat zijn beeld voor.
// Status 11 bit 48 is dan ook hoog (het nummer telt beeldtijden, geen beelden) en bit 49 zegt dat het de Voodoo is. Status 10 geeft versie 4. Alleen in simulatie getoetst.
`default_nettype none
module verite_1768 #(parameter OPSTART = 16, LEDTIK = 22, VTIK = 1666666, parameter [27:0] PCHZ =
`ifdef PCKLOK
    28'd`PCKLOK
`else
    28'd50_000_000
`endif
) (
    input  wire         clk_u59,                             // 100 MHz
    output wire  [8:0]  leds,
    input  wire         altera_reserved_tck, altera_reserved_tms, altera_reserved_tdi, altera_reserved_ntrst,
    output wire         altera_reserved_tdo
`ifdef DDR4
    , input wire        clk_y4, ddr_rzq,                     // 266,667 MHz
    output wire  [0:0]  ddr_ck, ddr_ck_n, ddr_act_n, ddr_bg, ddr_cke, ddr_cs_n, ddr_odt, ddr_reset_n, ddr_par,
    output wire  [16:0] ddr_a,
    output wire  [1:0]  ddr_ba,
    input  wire  [0:0]  ddr_alert_n,
    inout  wire  [8:0]  ddr_dqs, ddr_dqs_n, ddr_dbi_n,
    inout  wire  [71:0] ddr_dq
    , input wire        clk_y3, ddr2_rzq,                     // kanaal 2
    output wire  [0:0]  ddr2_ck, ddr2_ck_n, ddr2_act_n, ddr2_bg, ddr2_cke, ddr2_cs_n, ddr2_odt, ddr2_reset_n, ddr2_par,
    output wire  [16:0] ddr2_a,
    output wire  [1:0]  ddr2_ba,
    input  wire  [0:0]  ddr2_alert_n,
    inout  wire  [8:0]  ddr2_dqs, ddr2_dqs_n, ddr2_dbi_n,
    inout  wire  [71:0] ddr2_dq
`endif
);
    wire tck, tms, tdi, tdo;
`ifdef QUARTUS
    twentynm_jtag tap (.tck(altera_reserved_tck), .tms(altera_reserved_tms), .tdi(altera_reserved_tdi), .tdo(altera_reserved_tdo), .ntrst(altera_reserved_ntrst),
        .tdouser(tdo), .tckutap(tck), .tmsutap(tms), .tdiutap(tdi));
`else
    assign {tck, tms, tdi, altera_reserved_tdo} = {altera_reserved_tck, altera_reserved_tms, altera_reserved_tdi, tdo};
`endif
    wire        clk = clk_u59;
    reg  [OPSTART-1:0] op_start = 0;
    reg         rst = 1;
    always @(posedge clk) begin if (!(&op_start)) op_start <= op_start + 1'b1; rst <= !(&op_start); end

    // ------------------------------------------------------------ brug en besturing
    wire        op_v, j_req, j_we, j_gnt, j_rv, q_v;
    wire [7:0]  op;
    wire [31:0] arg, j_addr;
    wire [63:0] j_wdata, q_d;
    reg  [63:0] status;
    wire [63:0] m_rdata;
    reg         loopt;
    reg  [3:0]  kies;
    reg         c_rst;
    wire        gnt2, rv2;                                   // kanaal 2 van het DDR4
    wire [63:0] rdata2, ddr_st2;
    jtag_brug brug (.tck(tck), .tms(tms), .tdi(tdi), .tdo(tdo), .clk(clk), .rst(rst), .op_v(op_v), .op(op), .arg(arg), .status(status),
        .m_req(j_req), .m_we(j_we), .m_addr(j_addr), .m_wdata(j_wdata), .m_gnt(j_gnt), .m_rv(j_rv), .m_rdata(rv2 ? rdata2 : m_rdata), .q_v(q_v), .q_d(q_d));

    // opdrachtrij: 4096 x twee woorden, daarna de invoer-FIFO van de chip
    (* ramstyle = "M20K" *) reg [64:0] rij [0:4095];
    reg  [64:0] kop;
    reg  [12:0] wp, rp;
    reg         kop_v, haal_v, hoog;                          // haal_v: kop komt net uit het geheugen
    wire [5:0]  fin_cnt;
    wire [15:0] rij_n;                                       // woorden in de wachtrij van vrt_host voor de FIFO; 0 zonder die rij
    wire        duw = kop_v && fin_cnt < 6'd28;
    wire        kop_op = duw && (hoog || !kop[64]);
    wire        los = op_v && op == 8'd5;
    always @(posedge clk) begin
        if (q_v || los) begin rij[wp[11:0]] <= los ? {1'b0, arg, 32'b0} : {1'b1, q_d}; wp <= wp + 13'd1; end
        haal_v <= 0;
        if (!kop_v && !haal_v && rp != wp) begin haal_v <= 1; kop <= rij[rp[11:0]]; rp <= rp + 13'd1; end
        if (haal_v) begin kop_v <= 1; hoog <= 0; end
        if (duw) begin hoog <= 1; if (kop_op) kop_v <= 0; end
        if (rst || !loopt) begin rp <= 0; kop_v <= 0; haal_v <= 0; hoog <= 0; end
        if (rst || (op_v && op == 8'd3 && !arg[0])) wp <= 0;
    end

    // ------------------------------------------------------------ de chip
    wire        zet_v, zet_ok, stap, stap_open, x_req, x_we, x_ack;      // losse instructies van de host, en de beeldregisters
    wire [31:0] zet_d, v_pc, v_insn, x_wd, x_q;
    wire [9:3]  x_a;
    wire        c_req, c_we, c_gnt, c_rv, rom_req, halted, illegal, fill_idle, pe_idle, mem_rust, d_issue;
    wire [31:0] c_addr;
    wire [7:0]  c_be;
    wire [63:0] c_wdata;
    wire [23:0] halt_cause;
    wire [3:0]  fout_cnt;
    wire [31:0] v_q0;
    wire        e_bezig;
    reg         e_uit;                                       // de encoder moet nog beginnen, zie daar
    wire        e_wil = (op_v && op == 8'd10) || e_uit;
    reg         rom_ack;
    always @(posedge clk) rom_ack <= rom_req;
`ifdef PC
    // De processor loopt op de halve klok. De beeldwissel komt 60 keer per seconde, maar niet zolang de encoder een beeld leest.
    reg         clk_pc = 0;
    always @(posedge clk) clk_pc <= !clk_pc;
    reg  [1:0]  pc_rst_n = 0;
    always @(posedge clk_pc) pc_rst_n <= {pc_rst_n[0], !c_rst};
    wire        b_req, b_we, b_io, b_ack, h_req, h_we, h_gnt, h_rv, v_rst, v_run, v_vers, v_push, v_pop;
    wire [31:2] b_addr;
    wire [3:0]  b_be, v_ss;
    wire [31:0] b_wd, b_rd, h_addr, v_din, zicht, eip;
    wire [7:0]  h_be;
    wire [63:0] h_wdata;
    reg  [20:0] v_tel;
    reg         vsync;
    always @(posedge clk) begin
        vsync <= 0;
        if (v_tel != VTIK) v_tel <= v_tel + 21'd1;
        else if (!e_bezig && !(op_v && op == 8'd10)) begin v_tel <= 0; vsync <= 1; end
        if (c_rst) v_tel <= 0;
    end
    pc_klein pc (.clk(clk_pc), .rst_n(pc_rst_n[1]), .halted(), .eip(eip), .b_clk(clk), .b_rst(c_rst), .b_req(b_req), .b_we(b_we), .b_io(b_io), .b_addr(b_addr), .b_be(b_be), .b_wd(b_wd), .b_ack(b_ack), .b_rd(b_rd),
        .t_v(op_v && op == 8'd12), .t_d(arg[7:0]));          // opdracht 12: een toets
    vrt_host host (.clk(clk), .rst(c_rst), .b_req(b_req), .b_we(b_we), .b_io(b_io), .b_addr(b_addr), .b_be(b_be), .b_wd(b_wd), .b_ack(b_ack), .b_rd(b_rd),
        .c_rst(v_rst), .c_run(v_run), .c_vers(v_vers), .fin_push(v_push), .fin_din(v_din), .fin_cnt(fin_cnt), .fout_pop(v_pop), .fout_q0(v_q0), .fout_cnt(fout_cnt), .sysstatus(v_ss),
        .halted(halted), .pe_idle(pe_idle), .fill_idle(fill_idle), .mem_rust(mem_rust), .d_issue(d_issue),
        .zet_v(zet_v), .zet_d(zet_d), .zet_ok(zet_ok), .stap(stap), .stap_open(stap_open), .d_pc(v_pc), .d_insn(v_insn),
        .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q), .stop(1'b0), .stap_b(), .breed(), .hoog(), .fmt(), .beeld_n(), .eigen(),
        .m_req(h_req), .m_we(h_we), .m_addr(h_addr), .m_be(h_be), .m_wdata(h_wdata), .m_gnt(h_gnt), .m_rv(h_rv), .m_rdata(m_rdata), .vsync(vsync), .zicht(zicht));
`else
    wire [31:0] eip = 32'd0;
`ifdef VRTPCI
    // De beeldstraal van vrt_host wacht met wisselen zolang de encoder een beeld leest.
    wire        b_req, b_we, b_io, b_ack, hv_req, hv_we, hv_rv, v_rst, v_run, v_vers, v_push, v_pop, eigen;
    wire [31:2] b_addr;
    wire [3:0]  b_be, v_ss;
    wire [31:0] b_wd, b_rd, hv_addr, v_din, v_zicht;
    wire [7:0]  hv_be;
    wire [63:0] hv_wdata;
    wire [15:0] v_stap;
    wire [10:0] v_breed, v_hoog;
    wire [7:0]  v_n;
    wire        hv_pop, k_pop, k_aan;                        // koppeling: de Vérité geeft zijn uitvoer rechtstreeks aan de Voodoo (voodoo_host.sv)
    assign v_pop = k_aan ? k_pop : hv_pop;
    wire        hv_ack, vd_mijn, vd_ack;                      // de Voodoo zegt welke opdrachten voor hem zijn
    wire [31:0] hv_rd, vd_rd;
    assign b_ack = hv_ack || vd_ack;
    assign b_rd = vd_ack ? vd_rd : hv_rd;
    vrt_host #(.BEELD(VTIK), .RIJ(15)) host (.clk(clk), .rst(c_rst), .b_req(b_req && !vd_mijn), .b_we(b_we), .b_io(b_io), .b_addr(b_addr), .b_be(b_be), .b_wd(b_wd), .b_ack(hv_ack), .b_rd(hv_rd),
        .c_rst(v_rst), .c_run(v_run), .c_vers(v_vers), .fin_push(v_push), .fin_din(v_din), .fin_cnt(fin_cnt), .fout_pop(hv_pop), .fout_q0(v_q0), .fout_cnt(k_aan ? 4'd0 : fout_cnt), .sysstatus(v_ss),
        .halted(halted), .pe_idle(pe_idle), .fill_idle(fill_idle), .mem_rust(mem_rust), .d_issue(d_issue),
        .zet_v(zet_v), .zet_d(zet_d), .zet_ok(zet_ok), .stap(stap), .stap_open(stap_open), .d_pc(v_pc), .d_insn(v_insn),
        .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q), .stop(e_bezig || e_wil),
        .stap_b(v_stap), .breed(v_breed), .hoog(v_hoog), .fmt(), .beeld_n(v_n), .rij_n(rij_n), .eigen(eigen),
        .m_req(hv_req), .m_we(hv_we), .m_addr(hv_addr), .m_be(hv_be), .m_wdata(hv_wdata), .m_gnt(hv_req && gnt && h1), .m_rv(hv_rv), .m_rdata(m_rdata), .vsync(1'b0), .zicht(v_zicht));
    wire [31:0] vd_mb, vd_mw, vd_mn;                         // meten, zie voodoo_host.sv
    wire [15:0] vd_rij;
    wire        vd_req, vd_we, vd_gnt, vd_rv, vd_aan, vd_onrust, vd_gwe;
    wire [5:0]  vd_ga;
    wire [23:0] vd_gd;
    wire [31:0] vd_addr, vd_zicht;
    wire [63:0] vd_wdata;
    wire [15:0] vd_stap;
    wire [10:0] vd_breed, vd_hoog;
    wire [7:0]  vd_be, vd_n;
`ifdef VOODOO
`ifdef VDKLOK                                                // een eigen klok uit de PLL (vijfde uitgang), in Hz; alleen samen met PCKLOK
    localparam integer VDBEELD = (VTIK / 1000) * (`VDKLOK / 1000) / 100;     // klokken per beeld: de straal blijft op 60 beelden per seconde
    wire        vd_clk;
    reg  [2:0]  vd_ok = 0;                                   // in reset tot de PLL vast staat
    always @(posedge clk) vd_ok <= {vd_ok[1:0], pll_ok};
    wire        vd_rst = c_rst || !vd_ok[2];
`else
    localparam integer VDBEELD = VTIK / 2;
    reg         vd_clk = 0;                                  // halve klok, 50 MHz zoals de echte
    always @(posedge clk) vd_clk <= !vd_clk;
    wire        vd_rst = c_rst;
`endif
    voodoo #(.BASIS(32'h0180_0000), .BEELD(VDBEELD)) vdx (.clk(clk), .v_clk(vd_clk), .rst(vd_rst), .b_req(b_req), .b_we(b_we), .b_io(b_io), .b_addr(b_addr), .b_be(b_be), .b_wd(b_wd), .mijn(vd_mijn), .b_ack(vd_ack), .b_rd(vd_rd), .k_v(fout_cnt != 0), .k_d(v_q0), .k_pop(k_pop), .k_aan(k_aan),
        .m_req(vd_req), .m_we(vd_we), .m_addr(vd_addr), .m_be(vd_be), .m_wdata(vd_wdata), .m_gnt(vd_gnt), .m_rv(vd_rv), .m_rdata(m_rdata),
        .zicht(vd_zicht), .stap_b(vd_stap), .breed(vd_breed), .hoog(vd_hoog), .beeld_n(), .aan(vd_aan), .stop(e_bezig || e_wil), .onrust(vd_onrust), .straal_n(vd_n), .m_bezig(vd_mb), .m_wacht(vd_mw), .m_woord(vd_mn), .rij_n(vd_rij), .gam_we(vd_gwe), .gam_a(vd_ga), .gam_d(vd_gd));
`else
    assign k_pop = 1'b0, k_aan = 1'b0;
    assign vd_mijn = 1'b0, vd_ack = 1'b0, vd_rd = 32'd0, vd_req = 1'b0, vd_we = 1'b0, vd_addr = 32'd0, vd_wdata = 64'd0, vd_be = 8'd0;
    assign vd_mb = 32'd0, vd_mw = 32'd0, vd_mn = 32'd0, vd_rij = 16'd0;
    assign vd_zicht = 32'd0, vd_stap = 16'd0, vd_breed = 11'd0, vd_hoog = 11'd0, vd_n = 8'd0, vd_aan = 1'b0, vd_onrust = 1'b0, vd_gwe = 1'b0, vd_ga = 6'd0, vd_gd = 24'd0;
`endif
`else
    wire        v_rst = c_rst, v_run = 1'b1, v_vers = 1'b0, v_push = duw, v_pop = 1'b0;
    wire [31:0] v_din = hoog ? kop[31:0] : kop[63:32];
    wire [3:0]  v_ss = 4'd0;
`endif
`ifdef DOS
    wire        gt_req;                                      // de tekenaar van de VGA
    wire [31:0] gt_addr, gt_zicht;
    wire [63:0] gt_wdata;
    wire [10:0] gt_breed, gt_hoog;
    wire [7:0]  gt_n;
    wire        gt_tekst;
`ifdef VRTPCI
    // eerst de pc, dan de tekenaar
    wire        h_req = hv_req || gt_req, h_we = !hv_req || hv_we;
    wire [31:0] h_addr = hv_req ? hv_addr : gt_addr, zicht = vd_aan ? vd_zicht : eigen ? v_zicht : gt_zicht;
    wire [63:0] h_wdata = hv_req ? hv_wdata : gt_wdata;
    wire [7:0]  h_be = hv_req ? hv_be : 8'hFF, g_n = vd_aan ? vd_n : eigen ? v_n : gt_n;
    wire        gt_eerst = !hv_req, g_tekst = !vd_aan && !eigen && gt_tekst;
    wire [10:0] g_breed = vd_aan ? vd_breed : eigen ? v_breed : gt_breed, g_hoog = vd_aan ? vd_hoog : eigen ? v_hoog : gt_hoog;
    wire [15:0] g_stap = vd_aan ? vd_stap : eigen ? v_stap : 16'd2048;
`else
    wire        vd_req = 1'b0, vd_we = 1'b0, vd_aan = 1'b0, vd_onrust = 1'b0, vd_gwe = 1'b0;
    wire [5:0]  vd_ga = 6'd0;
    wire [23:0] vd_gd = 24'd0;
    wire [31:0] vd_addr = 32'd0;
    wire [63:0] vd_wdata = 64'd0;
    wire [7:0]  vd_be = 8'd0;
    wire        h_req = gt_req, h_we = 1'b1, gt_eerst = 1'b1, g_tekst = gt_tekst, eigen = 1'b0;
    wire [31:0] h_addr = gt_addr, zicht = gt_zicht;
    wire [63:0] h_wdata = gt_wdata;
    wire [7:0]  h_be = 8'hFF, g_n = gt_n;
    wire [10:0] g_breed = gt_breed, g_hoog = gt_hoog;
    wire [15:0] g_stap = 16'd2048;
`endif
`else
    wire        h_req = 1'b0, h_we = 1'b0;
    wire [31:0] h_addr = 32'd0, zicht = 32'd0;
    wire [63:0] h_wdata = 64'd0;
    wire [7:0]  h_be = 8'hFF;
`endif
`endif
`ifdef PC
`define METHOST
`endif
`ifdef VRTPCI
`define METHOST
`endif
`ifndef METHOST
    assign zet_v = 1'b0, zet_d = 32'd0, stap = 1'b0, x_ack = x_req, x_q = 32'd0;
`endif
`ifndef VRTPCI
    assign rij_n = 16'd0;
`endif
`ifndef DOS
    wire        vd_req = 1'b0, vd_we = 1'b0, vd_aan = 1'b0, vd_onrust = 1'b0, vd_gwe = 1'b0;
    wire [5:0]  vd_ga = 6'd0;
    wire [23:0] vd_gd = 24'd0;
    wire [31:0] vd_addr = 32'd0;
    wire [63:0] vd_wdata = 64'd0;
    wire [7:0]  vd_be = 8'd0;
`endif
    reg         vreemd;
    verite_chip #(.RESET_PC(32'h100)) chip (
        .clk(clk), .rst(v_rst), .run(v_run), .kern_rst(v_vers), .flag_wacht(1'b0), .icache_toch(1'b1),
        .stap(stap), .zet_v(zet_v), .zet_d(zet_d), .stap_open(stap_open), .zet_ok(zet_ok), .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q),
        .mem_req(c_req), .mem_we(c_we), .mem_addr(c_addr), .mem_be(c_be), .mem_wdata(c_wdata), .mem_gnt(c_gnt), .mem_rv(c_rv), .mem_rdata(m_rdata),
        .rom_req(rom_req), .rom_addr(), .rom_ack(rom_ack), .rom_data(~64'd0), .vreemd(vreemd), .mem_rust(mem_rust),
        .fin_push(v_push), .fin_din(v_din), .fin_cnt(fin_cnt), .fout_pop({1'b0, v_pop}), .fout_q0(v_q0), .fout_cnt(fout_cnt),
        .sysstatus(v_ss), .clr_signal(1'b0), .halted(halted), .halt_cause(halt_cause), .illegal(illegal),
        .gw_even(), .gw_odd(), .gw_row(), .gw_deven(), .gw_dodd(), .drawctl(), .eng_valid(), .eng_insn(), .eng_beat(), .eng_a0(), .eng_a1(), .eng_b0(), .eng_b1(),
        .fill_idle(fill_idle), .pe_idle(pe_idle), .d_issue(d_issue), .d_pc(v_pc), .d_insn(v_insn));

    // ------------------------------------------------------------ JPEG-encoder: 7 kwantisatie, 8 bron (alles 1 = het beeld dat de pc laat zien), 9 doel, 10 start met {stap, ny, nx}
    reg  [31:0] e_bron, e_doel;
    wire        e_req, e_we, e_gnt, e_rv, e_vol;
    wire [31:0] e_addr, e_lengte;
    wire [63:0] e_wdata;
    always @(posedge clk) if (op_v) begin if (op == 8'd8) e_bron <= {arg[31:3], 3'b0}; if (op == 8'd9) e_doel <= {arg[31:3], 3'b0}; end
    // Is de Voodoo net aan het wisselen, dan begint de encoder iets later; tot dan toe meldt hij zich al wel bezig.
    reg  [31:0] e_argq;
    wire        e_start = e_wil && !(vd_onrust && vd_aan);
    wire [31:0] e_arg = e_uit ? e_argq : arg;
    always @(posedge clk) begin e_uit <= e_wil && !e_start && !rst; if (op_v && op == 8'd10) e_argq <= arg; end
`ifdef DOS
    wire        e_vga = e_arg == 32'd0;
    wire [31:0] e_vorm = e_vga ? {g_stap, 1'b0, g_hoog[10:4] + {6'd0, g_hoog[3:0] != 0}, 1'b0, g_breed[10:4] + {6'd0, g_breed[3:0] != 0}} : e_arg;
    reg  [21:0] e_maat;                                      // maat van het beeld dat de encoder nu heeft
    always @(posedge clk) if (e_start) e_maat <= {g_breed, g_hoog};
`else
    wire        e_vga = 1'b0;
    wire [31:0] e_vorm = e_arg;
    wire [21:0] e_maat = 22'd0;
`endif
    jpeg_enc enc (.clk(clk), .rst(rst), .gam_we(vd_gwe), .gam_a(vd_ga), .gam_d(vd_gd), .gam(vd_aan && (&e_bron[31:3] || e_vga)), .q_we(op_v && op == 8'd7), .q_a({arg[24], arg[22:17]}), .q_d(arg[16:0]), .start(e_start),
        .bron(&e_bron[31:3] || e_vga ? zicht : e_bron), .doel(e_doel), .stap_i(e_vorm[31:16]), .ny_i(e_vorm[15:8]), .nx_i(e_vorm[7:0]), .bezig(e_bezig), .vol(e_vol), .lengte(e_lengte),
        .m_req(e_req), .m_we(e_we), .m_addr(e_addr), .m_wdata(e_wdata), .m_gnt(e_gnt), .m_rv(e_rv), .m_rdata(m_rdata));

    // ------------------------------------------------------------ geheugen: eerst de brug, dan de pc, dan de chip, dan om de beurt de Voodoo en de encoder
    wire        r_v, gnt;
    wire [1:0]  r_wie;
`ifdef DDR4
    wire        j2 = j_req && j_addr[31];
`else
    wire        j2 = 1'b0;
`endif
    wire        j1 = j_req && !j2;
    wire        h1 = h_req && !j1;
    reg         vd_laatst;                                   // de Voodoo was het laatst; dan mag de encoder eerst
    wire        d1 = vd_req && !j1 && !h1 && !c_req && !(e_req && vd_laatst);
    wire [1:0]  wie = j1 ? 2'd1 : h1 || d1 ? 2'd3 : c_req ? 2'd0 : 2'd2;
    wire        a_req = j1 || h1 || c_req || d1 || e_req, a_we = j1 ? j_we : h1 ? h_we : c_req ? c_we : d1 ? vd_we : e_we;
    wire [31:0] a_addr = j1 ? j_addr : h1 ? h_addr : c_req ? c_addr : d1 ? vd_addr : e_addr;
    wire [7:0]  a_be = j1 ? 8'hFF : h1 ? h_be : c_req ? c_be : d1 ? vd_be : 8'hFF;
    wire [63:0] a_wdata = j1 ? j_wdata : h1 ? h_wdata : c_req ? c_wdata : d1 ? vd_wdata : e_wdata;
    assign j_gnt = j2 ? gnt2 : gnt;
    assign c_gnt = gnt && !j1 && !h1;
    assign e_gnt = gnt && !j1 && !h1 && !c_req && !d1;
    always @(posedge clk) if (rst || e_gnt) vd_laatst <= 0; else if (gnt && d1) vd_laatst <= 1;
    assign c_rv = r_v && r_wie == 2'd0;
    assign j_rv = (r_v && r_wie == 2'd1) || rv2;             // de brug heeft hooguit een lezing open
    assign e_rv = r_v && r_wie == 2'd2;
`ifdef PC
    assign h_gnt = gnt && h1;
    assign h_rv = r_v && r_wie == 2'd3;
`endif
`ifdef VRTPCI
    // De tekenaar schrijft alleen. De pc en de Voodoo delen nummer 3; omdat antwoorden op volgorde komen, zegt een rijtje van wie het volgende is.
    // Er staan er nooit meer dan acht in de rij van ddr4_mem en vier in zijn pijplijn achter elkaar open, ruim onder de 32.
`ifdef VOODOO
    reg  [31:0] van_vd;
    reg  [4:0]  vi, vu;
    wire        r3 = r_v && r_wie == 2'd3;
    always @(posedge clk) begin
        if (gnt && wie == 2'd3 && !a_we) begin van_vd[vi] <= d1; vi <= vi + 5'd1; end
        if (r3) vu <= vu + 5'd1;
        if (rst) begin vi <= 0; vu <= 0; end
    end
    assign hv_rv = r3 && !van_vd[vu], vd_rv = r3 && van_vd[vu], vd_gnt = gnt && d1;
`else
    assign hv_rv = r_v && r_wie == 2'd3, vd_rv = 1'b0, vd_gnt = 1'b0;
`endif
`endif
    wire [63:0] ddr_st;

    // ------------------------------------------------------------ DOS-pc op kanaal 2. Zijn laagste byte is bits 7:0, die van de brug bits 63:56; vandaar het omdraaien
    reg  [1:0]  d_stand = 0;                                 // klok van de DOS-pc, opdracht 13 bits 2:1
    reg  [5:0]  d_wissel;
    wire        d_req, d_we, k2_rv;
    wire [1:0]  k2_wie;
    wire [30:0] d_addr;
    wire [7:0]  d_be;
    wire [63:0] d_wd;
    assign rv2 = k2_rv && k2_wie[0];
`ifdef DOS
`ifdef PCKLOK                                                // eigen klok uit een PLL (pc/pc_pll.py); PCHZ hoort daarbij
    // Vier klokken: 1, 20/18, 20/16 en 20/15 keer PCHZ. Quartus toetst alleen de eerste (pc/pc.sdc); de andere zijn op eigen risico.
    wire        clk_pc, pll_ok;
    wire [3:0]  pc_klok;
    pc_pll pcklok (.rst(rst), .refclk(clk), .locked(pll_ok), .outclk_0(pc_klok[0]), .outclk_1(pc_klok[1]), .outclk_2(pc_klok[2]), .outclk_3(pc_klok[3])
`ifdef VDKLOK
        , .outclk_4(vd_clk)
`endif
        );
    klokkies kiesklok (.in(pc_klok), .kies(d_stand), .uit(clk_pc));
    localparam MET_STAND = 1;
`else
    reg         clk_pc = 0;                                  // halve klok
    always @(posedge clk) clk_pc <= !clk_pc;
    wire        pll_ok = 1'b1;
    localparam MET_STAND = 0;
`endif
    reg  [1:0]  pll_q = 0;
    always @(posedge clk) pll_q <= {pll_q[0], pll_ok};
    reg         dos_aan, d_rst;
    reg  [27:0] d_sec;
    reg  [15:0] d_cil;
    reg  [1:0]  pc_rst_n = 0;
    always @(posedge clk) begin
        if (op_v && op == 8'd13) begin dos_aan <= arg[0]; if (!dos_aan && MET_STAND) begin d_stand <= arg[2:1]; d_wissel <= ~6'd0; end end
        else if (d_wissel != 0) d_wissel <= d_wissel - 6'd1;
        if (op_v && op == 8'd14) d_sec <= arg[27:0];         // alleen veranderen als de pc uit staat
        if (op_v && op == 8'd15) d_cil <= arg[15:0];
        if (rst) begin dos_aan <= 0; d_sec <= 0; d_cil <= 0; d_stand <= 0; d_wissel <= 0; end
        d_rst <= rst || !dos_aan || !pll_q[1] || d_wissel != 0;
    end
    always @(posedge clk_pc) pc_rst_n <= {pc_rst_n[0], !d_rst};
    wire [15:0] d_scherm, d_cursor;
    wire [31:0] d_eip, d_log;
    wire [7:0]  d_post, d_ben;
    wire [63:0] d_wdn;
    wire        d_stil;
    genvar      db;
    wire [63:0] d_rdn;
    generate for (db = 0; db < 8; db = db + 1) begin : omdraai
        assign d_be[db] = d_ben[7 - db];
        assign d_wd[8 * db +: 8] = d_wdn[8 * (7 - db) +: 8];
        assign d_rdn[8 * db +: 8] = rdata2[8 * (7 - db) +: 8];
    end endgenerate
`ifdef VOODOO
    localparam MET_PCI = 2, CHIPBITS = 23;
`elsif VRTPCI
    localparam MET_PCI = 1, CHIPBITS = 23;
`else
    localparam MET_PCI = 0, CHIPBITS = 22;
`endif
`ifdef RISCV
    localparam MET_GELUID = 1;                               // het programma vult de ring zelf
    wire        a_clk = 1'b0;
`elsif GELUID
    localparam MET_GELUID = 1;                               // Sound Blaster 16 (pc/geluid.sv); de OPL3 loopt op een kwart van de klok
    reg         a_tel = 0, a_clk = 0;
    always @(posedge clk) begin a_tel <= !a_tel; if (a_tel) a_clk <= !a_clk; end
`else
    localparam MET_GELUID = 0;
    wire        a_clk = 1'b0;
`endif
    wire [31:0] d_gel, d_luid;
`ifdef RISCV
    // Een RISC-V in plaats van de DOS-pc (pc/pc_rv.sv), samen met VRTPCI. Zonder VGA: staat het beeld van de Vérité uit, dan leest de host de tekst op B8000.
    pc_rv rv (.clk(clk_pc), .rst_n(pc_rst_n[1]), .stand(d_stand), .eip(d_eip), .post(d_post), .klaar(d_stil), .scherm(d_scherm), .cursor(d_cursor), .gel_n(d_gel), .gel_luid(d_luid),
        .g_clk(clk), .g_rst(d_rst), .g_req(d_req), .g_we(d_we), .g_addr(d_addr), .g_be(d_ben), .g_wd(d_wdn), .g_gnt(gnt2 && !j2), .g_rv(k2_rv && !k2_wie[0]), .g_rd(d_rdn), .t_v(op_v && op == 8'd12), .t_d(arg[7:0]),
        .b_req(b_req), .bus_we(b_we), .bus_io(b_io), .bus_addr(b_addr), .bus_be(b_be), .bus_wd(b_wd), .b_ack(b_ack), .b_rd(b_rd));
    reg  [23:0] gt_tel;                                      // zes keer per seconde kijken of er nieuwe tekst is
    always @(posedge clk) gt_tel <= gt_tel + 24'd1;
    assign d_log = 32'd0, gt_req = 1'b0, gt_addr = 32'd0, gt_wdata = 64'd0, gt_zicht = 32'd0, gt_breed = 11'd720, gt_hoog = 11'd400, gt_tekst = 1'b1, gt_n = {7'd0, gt_tel[23]};
`else
    pc_dos #(.GELUID(MET_GELUID), .MB(128), .HZ(PCHZ), .HZ1(28'(32'(PCHZ) * 20 / 18)), .HZ2(28'(32'(PCHZ) * 20 / 16)), .HZ3(28'(32'(PCHZ) * 20 / 15)), .PCI(MET_PCI)) dos (.a_clk(a_clk), .gel_n(d_gel), .gel_luid(d_luid), .stand(d_stand), .clk(clk_pc), .rst_n(pc_rst_n[1]), .sectoren(d_sec), .cilinders(d_cil), .halted(d_stil), .eip(d_eip), .post(d_post), .tekst_v(), .tekst(),
        .scherm(d_scherm), .cursor(d_cursor), .log_n(d_log), .g_clk(clk), .g_rst(d_rst), .g_req(d_req), .g_we(d_we), .g_addr(d_addr), .g_be(d_ben), .g_wd(d_wdn),
        .g_gnt(gnt2 && !j2), .g_rv(k2_rv && !k2_wie[0]), .g_rd(d_rdn), .t_v(op_v && op == 8'd12), .t_d(arg[7:0]),
        .vb_stop(e_bezig || e_wil), .vb_gnt(gnt && h1 && gt_eerst), .vb_req(gt_req), .vb_addr(gt_addr), .vb_wd(gt_wdata), .vga_zicht(gt_zicht), .vga_breed(gt_breed), .vga_hoog(gt_hoog), .vga_n(gt_n), .vga_tekst(gt_tekst),
`ifdef VRTPCI
        .b_req(b_req), .bus_we(b_we), .bus_io(b_io), .bus_addr(b_addr), .bus_be(b_be), .bus_wd(b_wd), .b_ack(b_ack), .b_rd(b_rd));
`else
        .b_req(), .bus_we(), .bus_io(), .bus_addr(), .bus_be(), .bus_wd(), .b_ack(1'b0), .b_rd(32'd0));
`endif
`endif
`else
    localparam CHIPBITS = 22;                                // 4 MB
    assign d_req = 1'b0, d_we = 1'b0, d_addr = 31'd0, d_be = 8'd0, d_wd = 64'd0;
`endif
    always @(posedge clk) vreemd <= gnt && a_we && wie != 2'd0 && a_addr[31:CHIPBITS] == 0;     // host of pc schrijft in het geheugen van de chip
`ifdef DDR4
    // Kanaal 1 is het geheugen van de chip. Kanaal 2 is van de host (adressen vanaf 0x80000000) en van de DOS-pc, en houdt de chip niet op.
    reg         emif_rst_n = 0;                              // beide regelaars liggen in een I/O-kolom en moeten een reset delen
    always @(posedge clk) emif_rst_n <= !rst;
    ddr4_kanaal #(.LOGR(9)) k1 (.clk(clk), .rst(rst), .emif_rst_n(emif_rst_n), .m_req(a_req), .m_we(a_we), .m_leeg(wie == 2'd0 && a_addr[31:CHIPBITS] != 0), .m_wie(wie),
        .m_addr(a_addr[30:0]), .m_be(a_be), .m_wdata(a_wdata), .m_gnt(gnt), .m_rv(r_v), .m_rwie(r_wie), .m_rdata(m_rdata), .tel_wis(op_v && op == 8'd11), .stand(ddr_st),
        .clk_ref(clk_y4), .rzq(ddr_rzq), .ck(ddr_ck), .ck_n(ddr_ck_n), .act_n(ddr_act_n), .bg(ddr_bg), .cke(ddr_cke), .cs_n(ddr_cs_n), .odt(ddr_odt), .reset_n(ddr_reset_n), .par(ddr_par),
        .a(ddr_a), .ba(ddr_ba), .alert_n(ddr_alert_n), .dqs(ddr_dqs), .dqs_n(ddr_dqs_n), .dbi_n(ddr_dbi_n), .dq(ddr_dq));
    ddr4_kanaal #(.LOGR(7)) k2 (.clk(clk), .rst(rst), .emif_rst_n(emif_rst_n), .m_req(j2 || d_req), .m_we(j2 ? j_we : d_we), .m_leeg(1'b0), .m_wie(j2 ? 2'd1 : 2'd0),
        .m_addr(j2 ? j_addr[30:0] : d_addr), .m_be(j2 ? 8'hFF : d_be), .m_wdata(j2 ? j_wdata : d_wd), .m_gnt(gnt2), .m_rv(k2_rv), .m_rwie(k2_wie), .m_rdata(rdata2), .tel_wis(op_v && op == 8'd11), .stand(ddr_st2),
        .clk_ref(clk_y3), .rzq(ddr2_rzq), .ck(ddr2_ck), .ck_n(ddr2_ck_n), .act_n(ddr2_act_n), .bg(ddr2_bg), .cke(ddr2_cke), .cs_n(ddr2_cs_n), .odt(ddr2_odt), .reset_n(ddr2_reset_n), .par(ddr2_par),
        .a(ddr2_a), .ba(ddr2_ba), .alert_n(ddr2_alert_n), .dqs(ddr2_dqs), .dqs_n(ddr2_dqs_n), .dbi_n(ddr2_dbi_n), .dq(ddr2_dq));
`else
    reg  [9:0]  wie_s;                                       // het blok-RAM antwoordt altijd na 5 cycli
    always @(posedge clk) wie_s <= {wie_s[7:0], wie};
    assign r_wie = wie_s[9:8];
    assign gnt = 1'b1;
    assign ddr_st = 64'd0;
    assign ddr_st2 = 64'd0;
    assign gnt2 = 1'b0;
    assign k2_rv = 1'b0;
    assign k2_wie = 2'd0;
    assign rdata2 = 64'd0;
    ram_1768 ram (.clk(clk), .rst(rst), .m_req(a_req), .m_we(a_we), .m_addr(a_addr), .m_be(a_be), .m_wdata(a_wdata), .m_rv(r_v), .m_rdata(m_rdata));
`endif

    // ------------------------------------------------------------ status en leds
    // stil = de chip wacht 64 cycli lang op nieuwe opdrachten of staat stil; tijd = cycli van het eerste opdrachtwoord tot stil
    reg  [31:0] cycli, tijd, instr;
    reg  [6:0]  rust_n;
    reg         ooit_fout;
    wire        bezig = d_issue || !mem_rust || !fill_idle || !pe_idle || fin_cnt != 0 || rij_n != 0 || kop_v || haal_v || rp != wp;
    wire        stil = rust_n[6];
    always @(posedge clk) begin
`ifdef VRTPCI
        c_rst <= d_rst;                                      // samen met de pc
`else
        c_rst <= rst || !loopt;
`endif
        if (c_rst) begin cycli <= 0; tijd <= 0; instr <= 0; rust_n <= 0; ooit_fout <= 0; end
        else begin
            cycli <= cycli + 32'd1;
            rust_n <= bezig ? 7'd0 : stil ? rust_n : rust_n + 7'd1;
            if (bezig) tijd <= cycli;
            if (d_issue) instr <= instr + 32'd1;
            if (illegal) ooit_fout <= 1;
        end
        if (op_v && op == 8'd3) loopt <= arg[0];
        if (op_v && op == 8'd6) kies <= arg[3:0];
        case (kies)
            4'd0: status <= 64'h56525431_31373638;           // "VRT1" "1768"
            4'd1: status <= {cycli, tijd};
            4'd2: status <= {instr, 8'd0, halt_cause};
            4'd4: status <= {e_lengte, 8'd0, e_maat, e_vol, e_bezig || e_uit};
            4'd5: status <= ddr_st;                          // {pariteitsfouten, missers, 0, kalibratie mislukt, gelukt}
            4'd6: status <= {zicht, eip};                    // pc: beeld dat te zien is en waar de processor bezig is
            4'd7: status <= ddr_st2;                         // idem, kanaal 2
`ifdef DOS
            4'd8: status <= {d_scherm, d_cursor, d_eip};
            4'd9: status <= {d_log, 16'd0, d_post, 4'd0, d_stand, d_stil, dos_aan};
`ifdef RISCV
            4'd10: status <= {48'h52495343_5600, 16'h0103};      // "RISCV", met geluid, versie 3
`else
            4'd10: status <= {48'h444F5350_4300, 7'd0, MET_GELUID != 0, MET_PCI == 2 ? 8'd4 : MET_PCI == 1 ? 8'd3 : 8'd2};          // "DOSPC", versie
`endif
            4'd15: status <= {d_gel, d_luid};                // geluid: regels van 64 bytes in de ring, en tot waar er beweging in zat
            4'd12: status <= {48'd0, rij_n};
`ifdef VRTPCI
            4'd13: status <= {vd_mb, vd_mw};
            4'd14: status <= {vd_mn, 16'd0, vd_rij};
`endif
            4'd11: status <= {14'd0, vd_aan, vd_aan || eigen, g_n, 7'd0, g_tekst, 5'd0, g_breed, 5'd0, g_hoog};
`endif
            default: status <= {32'd0, 3'd0, wp - rp, 2'd0, fin_cnt, 4'd0, ooit_fout, stil, halted, loopt};
        endcase
        if (rst) begin loopt <= 0; kies <= 0; end
    end
    // Elke led knippert zolang er iets gebeurt, zoals op een netwerkkaart; knip[26] is de hartslag.
    reg  [26:0] knip = 0;
    wire [8:0]  led;
    always @(posedge clk) knip <= knip + 27'd1;
    wire        tik = &knip[LEDTIK-1:0];
    knipper #(.N(7)) l (.clk(clk), .rst(rst), .tik(tik), .led(led[7:1]), .werk({
        e_req,                                               // 7 JPEG-encoder
        !pe_idle,                                            // 6 Pixel Engine
        !fill_idle,                                          // 5 Fill Engine
        d_issue,                                             // 4 RISC-kern voert instructies uit
        duw,                                                 // 3 opdrachten naar de chip
        j_req && !j_we,                                      // 2 gegevens naar de host
        (j_req && j_we) || q_v || los || d_req}));                // 1 gegevens van de host, of de DOS-pc bij zijn geheugen                    // 1 gegevens van de host
    assign led[0] = knip[26];
    assign led[8] = ooit_fout || halted;                     // brandt vast: de chip is gestopt
    assign leds = led;                                       // hoog = aan
endmodule

// Was er werk sinds de vorige tik, dan gaat de led één tik aan en daarna minstens één tik uit.
module knipper #(parameter N = 1) (input wire clk, rst, tik, input wire [N-1:0] werk, output reg [N-1:0] led);
    reg  [N-1:0] gezien;
    always @(posedge clk) begin
        gezien <= (tik ? {N{1'b0}} : gezien) | werk;
        if (tik) led <= gezien & ~led;
        if (rst) begin gezien <= 0; led <= 0; end
    end
endmodule
`default_nettype wire
