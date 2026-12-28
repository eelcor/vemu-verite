// tb_pc.sv - z86, vrt_host en de Vérité samen, voor Verilator. Stopt als de processor stilstaat.
// +bus=bestand: alles wat de processor op de bus schrijft  +mem=bestand: het geheugen van de kaart na afloop (64-bits woorden)  +max=cycli
`timescale 1ns/1ps
module tb_pc;
    reg clk = 0, cclk = 0, rst = 1;
    always #5 clk = !clk;                                    // Vérité 100 MHz
    always #5.7 cclk = !cclk;                                // z86, bewust geen veelvoud
    wire        halted, b_req, b_we, b_io, b_ack, c_rst, c_run, c_vers, fin_push, fout_pop, ch, ill, pi, fi, rust, di, h_req, h_we, c_req, c_we, m_rv;
    wire [31:0] eip, b_wd, b_rd, fin_din, fq, h_addr, c_addr, fb;
    wire [31:2] b_addr;
    wire [3:0]  b_be, fout_cnt, ss;
    wire [5:0]  fin_cnt;
    wire [7:0]  h_be, c_be;
    wire [63:0] h_wd, c_wd, m_rd;
    wire        rom_req;
    reg         rom_ack;
    reg  [2:0]  van;
    integer fbus, k, beelden = 0;
    longint n = 0, max, vorig = 0;
    integer wis = 0, vroeg = 0; reg wacht = 0;                // na het wissen van VertIntr moet de processor een beeldwissel afwachten
    pc_klein pc (.clk(cclk), .rst_n(!rst), .halted(halted), .eip(eip), .b_clk(clk), .b_rst(rst), .b_req(b_req), .b_we(b_we), .b_io(b_io), .b_addr(b_addr), .b_be(b_be), .b_wd(b_wd), .b_ack(b_ack), .b_rd(b_rd), .t_v(t_v), .t_d(t_d));
    wire        zet_v, zet_ok, stap, stap_open, x_req, x_we, x_ack;
    wire [31:0] zet_d, d_pc, d_insn, x_wd, x_q;
    wire [9:3]  x_a;
    vrt_host host (.clk(clk), .rst(rst), .b_req(b_req), .b_we(b_we), .b_io(b_io), .b_addr(b_addr), .b_be(b_be), .b_wd(b_wd), .b_ack(b_ack), .b_rd(b_rd),
        .c_rst(c_rst), .c_run(c_run), .c_vers(c_vers), .fin_push(fin_push), .fin_din(fin_din), .fin_cnt(fin_cnt), .fout_pop(fout_pop), .fout_q0(fq), .fout_cnt(fout_cnt), .sysstatus(ss),
        .halted(ch), .pe_idle(pi), .fill_idle(fi), .mem_rust(rust), .d_issue(di),
        .zet_v(zet_v), .zet_d(zet_d), .zet_ok(zet_ok), .stap(stap), .stap_open(stap_open), .d_pc(d_pc), .d_insn(d_insn),
        .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q), .stop(1'b0), .stap_b(), .breed(), .hoog(), .fmt(), .beeld_n(), .eigen(),
        .m_req(h_req), .m_we(h_we), .m_addr(h_addr), .m_be(h_be), .m_wdata(h_wd), .m_gnt(h_req), .m_rv(m_rv && van[2]), .m_rdata(m_rd), .vsync(n[11:0] == 0), .zicht(fb));
    verite_chip #(.RESET_PC(32'h100)) chip (.clk(clk), .rst(c_rst), .run(c_run), .kern_rst(c_vers), .flag_wacht(1'b0), .icache_toch(1'b1), .stap(stap), .zet_v(zet_v), .zet_d(zet_d), .stap_open(stap_open), .zet_ok(zet_ok), .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q),
        .mem_req(c_req), .mem_we(c_we), .mem_addr(c_addr), .mem_be(c_be), .mem_wdata(c_wd), .mem_gnt(!h_req), .mem_rv(m_rv && !van[2]), .mem_rdata(m_rd),
        .rom_req(rom_req), .rom_addr(), .rom_ack(rom_ack), .rom_data(~64'd0), .vreemd(h_req && h_we), .mem_rust(rust),
        .fin_push(fin_push), .fin_din(fin_din), .fin_cnt(fin_cnt), .fout_pop({1'b0, fout_pop}), .fout_q0(fq), .fout_cnt(fout_cnt), .sysstatus(ss), .clr_signal(1'b0),
        .halted(ch), .illegal(ill), .halt_cause(), .gw_even(), .gw_odd(), .gw_row(), .gw_deven(), .gw_dodd(), .drawctl(), .eng_valid(), .eng_insn(), .eng_beat(),
        .eng_a0(), .eng_a1(), .eng_b0(), .eng_b1(), .fill_idle(fi), .pe_idle(pi), .d_issue(di), .d_pc(d_pc), .d_insn(d_insn));
    vrt_blokram #(.W(19), .LAT(3)) ram (.clk(clk), .rst(rst), .m_req(h_req || c_req), .m_we(h_req ? h_we : c_we), .m_addr(h_req ? h_addr : c_addr), .m_be(h_req ? h_be : c_be),
        .m_wdata(h_req ? h_wd : c_wd), .m_gnt(), .m_rv(m_rv), .m_rdata(m_rd));
    always @(posedge clk) begin rom_ack <= rom_req; van <= {van[1:0], h_req}; end

    // +toetsen: S in, rechts in en uit, omhoog in; dezelfde als pc_demo.TOETSEN
    reg         t_v = 0; reg [7:0] t_d = 0;
    wire [55:0] codes = 56'h1F_E0_4D_E0_CD_E0_48;
    always @(posedge clk) if ($test$plusargs("toetsen")) begin t_v <= n >= 1000 && n < 1007; if (n >= 1000 && n < 1007) t_d <= codes[8 * (1006 - n) +: 8]; end

    reg [1023:0] naam;
    initial begin
        if (!$value$plusargs("max=%d", max)) max = 5000000;
        fbus = $value$plusargs("bus=%s", naam) ? $fopen(naam, "w") : 0;
        #200 rst = 0;
    end
    always @(posedge clk) begin
        n <= n + 1;
        if (b_ack && b_we && fbus != 0) $fwrite(fbus, "%s %h %h %h\n", b_io ? "I" : "M", {b_addr, 2'b00}, b_be, b_wd);
        if (b_ack && b_we && !b_io && b_addr == 30'h38408025) begin $display("beeld %0d klaar na %0d cycli (+%0d), adres %h", beelden, n, n - vorig, b_wd); beelden = beelden + 1; vorig <= n; end
        if (n[11:0] == 0) wacht <= 0;
        if (b_ack && b_we && !b_io) begin
            if (b_addr == 30'h38408011) begin wacht <= 1; wis = wis + 1; end else if (wacht) begin vroeg = vroeg + 1; wacht <= 0; end
        end
        if (ill && !rst && !c_rst) begin $display("ongeldige instructie in de Verite"); $finish; end
        if (halted || n > max) begin
            $display("%s na %0d cycli, eip %h", halted ? "processor stil" : "TE LANG", n, eip);
            $display("gewacht op beeldwissel: %0d keer, te vroeg verder: %0d", wis, vroeg);
            if ($value$plusargs("mem=%s", naam)) $writememh(naam, ram.mem, 0, 'h29FFF);
            if (fbus != 0) $fclose(fbus);
            $finish;
        end
    end
endmodule
