// tb_1768rv.sv - het bordontwerp met de RISC-V (macro RISCV), zoals de host het ziet via JTAG. Voor Verilator: pc/bouw_rv.sh.
// +blok=bestand: wat er in het DDR4 moet (tools/rv1768.py), steeds adres, lengte en gegevens; gaat buiten de kabel om in het model, op het eerste stuk na.
// Laat het logboek meelopen, stuurt een toets zodra het programma erom vraagt en stopt als het programma klaar is, of na +ms=.
// +q=, +vuit=: het laatste beeld laten comprimeren (kwantisatiewoorden en uitvoer: maat en stroom). +fuit=: alle woorden die de Vérité binnenkrijgt. +pcm=: het geluid.
`timescale 1ns/1ps
module tb_1768rv;
    reg clk = 0, tck = 0, tms = 1, tdi = 0;
    wire tdo;
    wire [8:0] leds;
    always #5 clk = !clk;
    verite_1768 #(.OPSTART(6), .LEDTIK(4)) bord (.altera_reserved_ntrst(1'b1), .clk_u59(clk), .leds(leds), .altera_reserved_tck(tck), .altera_reserved_tms(tms), .altera_reserved_tdi(tdi), .altera_reserved_tdo(tdo),
        .clk_y4(1'b0), .ddr_rzq(1'b0), .ddr_alert_n(1'b1), .clk_y3(1'b0), .ddr2_rzq(1'b0), .ddr2_alert_n(1'b1));
    reg [1023:0] naam;
    integer i, j, k, f, ff = 0, a, n, m, fout = 0, eind = 400, gelezen = 0, vl, n_f = 0;
    reg [63:0] st, w, x;
    reg [7:0]  b [0:63];
    reg [511:0] g;
    reg bitje;
    reg [31:0] kwant [0:127];
    reg [63:0] stroom [0:32767];
    always @(posedge clk) begin
        if (bord.e_req && bord.e_we && bord.e_gnt) stroom[bord.e_addr[17:3]] <= bord.e_wdata;
        if (ff != 0 && bord.host.fin_push) begin $fwrite(ff, "%u", bord.host.fin_din); n_f <= n_f + 1; end
    end
`ifdef VOODOO
    // +vdin=bestand: alles wat de Voodoo over de bus krijgt, als adres en woord. +spion: elke milliseconde waar hij mee bezig is
    integer fv = 0; reg [1023:0] vnaam; reg spion = 0;
    initial begin if ($value$plusargs("vdin=%s", vnaam)) fv = $fopen(vnaam, "w"); spion = $test$plusargs("spion"); end
    always @(posedge clk) if (fv != 0 && bord.vdx.host.neem && bord.vdx.host.b_we) $fwrite(fv, "%h %h %h\n", {bord.vdx.host.b_addr[23:2], 2'b00}, bord.vdx.host.b_be, bord.vdx.host.b_wd);
    always #1_000_000 if (spion) $display("%0d us: %0d woorden, stand %h, rij %0d", $time / 1000, bord.vdx.host.m_woord, bord.vdx.host.stand, bord.vdx.host.rij_n);
`endif
    // +vrtin=bestand: elke voltooide busactie op het registervenster van de Verite: schrijven of lezen, adres, bytes, woord
    integer fi = 0; reg [1023:0] inaam;
    initial if ($value$plusargs("vrtin=%s", inaam)) fi = $fopen(inaam, "w");
    always @(posedge clk) if (fi != 0 && bord.host.b_req && bord.host.b_ack && !bord.host.b_io && bord.host.b_addr[31:24] == 8'h13) $fwrite(fi, "%s %h %h %h\n", bord.host.b_we ? "w" : "r", {bord.host.b_addr[23:2], 2'b00}, bord.host.b_be, bord.host.b_we ? bord.host.b_wd : bord.host.b_rd);
    // +vpc=bestand: de eerste 6000 instructies van de Verite na het loslaten
    integer fp = 0, pn = 0; reg [1023:0] pnaam;
    initial if ($value$plusargs("vpc=%s", pnaam)) fp = $fopen(pnaam, "w");
    always @(posedge clk) if (fp != 0 && bord.host.c_run && bord.host.d_issue && pn < 6000) begin pn = pn + 1; $fwrite(fp, "%0d %h %h in %0d uit %0d\n", $time / 1000, bord.host.d_pc, bord.host.d_insn, bord.host.fin_cnt, bord.host.fout_cnt); end
    task tik(input p, input q); begin tms = p; tdi = q; #25 bitje = tdo; tck = 1; #25 tck = 0; end endtask
    task ir(input [9:0] v); begin tik(1,0); tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 10; k = k + 1) tik(k == 9, v[k]); tik(1,0); tik(0,0); end endtask
    task dr(input [63:0] v, output [63:0] y); begin tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 64; k = k + 1) begin tik(k == 63, v[k]); y[k] = bitje; end tik(1,0); tik(0,0); end endtask
    task doe(input [7:0] op, input [31:0] arg); begin ir(10'h00E); dr({24'd0, op, arg}, st); for (k = 0; k < 8; k = k + 1) tik(0,0); end endtask
    task lees_st(input [3:0] welk); begin doe(6, welk); dr(64'd0, st); end endtask
    task schrijf(input [31:0] ad, input [63:0] v); begin doe(2, ad); ir(10'h00C); dr(v, x); for (k = 0; k < 20; k = k + 1) tik(0,0); end endtask
    task lees(input [31:0] ad, output [63:0] v); begin doe(1, ad); for (k = 0; k < 30; k = k + 1) tik(0,0); ir(10'h00C); dr(64'd0, v); end endtask
    task meld(input ok, input [8*60-1:0] t); begin $display("%s %0s", ok ? "OK   " : "FOUT ", t); if (!ok) fout = fout + 1; end endtask
    function automatic [575:0] regel(input [511:0] d); integer q; for (q = 0; q < 64; q = q + 1) regel[512 + q] = ^d[8 * q +: 8]; regel[511:0] = d; endfunction
    task toon; begin                                         // nieuwe letters uit het logboek; stuurt een toets als erom gevraagd wordt
        lees(32'h8F200000, w); n = w[31:0];
        while (gelezen < n) begin lees(32'h8F200000 + 32'((4 + gelezen % 65536) & ~7), w); for (j = (4 + gelezen % 65536) % 8; j < 8 && gelezen < n && (gelezen % 65536 != 65535 || j < 8); j = j + 1) begin
            $write("%c", w[8 * j +: 8]); m = {m[23:0], w[8 * j +: 8]}; gelezen = gelezen + 1; if (m == "oets") begin doe(12, 32'h1E); doe(12, 32'h9E); end if (gelezen % 65536 == 0) j = 8; end end
        $fflush;
    end endtask
    initial begin
        #14000; for (i = 0; i < 6; i = i + 1) tik(1,0);
        tik(0,0); lees_st(10); meld(st == 64'h52495343_56000103, "het ontwerp meldt zich als RISC-V");
        st = 0; while (!st[0]) begin #1000 lees_st(7); end
        void'($value$plusargs("ms=%d", eind));
        for (i = 0; i < 4194304; i = i + 1) bord.k2.ddr.mem[i] = 576'd0;
        if (!$value$plusargs("blok=%s", naam)) $finish; f = $fopen(naam, "rb"); k = 0;
        while ($fread(w, f) == 8) for (a = w[63:32]; a < w[63:32] + w[31:0]; a = a + 64) begin
            void'($fread(b, f)); for (j = 0; j < 64; j = j + 1) g[511 - 8 * j -: 8] = b[j]; bord.k2.ddr.mem[a[27:6]] = regel(g); end
        $fclose(f); lees(32'h80000000, w); st = w; g[63:0] = w; bord.k2.ddr.mem[0] = 576'd0; schrijf(32'h80000000, g[63:0]); lees(32'h80000000, w); meld(w == g[63:0] && w[63:32] == 32'h00028067, "de host leest en schrijft het programma");
        if ($value$plusargs("fuit=%s", naam)) ff = $fopen(naam, "wb");
        doe(13, 1); st = 0;
        while (!st[1] && $time < 64'd1_000_000 * eind) begin #1_000_000 toon; lees_st(9); end
        toon; $display("%0d us: klaar %b, uitgangscode %0d, stand %0d, %0d woorden naar de Verite", $time / 1000, st[1], st[15:8], st[3:2], n_f); if (ff != 0) $fclose(ff);
        lees_st(8); $display("begin %0d, cursor %0d, laatst opgehaald %h", st[63:48], st[47:32], st[31:0]);
        if ($value$plusargs("pcm=%s", naam)) begin lees_st(15); $display("geluid: %0d regels, tot en met %0d", st[63:32], st[31:0]); f = $fopen(naam, "wb"); for (i = 0; i < 16'(st[63:32]) * 8 && i < 32768; i = i + 1) begin lees(32'h8FF00000 + 8 * i, w); for (j = 0; j < 8; j = j + 1) $fwrite(f, "%c", w[8 * j +: 8]); end $fclose(f); end
        if ($value$plusargs("vuit=%s", naam)) begin
            void'($value$plusargs("q=%s", naam)); $readmemh(naam, kwant); for (i = 0; i < 128; i = i + 1) doe(7, kwant[i]);
            lees_st(11); $display("beeld %0d van de Verite: %b, %0d x %0d", st[47:40], st[48], st[26:16], st[10:0]);
            doe(9, 32'h01200000); doe(10, 0); st = 1; while (st[0]) lees_st(4);
            vl = st[63:32]; meld(!st[1] && vl > 0, "de encoder comprimeert het beeld");
            void'($value$plusargs("vuit=%s", naam)); f = $fopen(naam, "wb"); $fwrite(f, "%0d %0d %0d\n", 32'(st[23:13]), 32'(st[12:2]), vl); for (i = 0; i < vl; i = i + 1) $fwrite(f, "%c", stroom[i / 8][63 - 8 * (i % 8) -: 8]); $fclose(f);
        end
        lees_st(5); $display("ddr1 %h", st); lees_st(7); $display("ddr2 %h", st); meld(st[63:48] == 0, "geen pariteitsfouten"); $display("%0d fout", fout); $finish;
    end
endmodule
`ifdef PCKLOK
// Model van de PLL uit pc/pc_pll.py: vier klokken, los van elkaar.
module pc_pll (input wire rst, refclk, output reg locked, output reg outclk_0, outclk_1, outclk_2, outclk_3
`ifdef VDKLOK
    , output reg outclk_4 = 0
`endif
    );
    localparam real P = 500.0 / `TB_MHZ;
    initial begin locked = 0; outclk_0 = 0; outclk_1 = 0; outclk_2 = 0; outclk_3 = 0; #2000 locked = 1; end
    always #(P) outclk_0 = !outclk_0;
    always #(P * 0.9) outclk_1 = !outclk_1;
    always #(P * 0.8) outclk_2 = !outclk_2;
    always #(P * 0.7) outclk_3 = !outclk_3;
`ifdef VDKLOK
    always #(500_000_000.0 / `VDKLOK) outclk_4 = !outclk_4;
`endif
endmodule
`endif
