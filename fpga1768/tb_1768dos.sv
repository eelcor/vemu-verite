// tb_1768dos.sv - het bordontwerp met de DOS-pc (macro DOS), zoals de host het ziet via JTAG. Voor Verilator: pc/bouw.sh Z86 UIT dos Z86_PC.
// Zet het testprogramma (+rom=bestand, 64 KB) via de kabel op F0000, zet de pc aan, stuurt toetsen, leest de meldingen van B9000 en daarna het logboek en de schijf.
// Met +schijf=bestand (32 MB), +rom=BIOS, +vga=video-BIOS en +codes=toetsen: DOS starten. Die gaan buiten de kabel om in het model; bij de prompt typt hij de codes.
// Met de macro VOODOO en +voodoo: +rom is dan pc/voodoo_demo.asm. Wacht tot de Voodoo het beeld overneemt en laat dat comprimeren; +vuit krijgt het beeld zoals
// de Voodoo het schreef en de stroom. Tijdens het comprimeren mag hij niet wisselen. tests/voodoo_test.py --bord vergelijkt beide met het rekenmodel.
// Met de macro GELUID en +geluid=bestand: +rom is dan pc/geluid.asm; leest het geluid zoals de host uit de ring en schrijft het weg voor tests/geluid_test.py.
`timescale 1ns/1ps
module tb_1768dos;
`ifdef VOODOO
    localparam [63:0] VERSIE = 64'h444F5350_43000004; localparam DELEN = 13;
`elsif VRTPCI
    localparam [63:0] VERSIE = 64'h444F5350_43000003; localparam DELEN = 13;
`else
    localparam [63:0] VERSIE = 64'h444F5350_43000002; localparam DELEN = 11;
`endif
`ifdef GELUID
    localparam [63:0] GEL = 64'h100;
`else
    localparam [63:0] GEL = 64'h0;
`endif
    reg clk = 0, tck = 0, tms = 1, tdi = 0;
    wire tdo;
    wire [8:0] leds;
    always #5 clk = !clk;
`ifdef VOODOO
    localparam VTIK = 100_000;                               // 1000 beelden per seconde: zo vallen er veel wissels tijdens het comprimeren
`else
    localparam VTIK = 1_666_666;
