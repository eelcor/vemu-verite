// tb_speel.sv - speelt een busstroom (fifo= van pc/qemu/verite_pci.c) af op vrt_host met de Vérité, zonder processor. Voor Verilator; zie pc/README.md.
// +stroom=bestand: regels "IN poort woord", "UIT 0 woord" en "MEMnm adres waarde" (n bytes, bytevolgorde m)  +start=adres  +uit=bestand: het geheugen na afloop
// +per=n +reken=c +woord=w: bootst de rekentijd van de pc na: w cycli voor elk woord en c cycli na elke n woorden, vanaf regel +vanaf=. +tot=n: hooguit n regels. RIJ: zie vrt_host.sv
// Voor een geheugenactie en aan het eind wacht hij tot de chip klaar is, zodat de uitkomst niet van de snelheid afhangt.
`timescale 1ns/1ps
`default_nettype none
module tb_speel #(parameter integer W = 20, BEELD = 50_000, RIJ = 0) ();
    reg clk = 0, rst = 1, b_req = 0, b_we = 0, b_io = 0;
    reg [31:0] adr = 0, b_wd = 0;
    reg [3:0]  b_be = 0;
    always #5 clk = !clk;
    wire        b_ack, c_rst, c_run, c_vers, fin_push, fout_pop, ch, pi, fi, rust, di, h_req, h_we, c_req, c_we, m_rv, rom_req, ill, eigen;
    wire [31:0] b_rd, fin_din, fq, h_addr, c_addr, fb;
    wire [3:0]  fout_cnt, ss;
    wire [5:0]  fin_cnt;
    wire [15:0] rij_n;
    wire [7:0]  h_be, c_be, beeld;
    wire [63:0] h_wd, c_wd, m_rd;
    reg         rom_ack;
    reg  [2:0]  van;
    wire        zet_v, zet_ok, stap, stap_open, x_req, x_we, x_ack;
    wire [31:0] zet_d, d_pc, d_insn, x_wd, x_q;
    wire [9:3]  x_a;
    vrt_host #(.BEELD(BEELD), .RIJ(RIJ)) host (.clk(clk), .rst(rst), .b_req(b_req), .b_we(b_we), .b_io(b_io), .b_addr(adr[31:2]), .b_be(b_be), .b_wd(b_wd), .b_ack(b_ack), .b_rd(b_rd),
        .c_rst(c_rst), .c_run(c_run), .c_vers(c_vers), .fin_push(fin_push), .fin_din(fin_din), .fin_cnt(fin_cnt), .fout_pop(fout_pop), .fout_q0(fq), .fout_cnt(fout_cnt), .sysstatus(ss),
        .halted(ch), .pe_idle(pi), .fill_idle(fi), .mem_rust(rust), .d_issue(di),
        .zet_v(zet_v), .zet_d(zet_d), .zet_ok(zet_ok), .stap(stap), .stap_open(stap_open), .d_pc(d_pc), .d_insn(d_insn),
        .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q), .stop(1'b0), .stap_b(), .breed(), .hoog(), .fmt(), .beeld_n(beeld), .rij_n(rij_n), .eigen(eigen),
        .m_req(h_req), .m_we(h_we), .m_addr(h_addr), .m_be(h_be), .m_wdata(h_wd), .m_gnt(h_req), .m_rv(m_rv && van[2]), .m_rdata(m_rd), .vsync(1'b0), .zicht(fb));
    verite_chip #(.RESET_PC(32'h100)) chip (.clk(clk), .rst(c_rst), .run(c_run), .kern_rst(c_vers), .flag_wacht(1'b0), .icache_toch(1'b1),
        .stap(stap), .zet_v(zet_v), .zet_d(zet_d), .stap_open(stap_open), .zet_ok(zet_ok), .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q),
        .mem_req(c_req), .mem_we(c_we), .mem_addr(c_addr), .mem_be(c_be), .mem_wdata(c_wd), .mem_gnt(!h_req), .mem_rv(m_rv && !van[2]), .mem_rdata(m_rd),
        .rom_req(rom_req), .rom_addr(), .rom_ack(rom_ack), .rom_data(~64'd0), .vreemd(h_req && h_we), .mem_rust(rust),
        .fin_push(fin_push), .fin_din(fin_din), .fin_cnt(fin_cnt), .fout_pop({1'b0, fout_pop}), .fout_q0(fq), .fout_cnt(fout_cnt), .sysstatus(ss), .clr_signal(1'b0),
        .halted(ch), .illegal(ill), .halt_cause(), .gw_even(), .gw_odd(), .gw_row(), .gw_deven(), .gw_dodd(), .drawctl(), .eng_valid(), .eng_insn(), .eng_beat(),
        .eng_a0(), .eng_a1(), .eng_b0(), .eng_b1(), .fill_idle(fi), .pe_idle(pi), .d_issue(di), .d_pc(d_pc), .d_insn(d_insn));
    vrt_blokram #(.W(W), .LAT(3)) ram (.clk(clk), .rst(rst), .m_req(h_req || c_req), .m_we(h_req ? h_we : c_we), .m_addr(h_req ? h_addr : c_addr), .m_be(h_req ? h_be : c_be),
        .m_wdata(h_req ? h_wd : c_wd), .m_gnt(), .m_rv(m_rv), .m_rdata(m_rd));
    reg  [5:0]  rust_n = 0;
    longint     cyc = 0, wacht_n = 0;
    integer     per = 0, reken = 0, woord = 0, in_n = 0, vanaf = 0, tot = 0;
    longint     cyc_van = 0;
    integer     slecht = 0;
    always @(posedge clk) begin
        rom_ack <= rom_req; van <= {van[1:0], h_req}; cyc <= cyc + 1;
        rust_n <= di || !pi || !fi || !rust || fin_cnt != 0 || rij_n != 0 ? 6'd0 : &rust_n ? rust_n : rust_n + 6'd1;
        if (ill) slecht <= slecht + 1;
    end

    reg [31:0]   b_rd_q, w, a, start = 32'h1000;
    integer      f, k, c, p, n = 0, fout = 0, wachtte, begonnen = 0, nb, volg, volg_nu = -1;
    reg [1023:0] naam;
    reg [63:0]   soort;
    reg [3:0]    be;
    task bus(input we, input io, input [31:0] a, input [3:0] be, input [31:0] d); begin
        b_we = we; b_io = io; adr = a; b_be = be; b_wd = d; b_req = 1;
        @(negedge clk); while (!b_ack) @(negedge clk);
        b_req = 0; @(negedge clk);
    end endtask
    localparam [31:0] IO = 32'hD000, VEN = 32'hE000_0000;
    task pci(input [7:0] r, input [31:0] d); begin bus(1, 1, 32'hCF8, 15, 32'h80004800 | 32'(r)); bus(1, 1, 32'hCFC, 15, d); end endtask
    task doe(input [31:0] insn); begin bus(1, 1, IO + 32'h64, 15, insn); bus(1, 1, IO + 32'h48, 1, 6); b_rd_q = 4; while (b_rd_q[2]) begin bus(0, 1, IO + 32'h48, 1, 0); b_rd_q = b_rd; end end endtask
    task stilte; begin @(negedge clk); wachtte = 0; while (!(&rust_n)) begin @(negedge clk); wachtte = wachtte + 1; if (wachtte > 20_000_000) begin $display("VAST pc %h na %0d regels", d_pc, n); $finish; end end end endtask
    initial begin
        for (k = 0; k < (1 << W); k = k + 1) ram.mem[k] = 0;
        void'($value$plusargs("start=%h", start));
        void'($value$plusargs("per=%d", per)); void'($value$plusargs("reken=%d", reken)); void'($value$plusargs("woord=%d", woord)); void'($value$plusargs("vanaf=%d", vanaf)); void'($value$plusargs("tot=%d", tot));
        if (!$value$plusargs("stroom=%s", naam)) $finish;
        f = $fopen(naam, "r"); #100 @(negedge clk) rst = 0;
        pci(8'h10, VEN); pci(8'h14, IO); pci(8'h18, 32'hE1000000); pci(8'h04, 3);
        bus(1, 1, IO + 32'h70, 4, 32'h00010000); bus(1, 1, IO + 32'h60, 1, 32'h80);
        while ((tot == 0 || n < tot) && $fscanf(f, " %s %h %h", soort, a, w) == 3) begin
            n = n + 1;
            if (soort[39:16] == "MEM") begin
                nb = 32'(soort[15:8]) - 48; volg = 32'(soort[7:0]) - 48;
                if (begonnen != 0) stilte;
                if (volg != volg_nu) begin bus(1, 1, IO + 32'h40, 8, 32'(volg) << 24); volg_nu = volg; end
                be = nb == 4 ? 4'd15 : nb == 2 ? 4'd3 << a[1:0] : 4'd1 << a[1:0];
                bus(1, 0, VEN + a, be, w << (8 * a[1:0]));
            end else begin
                if (begonnen == 0) begin                     // vasthouden, cache leeg en springen, zoals onze ROM
                    begonnen = 1; doe(32'h05252508); doe(0); doe(0); doe(0);
                    for (k = 0; k < 2048; k = k + 32) begin doe(32'h6C000000 | (k >> 2)); doe(0); end
                    doe(32'h02252508); doe(0); doe(0); doe(0); doe(32'h6C000000 | (start >> 2)); doe(0); bus(1, 1, IO + 32'h48, 1, 0);
                end
                if (soort[15:0] == "IN") begin wachtte = 0; while (host.in_vrij < 5) begin @(negedge clk); wacht_n = wacht_n + 1; wachtte = wachtte + 1; if (wachtte > 20_000_000) begin $display("VAST op de FIFO: pc %h insn %h op regel %0d, engines stil %b%b, geheugen in rust %b", d_pc, d_insn, n, pi, fi, rust); $finish; end end if (per != 0 && n > vanaf) begin if (cyc_van == 0) begin cyc_van = cyc; wacht_n = 0; end repeat (woord) @(negedge clk); in_n = in_n + 1; if (in_n % per == 0) repeat (reken) @(negedge clk); end bus(1, 1, IO + 4 * a, 15, w); end
                else begin
                    wachtte = 0; while (fout_cnt == 0 && wachtte < 5_000_000) begin @(negedge clk); wachtte = wachtte + 1; end
                    bus(0, 1, IO, 15, 0); if (b_rd !== w) begin fout = fout + 1; $display("regel %0d: UIT %h, verwacht %h", n, b_rd, w); end
                end
            end
            if (n % 20000 == 0) begin $display("regel %0d na %0d cycli, pc %h, beeld %0d, zicht %h", n, cyc, d_pc, beeld, fb); $fflush; end
        end
        stilte; repeat (4 * BEELD) @(negedge clk);
        if (per != 0) $display("REKENTIJD %0d cycli, waarvan %0d gewacht op de FIFO", cyc - cyc_van, wacht_n);
        $display("KLAAR %0d regels, %0d cycli, %0d fout, %0d onbekende instructies, zicht %h", n, cyc, fout, slecht, fb);
        if ($value$plusargs("uit=%s", naam)) begin f = $fopen(naam, "wb"); for (k = 0; k < (1 << W); k = k + 1) $fwrite(f, "%c%c%c%c%c%c%c%c", ram.mem[k][63:56], ram.mem[k][55:48], ram.mem[k][47:40], ram.mem[k][39:32], ram.mem[k][31:24], ram.mem[k][23:16], ram.mem[k][15:8], ram.mem[k][7:0]); $fclose(f); end
        $finish;
    end
endmodule
`default_nettype wire
