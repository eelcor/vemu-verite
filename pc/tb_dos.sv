// tb_dos.sv - de DOS-pc van pc_dos.sv met een geheugenmodel, voor Verilator. De schijf staat achter het werkgeheugen (-GMB=16, 32, 64 of 128).
// +bios=, +vga=, +schijf=: bestanden  +max=cycli  +stop: ophouden bij KLAAR op poort 402  +scherm=bestand: het tekstscherm, elke 500.000 cycli
// +herhaal=cycli: steeds de toets A  +codes=bestand (hex, set 1): bij de prompt van DOS typen, elke 50.000 cycli een code; stopt bij de prompt daarna
// +uit=bestand: de schijf na afloop  +rom=bestand: ROM op C8000
// VRT = 1: met de Vérité als PCI-kaart en 8 MB kaartgeheugen. +vbeeld=bestand: zijn beeld na afloop en elke 500.000 cycli; +vuur=bestand: FIFO-woorden erbij
// GELUID = 1: met de geluidskaart van pc/geluid.sv. +geluid=bestand: wat er te horen is, 44100 paren van 16 bits per seconde
// +slaap maakt het opstarten sneller als er kaarten bij zitten (zie wek).
// VDX = 1: met een Voodoo ernaast (zSST) en 8 MB voor hem. +dmem=bestand: dat geheugen na afloop
// Regels met "TOETS" zijn van de testbank, de rest komt van de BIOS of het testprogramma.
`timescale 1ns/1ps
`default_nettype none
module tb_dos #(parameter [27:0] HZ = 28'd10_000_000, parameter integer SCHIJF_MB = 32, MB = 16, parameter SNEL = 0, parameter VRT = 0, parameter VDX = 0, parameter integer BEELD = 1_666_667, parameter integer RIJ = 15, GELUID = 0) ();
    localparam [30:0] VAN = 31'(MB * 1048576);
    reg          clk = 0, g_clk = 0, rst_n = 0, g_rst = 1;
    always #10 clk = !clk;                                   // 50 MHz
    reg wek = 0, wakker = 0; initial wakker = !$test$plusargs("slaap");     // +slaap: tot een programma een kaart aanspreekt, loopt alles op de klok van de pc en staat de Voodoo stil (veel sneller opstarten)
    generate if (SNEL) always @* g_clk = clk; else always begin if (wakker) #5.1 g_clk = !g_clk; else begin @(clk) g_clk = clk; if (wek && !clk) wakker = 1; end end endgenerate     // geheugen: bewust geen veelvoud, of (SNEL) dezelfde klok
    wire         halted, tekst_v, g_req, g_we, g_gnt;
    wire [31:0]  eip;
    wire [7:0]   post, tekst, g_be;
    wire [15:0]  scherm, cursor;
    wire [31:0]  vuil;                                      // geschreven sectoren volgens het logboek
    wire [30:0]  g_addr;
    wire [63:0]  g_wd;
    reg          t_v = 0;
    reg  [7:0]   t_d = 0;
    wire         vb_req;
    wire [31:0]  vb_addr, vga_zicht;
    wire [63:0]  vb_wd;
    wire [10:0]  vga_breed, vga_hoog;
    reg  [63:0]  kader [0:262143];                           // twee VGA-beelden
    always @(posedge g_clk) if (vb_req) kader[vb_addr[20:3]] <= vb_wd;
    localparam integer SEC = SCHIJF_MB * 2048;
    reg          a_clk = 0; generate if (GELUID != 0) always #(10.0 * HZ / 25.0e6) a_clk = !a_clk; endgenerate     // klok van de OPL3: 25 MHz als clk op HZ loopt, zodat de tijden kloppen
    wire [31:0]  gel_n, gel_luid;
    pc_dos #(.GELUID(GELUID), .RING(VAN + 31'(SCHIJF_MB * 1048576 + 524288)), .PCI(VDX ? 2 : VRT), .MB(MB), .HZ(HZ), .SCHIJF(VAN), .LOGBOEK(VAN + 31'(SCHIJF_MB * 1048576))) pc (.a_clk(a_clk), .gel_n(gel_n), .gel_luid(gel_luid), .stand(2'd0), .clk(clk), .rst_n(rst_n), .sectoren(28'(SEC)), .cilinders(16'(SEC / 1008)), .halted(halted), .eip(eip), .post(post),
        .tekst_v(tekst_v), .tekst(tekst), .scherm(scherm), .cursor(cursor), .log_n(vuil), .g_clk(g_clk), .g_rst(g_rst),
        .g_req(g_req), .g_we(g_we), .g_addr(g_addr), .g_be(g_be), .g_wd(g_wd), .g_gnt(g_gnt), .g_rv(rv[L-1]), .g_rd(rd), .t_v(t_v), .t_d(t_d),
        .vb_stop(1'b0), .vb_gnt(1'b1), .vb_req(vb_req), .vb_addr(vb_addr), .vb_wd(vb_wd), .vga_zicht(vga_zicht), .vga_breed(vga_breed), .vga_hoog(vga_hoog), .vga_n(), .vga_tekst(),
        .b_req(b_req), .bus_we(b_we), .bus_io(b_io), .bus_addr(b_addr), .bus_be(b_be), .bus_wd(b_wd), .b_ack(b_ack), .b_rd(b_rd));

    reg          schrijf_nu = 0, stopt = 0;
    // geluid (GELUID = 1, +geluid=bestand): elke regel zodra de teller hem meldt, zoals hij dan in het geheugen staat
    integer      gf = 0, gi; reg [1023:0] gn; reg [31:0] gzien = 0, ga;
    initial if ($value$plusargs("geluid=%s", gn)) gf = $fopen(gn, "wb");
    always @(posedge g_clk) if (gzien != gel_n) begin
        ga = 32'(VAN) + SCHIJF_MB * 1048576 + 524288 + 64 * (gzien % 4096); gzien <= gzien + 1;
        if (gf != 0) for (gi = 0; gi < 64; gi = gi + 1) $fwrite(gf, "%c", mem[ga + gi]);
    end
    wire         b_req, b_we, b_io, b_ack;
    wire [31:2]  b_addr;
    wire [3:0]   b_be;
    wire [31:0]  b_wd, b_rd;
    // ------------------------------------------------------------ Voodoo, op dezelfde bus als de Vérité: d_mijn zegt van wie een opdracht is
    wire         d_mijn, d_ack, v_ack;
    wire [31:0]  d_rd, v_rd;
    assign b_ack = d_ack || v_ack;
    assign b_rd = d_ack ? d_rd : v_rd;
    wire         k_v, k_pop, k_aan;                          // koppeling: uitvoer van de Vérité rechtstreeks naar de Voodoo
    wire [31:0]  k_d;