`endif
    verite_1768 #(.OPSTART(6), .LEDTIK(4), .VTIK(VTIK), .PCHZ(28'd10_000_000)) bord (.altera_reserved_ntrst(1'b1), .clk_u59(clk), .leds(leds), .altera_reserved_tck(tck), .altera_reserved_tms(tms), .altera_reserved_tdi(tdi), .altera_reserved_tdo(tdo),
        .clk_y4(1'b0), .ddr_rzq(1'b0), .ddr_alert_n(1'b1), .clk_y3(1'b0), .ddr2_rzq(1'b0), .ddr2_alert_n(1'b1));
    reg [1023:0] naam;
    reg [7:0]  rom [0:65535];
    reg [7:0]  tekst [0:1023];
    integer i, j, k, f, ronde = 0, goed = 0, slecht = 0, fout = 0;
    reg [63:0] st, w, x;
    reg bitje, klaar = 0;
    task tik(input a, input b); begin tms = a; tdi = b; #25 bitje = tdo; tck = 1; #25 tck = 0; end endtask
    task ir(input [9:0] v); begin tik(1,0); tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 10; k = k + 1) tik(k == 9, v[k]); tik(1,0); tik(0,0); end endtask
    task dr(input [63:0] v, output [63:0] y); begin tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 64; k = k + 1) begin tik(k == 63, v[k]); y[k] = bitje; end tik(1,0); tik(0,0); end endtask
    task doe(input [7:0] op, input [31:0] arg); begin ir(10'h00E); dr({24'd0, op, arg}, st); for (k = 0; k < 8; k = k + 1) tik(0,0); end endtask
    task lees_st(input [3:0] welk); begin doe(6, welk); dr(64'd0, st); end endtask
    // eerste byte op de draad = laagste adres = bits 7:0
    task schrijf(input [31:0] a, input [63:0] v); begin doe(2, a); ir(10'h00C); dr(v, x); for (k = 0; k < 20; k = k + 1) tik(0,0); end endtask
    task lees(input [31:0] a, output [63:0] v); begin doe(1, a); for (k = 0; k < 30; k = k + 1) tik(0,0); ir(10'h00C); dr(64'd0, v); end endtask
    task meld(input ok, input [8*60-1:0] t); begin $display("%s %0s", ok ? "OK   " : "FOUT ", t); if (!ok) fout = fout + 1; end endtask
    // ------------------------------------------------------------ DOS
    reg [7:0]  sch [0:33554431];
    reg [7:0]  scherm [0:3999];
    reg [7:0]  codes [0:255];
    integer    n_c = 0, r, c, beurt = 0;
    reg        prompt = 0;
    function automatic [575:0] regel(input [511:0] d); integer q; for (q = 0; q < 64; q = q + 1) regel[512 + q] = ^d[8 * q +: 8]; regel[511:0] = d; endfunction
    task zet(input [21:0] lijn, input [511:0] d); bord.k2.ddr.mem[lijn] = regel(d); endtask
    reg [511:0] g;
    task toon; begin
        lees_st(8); w = st;
        for (i = 0; i < 4000; i = i + 8) begin lees(32'h800B8000 + 2 * w[61:48] + i, x); for (j = 0; j < 8; j = j + 1) scherm[i + j] = x[8 * j +: 8]; end
        r = (32'(w[47:32]) - 32'(w[61:48])) / 80; c = r * 160;
        prompt = r < 25 && scherm[c] == "C" && scherm[c + 2] == ":" && scherm[c + 6] == ">" && (32'(w[47:32]) - 32'(w[61:48])) % 80 == 4;
    end endtask
    task dos; begin
        for (i = 0; i < 1048576; i = i + 64) begin           // 640 KB en hoger: BIOS'en met FF ertussen, scherm leeg, de rest nul
            for (j = 0; j < 64; j = j + 1) g[511 - 8 * j -: 8] = i >= 32'hF0000 ? rom[i - 32'hF0000 + j] : i >= 32'hC0000 && i < 32'hC8000 ? sch[i - 32'hC0000 + j] : i >= 32'hC8000 ? 8'hFF : 8'h00;
            zet(22'(i / 64), g);
        end
        void'($value$plusargs("schijf=%s", naam)); f = $fopen(naam, "rb"); void'($fread(sch, f)); $fclose(f);
        for (i = 0; i < 33554432; i = i + 64) begin for (j = 0; j < 64; j = j + 1) g[511 - 8 * j -: 8] = sch[i + j]; zet(22'h200000 + 22'(i / 64), g); end
        void'($value$plusargs("codes=%s", naam)); f = $fopen(naam, "r"); while ($fscanf(f, "%h", codes[n_c]) == 1) n_c = n_c + 1; $fclose(f);
        doe(14, 65536); doe(15, 65); doe(13, 1);
        for (beurt = 0; beurt < 2; beurt = beurt + 1) begin
            prompt = 0;
            forever begin
                #60_000_000 toon; $display("stand na %0d us: eip %h", $time / 1000, w[31:0]); $fflush;
                if (prompt) begin for (r = 0; r < 25; r = r + 1) begin for (c = 0; c < 80; c = c + 1) $write("%c", scherm[160 * r + 2 * c] < 32 ? 8'd32 : scherm[160 * r + 2 * c]); $write("\n"); end break; end
                if ($time > 64'd2_500_000_000) begin $display("GEEN PROMPT"); $finish; break; end
            end
            if (beurt == 0) for (r = 0; r < n_c; r = r + 1) begin doe(12, {24'd0, codes[r]}); #1_000_000; end
        end
        lees_st(9); $display("%0d sectoren geschreven", st[63:32]);
        for (r = 0; r < st[63:32] && r < 8; r = r + 1) begin lees(32'h8FF80000 + 8 * r, w); $display("  sector %0d", w); end
        lees_st(7); $display("ddr2 %h", st);
    end endtask

    // ------------------------------------------------------------ VGA: meekijken wat de tekenaar en de encoder naar kanaal 1 schrijven
    // Met +q=bestand (128 kwantisatiewoorden) en +vuit=bestand: het laatste beeld laten comprimeren zoals de host dat doet. Uitvoer: maat van het beeld, het
    // beeld zoals de VGA het tekende (RGB565) en de stroom. tests/dos_beeld.py vergelijkt ze.
    reg [63:0] kader [0:262143];
    reg [63:0] stroom [0:32767];
    reg [31:0] kwant [0:127];
    reg        vrt_nu = 0;                                   // het beeld van de Vérité: regels van 256 bytes, naar +vuit met .vrt erachter
    reg [63:0] vkader [0:2047];
    always @(posedge clk) begin
        if (bord.gt_req && bord.gt_eerst && bord.gnt && bord.h1) kader[bord.h_addr[20:3]] <= bord.h_wdata;
`ifdef VRTPCI
        if (bord.hv_req && bord.gnt && bord.h1 && bord.hv_we && bord.hv_addr[31:14] == 18'h8) for (int q = 0; q < 8; q++) if (bord.hv_be[q]) vkader[bord.hv_addr[13:3]][8 * q +: 8] <= bord.hv_wdata[8 * q +: 8];
`endif
        if (bord.e_req && bord.e_we && bord.e_gnt) stroom[bord.e_addr[17:3]] <= bord.e_wdata;
    end
    integer vb, vh, vl;
`ifdef VOODOO
    reg [63:0] dkader [0:1048575];                           // de 8 MB van de Voodoo vanaf 24 MB
    integer    n_wissel = 0, n_uitstel = 0, n_alle = 0, n_plek = 0;   // wissels tijdens het lezen, keren dat de encoder moest wachten, alle wissels, begonnen met het verkeerde beeld
    reg        jaag = 0;                                     // zet voor elke terugslag een wissel klaar, alsof een programma heel snel tekent
    always @(posedge bord.vd_clk) if (jaag && bord.vdx.chip.video_control.swaps_pending == 0) begin bord.vdx.chip.video_control.swap_fifo[bord.vdx.chip.video_control.swap_head] <= 9'd1; bord.vdx.chip.video_control.swaps_pending <= 1; end
    reg        dk = 0, eb = 0;
    always @(posedge clk) begin
        if (bord.vd_req && bord.vd_gnt && bord.vd_we && bord.vd_addr[31:23] == 9'h003) for (int q = 0; q < 8; q++) if (bord.vd_be[q]) dkader[bord.vd_addr[22:3]][8 * q +: 8] <= bord.vd_wdata[8 * q +: 8];
        dk <= bord.vdx.kader[0]; eb <= bord.e_bezig; if (eb && bord.e_bezig && dk != bord.vdx.kader[0]) n_wissel <= n_wissel + 1;
        if (dk != bord.vdx.kader[0]) n_alle <= n_alle + 1; if (bord.e_start && bord.zicht != (bord.vdx.kader[0] ? 32'h0189_6000 : 32'h0180_0000)) n_plek <= n_plek + 1;
        if (bord.e_wil && !bord.e_start && !bord.e_uit) n_uitstel <= n_uitstel + 1;
    end
    task voodoo; begin
        lees_st(11); meld(!st[49] && !st[48], "voor het programma: het beeld is van de VGA");
        doe(14, 8064); doe(15, 8); doe(13, 1);
        for (i = 0; i < 400; i = i + 1) begin #100000 lees_st(6); if (st[63:32] == 32'h0189_6000) i = 400; end
        lees_st(11); meld(st[49] && st[48] && !st[32] && st[26:16] == 640 && st[10:0] == 480, "status 11: beeld van de Voodoo, 640 x 480");
        lees_st(6); meld(st[63:32] == 32'h0189_6000, "status 6: het tweede beeld, na de wissel");
        void'($value$plusargs("q=%s", naam)); $readmemh(naam, kwant); for (i = 0; i < 128; i = i + 1) doe(7, kwant[i]);
        doe(9, 32'h01200000); jaag = 1;
        for (r = 0; r < 4; r = r + 1) begin                  // drie keer terwijl hij steeds wil wisselen, en dan het laatste beeld in rust
            if (r == 3) begin jaag = 0; #2_100_000 if (bord.zicht != 32'h0189_6000) begin @(posedge bord.vd_clk) jaag = 1; @(posedge bord.vd_clk); @(posedge bord.vd_clk) jaag = 0; #1_100_000; end end
            doe(10, 0); st = 1; while (st[0]) lees_st(4);
            vl = st[63:32]; meld(!st[1] && vl > 0 && 32'(st[23:13]) == 640 && 32'(st[12:2]) == 480, r == 3 ? "de encoder comprimeert het beeld van de Voodoo" : "comprimeren terwijl de Voodoo wil wisselen");
        end
        x = 0; for (i = 0; i < 8; i = i + 1) begin lees(32'h01200000 + 8 * i, g[63:0]); for (j = 0; j < 8; j = j + 1) if (g[8 * j +: 8] !== stroom[i][63 - 8 * j -: 8]) x = x + 1; end
        meld(x == 0, "de host leest het begin van de stroom");
        void'($value$plusargs("vuit=%s", naam)); f = $fopen(naam, "wb"); $fwrite(f, "%0d %0d %0d\n", 640, 480, vl);
        for (i = 0; i < 640 * 480 * 2; i = i + 1) $fwrite(f, "%c", dkader[20'h12C00 + 20'(i / 8)][63 - 8 * (i % 8) -: 8]);
        for (i = 0; i < vl; i = i + 1) $fwrite(f, "%c", stroom[i / 8][63 - 8 * (i % 8) -: 8]); $fclose(f);
        // de host stuurt de Voodoo weer weg: dan is de VGA terug
        bord.vdx.chip.video_control.fbi_init0 = 0; #2000 lees_st(11); meld(!st[49] && !st[48], "Voodoo uit: het beeld is weer van de VGA");
        lees_st(5); $display("wissels %0d, tijdens het lezen %0d, verkeerd begonnen %0d, uitgesteld %0d, ddr1 %h", n_alle, n_wissel, n_plek, n_uitstel, st);
        meld(n_wissel == 0 && n_plek == 0 && n_alle > 3, "geen wissel tijdens het lezen, steeds het goede beeld");
        $display("%0d fout", fout); $fflush;
    end endtask
`endif
    integer gl_van = 0, gl_uit, gl_luid, gl_k;
    task geluid; begin
        schrijf(32'h800B9000, 0); doe(14, 8064); doe(15, 8); doe(13, 1); void'($value$plusargs("geluid=%s", naam)); f = $fopen(naam, "wb");
        while (!klaar && $time < 64'd390_000_000) begin
            #1_000_000 lees_st(15); gl_uit = st[63:32]; gl_luid = st[31:0];
            for (gl_k = gl_van; gl_k < gl_uit; gl_k = gl_k + 1) for (i = 0; i < 64; i = i + 8) begin lees(32'h8FF00000 + 64 * (gl_k % 4096) + i, w); for (j = 0; j < 8; j = j + 1) $fwrite(f, "%c", w[8 * j +: 8]); end
            gl_van = gl_uit;
            for (i = 0; i < 512; i = i + 8) begin lees(32'h800B9000 + i, w); for (j = 0; j < 8; j = j + 1) tekst[i + j] = w[8 * j +: 8]; end
            for (i = 0; i < 507; i = i + 1) if ({tekst[i], tekst[i+1], tekst[i+2], tekst[i+3], tekst[i+4]} == "KLAAR") klaar = 1;
        end
        for (i = 0; i < 512 && tekst[i] != 0; i = i + 1) if (tekst[i] != 13) $write("%c", tekst[i]);
        $fclose(f); $display("%0d regels, geluid tot en met %0d", gl_uit, gl_luid); meld(klaar && gl_luid <= gl_uit && gl_luid > 400, "testprogramma van het geluid is klaar"); lees_st(7); $display("ddr2 %h", st); $display("%0d fout", fout);
    end endtask
    task vga_beeld; if ($value$plusargs("vuit=%s", naam)) begin
        void'($value$plusargs("q=%s", naam)); $readmemh(naam, kwant); for (i = 0; i < 128; i = i + 1) doe(7, kwant[i]);
        doe(9, 32'h01200000); doe(10, 0); st = 1; while (st[0]) lees_st(4);
        vl = st[63:32]; vb = 32'(st[23:13]); vh = 32'(st[12:2]); w = bord.zicht; meld(!st[1] && vl > 0 && vb > 0 && vh > 0, "de encoder comprimeert het beeld van de VGA");
        x = 0; for (i = 0; i < 8; i = i + 1) begin lees(32'h01200000 + 8 * i, g[63:0]); for (j = 0; j < 8; j = j + 1) if (g[8 * j +: 8] !== stroom[i][63 - 8 * j -: 8]) x = x + 1; end
        meld(x == 0, "de host leest het begin van de stroom uit kanaal 1");
        lees_st(11); $display("VGA: beeld %0d, tekst %b, %0d x %0d, stroom %0d bytes", st[47:40], st[32], st[26:16], st[10:0], vl); meld(vb == 32'(st[26:16]) && vh == 32'(st[10:0]), "de maat klopt met status 11");
        void'($value$plusargs("vuit=%s", naam)); if (vrt_nu) naam = {naam[991:0], ".vrt"}; f = $fopen(naam, "wb"); $fwrite(f, "%0d %0d %0d\n", vb, vh, vl);
        if (vrt_nu) for (r = 0; r < vh * vb * 2; r = r + 1) $fwrite(f, "%c", vkader[r / 8][63 - 8 * (r % 8) -: 8]); else
        for (r = 0; r < vh; r = r + 1) for (c = 0; c < vb; c = c + 1) $fwrite(f, "%c%c", kader[{w[20], 9'(r), 8'(c >> 2)}][63 - 16 * (c & 3) -: 8], kader[{w[20], 9'(r), 8'(c >> 2)}][55 - 16 * (c & 3) -: 8]);
        for (i = 0; i < vl; i = i + 1) $fwrite(f, "%c", stroom[i / 8][63 - 8 * (i % 8) -: 8]);
        $fclose(f);
    end endtask

    initial begin
        void'($value$plusargs("rom=%s", naam)); f = $fopen(naam, "rb"); void'($fread(rom, f)); $fclose(f);
        #14000;
        for (i = 0; i < 6; i = i + 1) tik(1,0);
        tik(0,0); lees_st(10); meld(st == (VERSIE | GEL), "het ontwerp meldt zich als DOS-pc");
        st = 0; while (!st[0]) begin #1000 lees_st(7); end
        if ($value$plusargs("vga=%s", naam)) begin f = $fopen(naam, "rb"); void'($fread(sch, f)); $fclose(f); dos; $finish; end
        for (i = 0; i < 65536; i = i + 8) begin
            for (j = 0; j < 8; j = j + 1) w[8 * j +: 8] = rom[i + j];
            if (w != 0) schrijf(32'h800F0000 + i, w);
        end
        lees(32'h800FFFF0, w); meld(w[39:0] == 40'hF0_00_00_00_EA || w[7:0] == 8'hEA || w[7:0] == 8'hE9, "het programma staat in het geheugen van de pc");
`ifdef VOODOO
        if ($test$plusargs("voodoo")) begin voodoo; $finish; end
`endif
        if ($test$plusargs("geluid")) begin geluid; $finish; end
        schrijf(32'h800B9000, 0);
        doe(14, 8064); doe(15, 8); doe(13, 1);
        while (!klaar && ronde < 400) begin
            doe(12, ronde[0] ? 32'h9E : 32'h1E); #200000 lees(32'h800B9000 + 32'(0), w); ronde = ronde + 1;
            lees_st(9); if (st[63:32] >= 2 || ronde % 20 == 0) begin       // schijf beschreven: alles lezen
                for (i = 0; i < 1024; i = i + 8) begin lees(32'h800B9000 + i, w); for (j = 0; j < 8; j = j + 1) tekst[i + j] = w[8 * j +: 8]; if (w[7:0] == 0) i = 1024; end
                for (i = 0; i < 1019; i = i + 1) if ({tekst[i], tekst[i+1], tekst[i+2], tekst[i+3], tekst[i+4]} == "KLAAR") klaar = 1;
            end
        end
        for (i = 0; i < 1024 && tekst[i] != 0; i = i + 1) begin
            if (tekst[i] != 13) $write("%c", tekst[i]);
            if ({tekst[i], tekst[i+1], tekst[i+2]} == "OK ") goed = goed + 1;
            if ({tekst[i], tekst[i+1], tekst[i+2]} == "FOU") slecht = slecht + 1;
        end
        vga_beeld;
        lees_st(8); $display("begin beeld %h, cursor %h, eip %h", st[63:48], st[47:32], st[31:0]);
        meld(klaar && goed == DELEN && slecht == 0, "testprogramma: alle onderdelen goed");
        lees_st(9); meld(st[63:32] == 2 && st[0], "twee sectoren geschreven volgens de teller");
        lees(32'h8FF80000, w); lees(32'h8FF80008, x); meld(w == 100 && x == 101, "het logboek noemt sector 100 en 101");
        lees(32'h90000000 + 100 * 512, w); meld(w[31:0] == {16'h5A17 * 16'd25173 + 16'd13849, 16'h5A17}, "de host leest wat de pc op de schijf zette");
        lees(32'h81112340, w); meld(w[31:0] == 32'h01112340, "de pc gebruikte zijn geheugen op 17 MB");
        lees(32'h87F12340, w); meld(w[31:0] == 32'h07F12340, "de pc gebruikte zijn geheugen op 127 MB");
`ifdef VRTPCI
        // het beeld van de Vérité: het programma zette het klaar; hier zetten we Mode op eigen beeld en gaat het langs dezelfde weg naar de host
        bord.host.mode = 8'd1; vrt_nu = 1; #1000 lees_st(11); meld(st[48] && st[26:16] == 128 && st[10:0] == 64, "Vérité: status 11 noemt zijn beeld van 128 x 64");
        lees_st(6); meld(st[63:32] == 32'h20000, "Vérité: status 6 noemt zijn plaats"); vga_beeld;
`endif
        doe(13, 0); #2000 lees_st(9); meld(st[63:32] == 0 && !st[0], "uitzetten wist de teller");
        lees_st(5); $display("ddr1 %h", st); lees_st(7); $display("ddr2 %h, leds %b", st, leds);
        $display("%0d fout", fout); $finish;
    end
    initial if (!$test$plusargs("schijf")) begin #400_000_000 $display("TE LANG"); $finish; end
endmodule
