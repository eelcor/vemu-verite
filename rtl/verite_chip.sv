// verite_chip.sv - RISC-kern met caches, FIFO's, Fill Engine, Pixel Engine en driehoeksengine aan één geheugenpoort.
`default_nettype none
module verite_chip #(parameter [31:0] RESET_PC = 32'hFFFFFFF0) (
    input  wire         clk, rst, run,
    input  wire         stap, zet_v,            // StepRISC en StateData, zie risc_core.sv; ongebruikt = 0
    input  wire  [31:0] zet_d,
    output wire         stap_open, zet_ok,
    output wire         x_req, x_we,            // registers buiten de chip: 0xFFE00400-0xFFE007FF. Blijft staan tot x_ack; gegevens komen met x_ack mee
    output wire  [9:3]  x_a,
    output wire  [31:0] x_wd,
    input  wire         x_ack,                  // zonder zulke registers: verbinden met x_req
    input  wire  [31:0] x_q,
    input  wire         kern_rst,               // alleen kern en instructiecache in reset: nog niets ophalen, de FIFO werkt al
    input  wire         flag_wacht,             // 1 = Flag lezen wacht tot de engines stil zijn (voor vergelijken met vemu)
    input  wire         icache_toch,            // 1 = instructiecache aan, ook met ICacheOff = 1. Op de echte kaart zet de driver die vlag via StateData om
    output wire         mem_req, mem_we,        // zie geheugen.sv
    output wire  [31:0] mem_addr,
    output wire  [7:0]  mem_be,
    output wire  [63:0] mem_wdata,
    input  wire         mem_gnt, mem_rv,
    input  wire  [63:0] mem_rdata,
    output wire         rom_req,                // ROM: rom_ack met de gegevens komt later
    output wire  [16:0] rom_addr,
    input  wire         rom_ack,
    input  wire  [63:0] rom_data,
    output wire         mem_rust,               // geen geheugenactie onderweg
    input  wire         vreemd,                 // iemand buiten de chip schrijft in dit geheugen (voor de textuurcache)
    // host
    input  wire         fin_push,
    input  wire  [31:0] fin_din,
    output wire  [5:0]  fin_cnt,
    input  wire  [1:0]  fout_pop,
    output wire  [31:0] fout_q0,
    output wire  [3:0]  fout_cnt,
    input  wire  [3:0]  sysstatus,              // Flag 11:8
    input  wire         clr_signal,
    output wire         halted, illegal,
    output wire  [23:0] halt_cause,
    // wat er naar de engines gaat, om mee te kijken
    output wire         gw_even, gw_odd,
    output wire  [5:0]  gw_row,
    output wire  [31:0] gw_deven, gw_dodd, drawctl,
    output wire         eng_valid,
    output wire  [31:0] eng_insn,
    output wire  [2:0]  eng_beat,
    output wire  [31:0] eng_a0, eng_a1, eng_b0, eng_b1,
    output wire         fill_idle, pe_idle,
    output wire         d_issue,
    output wire  [31:0] d_pc, d_insn
);
    wire k_req, k_we, k_ack, e_req, e_we, e_gnt, e_ack, fe_ready, fe_done, fe_pop, fout_push;
    wire [31:0] k_addr, e_addr, q0, q1, fout_data;
    wire [7:0]  k_be, e_be;
    wire [63:0] k_wdata, e_wdata, k_rdata, rdata;
    wire        imem_req, imem_ack, icache_uit, k_pre, k_ra;
    wire [31:0] imem_addr, imem_data;
    wire [1:0]  k_pop, pick;
    reg         van_p;                                       // laatste aanvraag was van de Pixel Engine
    wire        a_req, a_ack, pe_ready, p_req, p_we, p_gnt, f_req, f_we, f_gnt, mio_klaar, p_veel;
    wire [31:0] p_addr, f_addr, mio_q;
    wire [7:0]  p_be, f_be;
    wire [63:0] p_wdata, f_wdata;
    wire [15:0] pe_cnt;

    // toestand van de Pixel Engine in het geheugenbeeld: 0xFFE00800-0xFFE00FFF [S] tabel 10
    // lezen wacht tot de Pixel Engine stil is; schrijven gaat in zijn wachtrij [A]
    wire        buiten = k_addr[31:10] == 22'h3FF801;    // beeldregisters en andere, buiten deze module
    wire        k_mio = k_req && (k_addr[31:11] == 21'h1FFC01 || buiten);
    reg         mio_open, mio_we, mio_ack, mio_x;
    reg  [1:0]  mio_w;                                       // zo lang kan een opdracht van ervoor nog onderweg zijn naar de wachtrij
    reg  [7:0]  mio_n;
    reg  [31:0] mio_d, mio_r;
    assign x_req = mio_open && mio_x, x_we = mio_we, x_a = mio_n[6:0], x_wd = mio_d;
    assign a_req = k_req && !k_mio;
    assign k_ack = a_ack || mio_ack;
    always @(posedge clk) begin
        mio_ack <= 0;
        if (rst) mio_open <= 0;
        else if (k_mio) begin mio_open <= 1; mio_x <= buiten; mio_w <= 2'd2; mio_we <= k_we; mio_n <= k_addr[10:3]; mio_d <= k_addr[2] ? k_wdata[31:0] : k_wdata[63:32]; end
        else if (mio_open && mio_x) begin if (x_ack) begin mio_open <= 0; mio_ack <= 1; mio_r <= x_q; end end
        else if (mio_open && !mio_we && mio_w != 0) mio_w <= mio_w - 2'd1;
        else if (mio_open && (mio_we ? mio_klaar : pe_idle)) begin mio_open <= 0; mio_ack <= 1; mio_r <= mio_q; end
    end

    risc_core #(.RESET_PC(RESET_PC)) kern (
        .clk(clk), .rst(rst || kern_rst), .run(run), .stap(stap), .stap_open(stap_open), .zet_v(zet_v), .zet_d(zet_d), .zet_ok(zet_ok), .flag_wacht(flag_wacht),
        .imem_req(imem_req), .imem_addr(imem_addr), .imem_ack(imem_ack), .imem_data(imem_data),
        .icache_uit(icache_uit), .dmem_pre(k_pre), .dmem_ra(k_ra),
        .dmem_req(k_req), .dmem_we(k_we), .dmem_addr(k_addr), .dmem_be(k_be), .dmem_wdata(k_wdata), .dmem_ack(k_ack), .dmem_rdata(mio_ack ? {2{mio_r}} : k_rdata),
        .fin_q0(q0), .fin_q1(q1), .fin_cnt(fin_cnt), .fin_pop(k_pop), .fout_cnt(fout_cnt), .fout_push(fout_push), .fout_data(fout_data),
        .gw_even(gw_even), .gw_odd(gw_odd), .gw_row(gw_row), .gw_deven(gw_deven), .gw_dodd(gw_dodd), .drawctl(drawctl),
        .eng_valid(eng_valid), .eng_insn(eng_insn), .eng_beat(eng_beat), .eng_a0(eng_a0), .eng_a1(eng_a1), .eng_b0(eng_b0), .eng_b1(eng_b1),
        .eng_ready(fe_ready && pe_ready), .fill_idle(fill_idle), .pe_idle(pe_idle), .eng_cnt(pe_cnt), .eng_fifo_done(fe_done),
        .flag_ext({14'b0, pick, 4'b0, sysstatus, 8'b0}), .clr_signal(clr_signal), .halted(halted), .halt_cause(halt_cause), .illegal(illegal),
        .d_issue(d_issue), .d_pc(d_pc), .d_insn(d_insn));

    fill_engine fill (
        .clk(clk), .rst(rst), .gw_even(gw_even), .gw_odd(gw_odd), .gw_row(gw_row), .gw_deven(gw_deven), .gw_dodd(gw_dodd),
        .eng_valid(eng_valid), .eng_op(eng_insn[31:24]), .eng_addr(eng_a0), .eng_len(eng_a1),
        .ready(fe_ready), .idle(fill_idle), .fifo_done(fe_done), .fin_q0(q0), .fin_leeg(fin_cnt == 0), .fin_pop(fe_pop),
        .m_req(f_req), .m_we(f_we), .m_addr(f_addr), .m_be(f_be), .m_wdata(f_wdata), .m_gnt(f_gnt), .m_ack(e_ack && !van_p), .m_rdata(rdata));

    pixel_engine pixel (
        .clk(clk), .rst(rst), .eng_valid(eng_valid), .eng_insn(eng_insn), .eng_beat(eng_beat),
        .eng_a0(eng_a0), .eng_a1(eng_a1), .eng_b0(eng_b0), .eng_b1(eng_b1), .ready(pe_ready), .idle(pe_idle), .cnt(pe_cnt), .pick(pick),
        .mio_we(mio_open && !mio_x && mio_we), .mio_n(mio_n), .mio_d(mio_d), .mio_klaar(mio_klaar), .mio_q(mio_q), .drawctl(drawctl),
        .gw_even(gw_even), .gw_odd(gw_odd), .gw_row(gw_row), .gw_deven(gw_deven), .gw_dodd(gw_dodd),
        .m_req(p_req), .m_veel(p_veel), .m_we(p_we), .m_addr(p_addr), .m_be(p_be), .m_wdata(p_wdata), .m_gnt(p_gnt), .m_ack(e_ack && van_p), .m_rdata(rdata),
        .sn_alles(vreemd), .sn_k(a_req && k_we), .sn_ka(k_addr[31:3]), .sn_e(e_gnt && e_we), .sn_ea(e_addr[31:3]));

    // de engines werken om de beurt; alleen spr IPat kan tijdens een vulling lezen
    always @(posedge clk) if (e_gnt) van_p <= p_req;
    assign e_req = p_req || f_req;
    assign {e_we, e_addr, e_be, e_wdata} = p_req ? {p_we, p_addr, p_be, p_wdata} : {f_we, f_addr, f_be, f_wdata};
    assign p_gnt = e_gnt && p_req;
    assign f_gnt = e_gnt && !p_req;

    // ------------------------------------------------------------ caches en geheugen
    wire        l_req, l_gnt, l_rv, h_req, h_gnt, h_rv, s_req, s_gnt, i_req, i_gnt, i_rv, i_rust, d_rust, v_rust;
    wire [31:0] l_addr, h_addr, s_addr, i_addr;
    wire [7:0]  s_be;
    wire [63:0] s_wdata;
    assign mem_rust = i_rust && d_rust && v_rust && !mio_open;
    reg         uit_q;                                       // omzetten van ICacheOff maakt de cache leeg, ook met icache_toch
    always @(posedge clk) uit_q <= !rst && !kern_rst && icache_uit;
    vrt_icache icache (
        .clk(clk), .rst(rst || kern_rst), .uit(icache_uit && !icache_toch || icache_uit != uit_q), .req(imem_req), .addr(imem_addr), .ack(imem_ack), .data(imem_data),
        .m_req(i_req), .m_addr(i_addr), .m_gnt(i_gnt), .m_rv(i_rv), .m_rdata(rdata), .rust(i_rust));
    vrt_dcache dcache (
        .clk(clk), .rst(rst), .k_req(a_req), .k_we(k_we), .k_pre(k_pre), .k_ra(k_ra), .k_addr(k_addr), .k_be(k_be), .k_wdata(k_wdata),
        .k_ack(a_ack), .k_rdata(k_rdata), .l_req(l_req), .l_addr(l_addr), .l_gnt(l_gnt), .l_rv(l_rv), .h_req(h_req), .h_addr(h_addr), .h_gnt(h_gnt),
        .h_rv(h_rv), .m_rdata(rdata), .s_req(s_req), .s_addr(s_addr), .s_be(s_be), .s_wdata(s_wdata), .s_gnt(s_gnt),
        .e_schr(e_gnt && e_we), .e_blok(e_addr[31:4]), .rust(d_rust));
    vrt_verdeler verdeler (
        .clk(clk), .rst(rst), .l_req(l_req), .s_req(s_req), .i_req(i_req), .h_req(h_req), .l_addr(l_addr), .s_addr(s_addr), .i_addr(i_addr), .h_addr(h_addr),
        .s_be(s_be), .s_wdata(s_wdata), .l_gnt(l_gnt), .s_gnt(s_gnt), .i_gnt(i_gnt), .h_gnt(h_gnt), .l_rv(l_rv), .i_rv(i_rv), .h_rv(h_rv), .rdata(rdata),
        .e_req(e_req), .e_veel(p_req && p_veel), .e_we(e_we), .e_addr(e_addr), .e_be(e_be), .e_wdata(e_wdata), .e_gnt(e_gnt), .e_ack(e_ack),
        .m_req(mem_req), .m_we(mem_we), .m_addr(mem_addr), .m_be(mem_be), .m_wdata(mem_wdata), .m_gnt(mem_gnt), .m_rv(mem_rv), .m_rdata(mem_rdata),
        .rom_req(rom_req), .rom_addr(rom_addr), .rom_ack(rom_ack), .rom_data(rom_data), .rust(v_rust));

    vrt_fifo #(.LOG(5)) u_fin (.clk(clk), .rst(rst), .push(fin_push), .din(fin_din), .pop(fe_pop ? 2'd1 : k_pop), .q0(q0), .q1(q1), .cnt(fin_cnt));
    vrt_fifo #(.LOG(3)) u_fout (.clk(clk), .rst(rst), .push(fout_push), .din(fout_data), .pop(fout_pop), .q0(fout_q0), .q1(), .cnt(fout_cnt));
endmodule
`default_nettype wire