`ifdef VOODOO2
    localparam integer DAB = 24;                             // 16 MB: ook texturen voor de tweede eenheid
`else
    localparam integer DAB = 23;
`endif
    generate if (VDX != 0) begin : vdx
        localparam integer LD = 20;
        reg          d_clk = 0; always begin wait (wakker || g_rst); #9.3 d_clk = !d_clk; end  // 54 MHz, los van de rest
        reg  [63:0]  mem [0:(1 << DAB - 3) - 1], q [0:LD-1];
        reg  [LD-1:0] rv = 0;
        wire         m_req, m_we, aan;
        wire [31:0]  m_addr, zicht;
        wire [7:0]   m_be, beeld_n;
        wire [63:0]  m_wd;
        wire [15:0]  stap;
        wire [10:0]  breed, hoog;
        voodoo #(.BEELD(200_000)) kaart (.clk(g_clk), .v_clk(d_clk), .rst(g_rst), .b_req(b_req), .b_we(b_we), .b_io(b_io), .b_addr(b_addr), .b_be(b_be), .b_wd(b_wd), .mijn(d_mijn), .b_ack(d_ack), .b_rd(d_rd), .k_v(k_v), .k_d(k_d), .k_pop(k_pop), .k_aan(k_aan),
            .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_be(m_be), .m_wdata(m_wd), .m_gnt(1'b1), .m_rv(rv[LD-1]), .m_rdata(q[LD-1]), .zicht(zicht), .stap_b(stap), .breed(breed), .hoog(hoog), .beeld_n(beeld_n), .aan(aan), .stop(1'b0), .onrust(), .straal_n());
        integer i, j; reg [1023:0] dn;
        initial for (j = 0; j < 1 << DAB - 3; j = j + 1) mem[j] = 64'hF81F_F81F_F81F_F81F;
        initial #1 if ($value$plusargs("dmemin=%s", dn)) $readmemh(dn, mem);              // zijn geheugen vooraf vullen, bijvoorbeeld met texturen
        always @(posedge g_clk) begin
            rv <= {rv[LD-2:0], m_req && !m_we}; q[0] <= mem[m_addr[DAB-1:3]];
            for (i = 1; i < LD; i = i + 1) q[i] <= q[i-1];
            if (m_req && m_we) for (i = 0; i < 8; i = i + 1) if (m_be[i]) mem[m_addr[DAB-1:3]][8*i +: 8] <= m_wd[8*i +: 8];
        end
        always @(posedge schrijf_nu) if (stopt && $value$plusargs("dmem=%s", dn)) begin
            $writememh(dn, mem); $display("TOETS Voodoo zicht %0h stap %0d breed %0d hoog %0d wissels %0d aan %0d", zicht, stap, breed, hoog, beeld_n, aan);
        end
    end else begin : leeg assign d_mijn = 0; assign d_ack = 0; assign d_rd = 0; assign k_pop = 0; assign k_aan = 0; end endgenerate

    always @(posedge g_clk) if (b_req && b_we && !b_io && b_addr[31:28] >= 4'hC) wek <= 1;    // het eerste woord naar het venster van een kaart

    // ------------------------------------------------------------ Vérité
    wire         eigen;
    wire [3:0]   v_fmt;
    wire [31:0]  v_zicht, v_pc;
    wire [15:0]  v_stap;
    wire [10:0]  v_breed, v_hoog;
    wire [7:0]   v_n;
    longint      v_ins = 0;
    localparam integer W = 20;                               // 8 MB
    generate if (VRT) begin : vrt
        wire        c_rst, c_run, c_vers, fin_push, fout_pop, ch, pi, fi, rust, di, h_req, h_we, c_req, c_we, m_rv, rom_req;
        wire [31:0] fin_din, fq, h_addr, c_addr;
        wire [3:0]  fout_cnt, ss;
        wire [5:0]  fin_cnt;
        wire [7:0]  h_be, c_be;
        wire [63:0] h_wd, c_wd, m_rd;
        reg         rom_ack;
        reg  [2:0]  van;
        wire        zet_v, zet_ok, stap, stap_open, x_req, x_we, x_ack;
        wire [31:0] zet_d, d_pc, d_insn, x_wd, x_q;
        wire [9:3]  x_a;
        assign v_pc = d_pc;
        assign k_v = fout_cnt != 0; assign k_d = fq;
        vrt_host #(.BEELD(BEELD), .RIJ(RIJ)) host (.clk(g_clk), .rst(g_rst), .b_req(b_req && !d_mijn), .b_we(b_we), .b_io(b_io), .b_addr(b_addr), .b_be(b_be), .b_wd(b_wd), .b_ack(v_ack), .b_rd(v_rd),
            .c_rst(c_rst), .c_run(c_run), .c_vers(c_vers), .fin_push(fin_push), .fin_din(fin_din), .fin_cnt(fin_cnt), .fout_pop(fout_pop), .fout_q0(fq), .fout_cnt(k_aan ? 4'd0 : fout_cnt), .sysstatus(ss),
            .halted(ch), .pe_idle(pi), .fill_idle(fi), .mem_rust(rust), .d_issue(di),
            .zet_v(zet_v), .zet_d(zet_d), .zet_ok(zet_ok), .stap(stap), .stap_open(stap_open), .d_pc(d_pc), .d_insn(d_insn),
            .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q), .stop(1'b0), .stap_b(v_stap), .breed(v_breed), .hoog(v_hoog), .fmt(v_fmt), .beeld_n(v_n), .eigen(eigen),
            .m_req(h_req), .m_we(h_we), .m_addr(h_addr), .m_be(h_be), .m_wdata(h_wd), .m_gnt(h_req), .m_rv(m_rv && van[2]), .m_rdata(m_rd), .vsync(1'b0), .zicht(v_zicht));
        verite_chip #(.RESET_PC(32'h100)) chip (.clk(g_clk), .rst(c_rst), .run(c_run), .kern_rst(c_vers), .flag_wacht(1'b0), .icache_toch(1'b1),
            .stap(stap), .zet_v(zet_v), .zet_d(zet_d), .stap_open(stap_open), .zet_ok(zet_ok), .x_req(x_req), .x_we(x_we), .x_a(x_a), .x_wd(x_wd), .x_ack(x_ack), .x_q(x_q),
            .mem_req(c_req), .mem_we(c_we), .mem_addr(c_addr), .mem_be(c_be), .mem_wdata(c_wd), .mem_gnt(!h_req), .mem_rv(m_rv && !van[2]), .mem_rdata(m_rd),
            .rom_req(rom_req), .rom_addr(), .rom_ack(rom_ack), .rom_data(~64'd0), .vreemd(h_req && h_we), .mem_rust(rust),
            .fin_push(fin_push), .fin_din(fin_din), .fin_cnt(fin_cnt), .fout_pop({1'b0, k_aan ? k_pop : fout_pop}), .fout_q0(fq), .fout_cnt(fout_cnt), .sysstatus(ss), .clr_signal(1'b0),
            .halted(ch), .illegal(), .halt_cause(), .gw_even(), .gw_odd(), .gw_row(), .gw_deven(), .gw_dodd(), .drawctl(), .eng_valid(), .eng_insn(), .eng_beat(),
            .eng_a0(), .eng_a1(), .eng_b0(), .eng_b1(), .fill_idle(fi), .pe_idle(pi), .d_issue(di), .d_pc(d_pc), .d_insn(d_insn));
        vrt_blokram #(.W(W), .LAT(3)) ram (.clk(g_clk), .rst(g_rst), .m_req(h_req || c_req), .m_we(h_req ? h_we : c_we), .m_addr(h_req ? h_addr : c_addr), .m_be(h_req ? h_be : c_be),
            .m_wdata(h_req ? h_wd : c_wd), .m_gnt(), .m_rv(m_rv), .m_rdata(m_rd));
        integer lf = 0, vr, vc; reg [1023:0] vn; reg [31:0] va;
        initial if ($value$plusargs("vuur=%s", vn)) lf = $fopen(vn, "w");
        always @(posedge g_clk) begin
            rom_ack <= rom_req; van <= {van[1:0], h_req}; if (di) v_ins <= v_ins + 1;
            if (lf != 0 && fin_push) $fwrite(lf, "%h\n", fin_din);
        end
        // zijn beeld: breedte, hoogte, formaat en stap, dan de rijen zoals ze in het geheugen staan
        task schrijf; if ($value$plusargs("vbeeld=%s", vn)) begin
            vr = $fopen(vn, "wb"); $fwrite(vr, "%0d %0d %0d %0d %0d %0d\n", v_breed, v_hoog, v_fmt, v_stap, v_zicht, v_n);
            for (va = 0; va < 32'(v_stap) * 32'(v_hoog) && va < 32'd4000000; va = va + 1) begin vc = 32'((v_zicht + va) & 32'h7FFFFF); $fwrite(vr, "%c", ram.mem[vc[22:3]][63 - 8 * vc[2:0] -: 8]); end
            $fclose(vr);
        end endtask
        always @(posedge schrijf_nu) schrijf;
    end else begin : geen assign k_v = 0; assign k_d = 0; assign v_ack = b_req && !d_mijn; assign v_rd = ~32'd0; assign eigen = 0; end endgenerate

    // ------------------------------------------------------------ geheugen: 20 klokken wachttijd zoals het DDR4 van de kaart, en af en toe geen plaats
    reg  [7:0]   mem [0:(MB + 1 + SCHIJF_MB) * 1048576 - 1];
    localparam integer L = SNEL ? 4 : 20;
    reg  [L-1:0] rv = 0;
    reg  [63:0]  rij_d [0:31], rd;
    reg  [4:0]   in_i = 0, uit_i = 0;
    reg  [15:0]  lfsr = 16'hACE1;
    assign g_gnt = lfsr[1:0] != 0;
    integer k, buiten = 0;
    wire [31:0]  g_a = 32'(g_addr);
    wire         g_in = g_a < (MB + 1 + SCHIJF_MB) * 1048576;
    always @(posedge g_clk) begin
        lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
        rv <= g_rst ? 0 : {rv[L-2:0], g_req && g_gnt && !g_we};
        if (rv[L-2]) begin rd <= rij_d[uit_i]; uit_i <= uit_i + 5'd1; end
        if (g_req && g_gnt) begin
            if (!g_in) buiten = buiten + 1;
            if (g_we) begin for (k = 0; k < 8; k = k + 1) if (g_in && g_be[k]) mem[g_a + k] = g_wd[8 * k +: 8]; end
            else begin rij_d[in_i] <= g_in ? {mem[g_a + 7], mem[g_a + 6], mem[g_a + 5], mem[g_a + 4], mem[g_a + 3], mem[g_a + 2], mem[g_a + 1], mem[g_a]} : 64'd0; in_i <= in_i + 5'd1; end
        end
    end

    reg  [1023:0] naam;
    integer      f, r, c, herhaal = 0, i_c = 0, n_c = 0;
    longint      n = 0, max = 64'd20_000_000, typ = 0, eind = 0;
    reg  [7:0]   codes [0:511];
    reg  [39:0]  rij = 0;
    reg          stop;
    function automatic [7:0] teken(input [7:0] x); teken = x >= 32 && x < 127 ? x : 8'h20; endfunction
    // de regel met de cursor begint met C:\> en de cursor staat er vlak achter
    function automatic prompt(input integer x); integer b; b = 32'hB8000 + 2 * (32'(cursor) - 32'(cursor) % 80);
        prompt = mem[b] == "C" && mem[b + 2] == ":" && mem[b + 4] == 8'h5C && mem[b + 6] == ">" && 32'(cursor) % 80 == 4; endfunction
    // +beeld=bestand: het laatste VGA-beeld als RGB565, met breedte en hoogte ervoor
    task schrijf_beeld; if ($value$plusargs("beeld=%s", naam)) begin
        f = $fopen(naam, "wb"); $fwrite(f, "%0d %0d\n", vga_breed, vga_hoog);
        for (r = 0; r < 32'(vga_hoog); r = r + 1) for (c = 0; c < 32'(vga_breed); c = c + 1) $fwrite(f, "%c%c", kader[{vga_zicht[20], 9'(r), 8'(c >> 2)}][63 - 16 * (c & 3) -: 8], kader[{vga_zicht[20], 9'(r), 8'(c >> 2)}][55 - 16 * (c & 3) -: 8]);
        $fclose(f);
    end endtask
    task schrijf_scherm; schrijf_beeld; schrijf_nu = 1; #1 schrijf_nu = 0; if ($value$plusargs("scherm=%s", naam)) begin
        f = $fopen(naam, "w");
        for (r = 0; r < 25; r = r + 1) begin for (c = 0; c < 80; c = c + 1) $fwrite(f, "%c", teken(mem[32'hB8000 + 2 * (scherm + r * 80 + c)])); $fwrite(f, "\n"); end
        $fclose(f);
    end endtask
    initial begin
        void'($value$plusargs("max=%d", max)); void'($value$plusargs("herhaal=%d", herhaal)); stop = $test$plusargs("stop");
        if ($value$plusargs("codes=%s", naam)) begin f = $fopen(naam, "r"); while (n_c < 512 && $fscanf(f, "%h", codes[n_c]) == 1) n_c = n_c + 1; $fclose(f); end
        if ($value$plusargs("bios=%s", naam)) begin f = $fopen(naam, "rb"); r = $fread(mem, f, 32'hF0000, 65536); $fclose(f); end
        if ($value$plusargs("vga=%s", naam)) begin f = $fopen(naam, "rb"); r = $fread(mem, f, 32'hC0000, 65536); $fclose(f); end
        if ($value$plusargs("rom=%s", naam)) begin f = $fopen(naam, "rb"); r = $fread(mem, f, 32'hC8000, 32768); $fclose(f); end
        if ($value$plusargs("schijf=%s", naam)) begin f = $fopen(naam, "rb"); r = $fread(mem, f, 32'(VAN)); $display("TOETS schijf van %0d bytes", r); $fclose(f); end
        #300 g_rst = 0; #300 rst_n = 1;
    end
    // toetsen in de klok van het geheugen, een puls per code
    reg  tik = 0, tik1 = 0, tik2 = 0; reg [7:0] tik_d = 0;
    always @(posedge g_clk) begin tik1 <= tik; tik2 <= tik1; t_v <= tik1 != tik2; t_d <= tik_d; end
    always @(posedge clk) begin
        n <= n + 1;
        if (tekst_v) begin $write("%c", tekst == 13 ? 8'h20 : tekst); rij <= {rij[31:0], tekst}; end
        if (herhaal != 0 && n % 64'(herhaal) == 0) begin tik <= !tik; tik_d <= n % (2 * 64'(herhaal)) == 0 ? 8'h1E : 8'h9E; end
        if (typ != 0 && i_c < n_c && (n - typ) % 50000 == 0) begin tik <= !tik; tik_d <= codes[i_c]; i_c = i_c + 1; eind <= n + 64'd3_000_000; end
        if (n % 500000 == 0) begin
            schrijf_scherm;
            if (prompt(0) && typ == 0) begin typ <= n; $display("TOETS prompt op cyclus %0d", n); end if ($test$plusargs("stand")) begin $display("TOETS cyclus %0d eip %h post %h vuil %0d chip %h na %0d, beeld %0d eigen %b", n, eip, post, vuil, v_pc, v_ins, v_n, eigen); $fflush; end
        end
        if ((stop && rij == "KLAAR") || n > max || (eind != 0 && i_c == n_c && n > eind && n % 500000 == 1 && prompt(0))) begin
            $display("\nTOETS %s na %0d cycli, eip %h, post %h, %0d sectoren geschreven, %0d keer buiten het geheugen", n > max ? "TIJD OM" : "gestopt", n, eip, post, vuil, buiten);
            for (r = 0; r < 8 && r < vuil; r = r + 1) $display("TOETS logboek: sector %0d", {mem[32'(VAN) + SCHIJF_MB * 1048576 + 8 * r + 2], mem[32'(VAN) + SCHIJF_MB * 1048576 + 8 * r + 1], mem[32'(VAN) + SCHIJF_MB * 1048576 + 8 * r]});
            stopt = 1; schrijf_scherm;
            if ($value$plusargs("uit=%s", naam)) begin f = $fopen(naam, "wb"); for (r = 32'(VAN); r < 32'(VAN) + SEC * 512; r = r + 1) $fwrite(f, "%c", mem[r]); $fclose(f); end
            $finish;
        end
    end
endmodule
`default_nettype wire
