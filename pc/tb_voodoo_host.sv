// tb_voodoo_host.sv - voodoo_host.sv zonder Voodoo (Icarus): PCI-configuratie, volgorde van schrijven en lezen over de klokgrens, de geheugenbrug
// met willekeurige vragen en haperingen, en de beeldstand. Een klein model speelt de Voodoo; +zaad=n en +half=ps (halve klok van de Voodoo).
`timescale 1ns/1ps
`default_nettype none
module tb_voodoo_host;
    reg clk = 0, v_clk = 0, rst = 1; real half = 9.7;
    always #5 clk = !clk;
    always #(half) v_clk = !v_clk;
    reg         b_req = 0, b_we = 0, b_io = 0; reg [31:2] b_addr = 0; reg [3:0] b_be = 0; reg [31:0] b_wd = 0;
    wire        mijn, b_ack, m_req, m_we, aan, v_rst_n, v_init, v_remap, v_mem, v_req, v_we, q_ready, a_valid, a_last, v_terug;
    wire [31:0] b_rd, m_addr, zicht, v_wd; wire [7:0] m_be, beeld_n, a_tag; wire [63:0] m_wdata; wire [15:0] stap_b; wire [10:0] breed, hoog;
    wire [23:0] v_addr; wire [3:0] v_be; wire [127:0] a_rd; wire [11:0] v_lijn;
    reg         v_ready = 0, v_rsp = 0, q_valid = 0, q_we = 0, a_ready = 0, v_wissel = 0, v_aan = 0, v_kader = 0, m_gnt = 0;
    reg  [31:0] v_rd = 0, q_addr = 0; reg [127:0] q_wd = 0; reg [15:0] q_be = 0; reg [7:0] q_beats = 1, q_tag = 0;
    reg         dicht = 0, v_bezig = 0; wire [31:0] m_bezig, m_wacht, m_woord; wire [15:0] rij_n;      // dicht: de Voodoo neemt niets aan
    localparam integer L = 9;
    reg         wil = 0, leest = 0; wire onrust, stop; wire [7:0] straal_n;
    assign stop = leest || wil;
    reg  [L-1:0] rv = 0; reg [63:0] rd [0:L-1];
    // --- de uitvoer van een Vérité: woorden uit kp_rij, met gaten ertussen
    reg  [31:0] kp_rij [0:8191]; integer kp_r = 0, kp_w = 0; reg kp_g = 0; wire kp_pop, kp_aan; wire kp_v = kp_g && kp_r != kp_w;
    voodoo_host #(.BASIS(32'h0100_0000), .BEELD(2400), .LIJNEN(60), .LANG(10)) dut (.clk(clk), .rst(rst), .b_req(b_req), .b_we(b_we), .b_io(b_io), .b_addr(b_addr), .b_be(b_be), .b_wd(b_wd), .mijn(mijn), .b_ack(b_ack), .b_rd(b_rd), .k_v(kp_v), .k_d(kp_rij[kp_r]), .k_pop(kp_pop), .k_aan(kp_aan),
        .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_be(m_be), .m_wdata(m_wdata), .m_gnt(m_gnt), .m_rv(rv[L-1]), .m_rdata(rd[L-1]), .zicht(zicht), .stap_b(stap_b), .breed(breed), .hoog(hoog), .beeld_n(beeld_n), .aan(aan), .stop(stop), .onrust(onrust), .straal_n(straal_n),
        .v_clk(v_clk), .v_rst_n(v_rst_n), .v_init(v_init), .v_remap(v_remap), .v_mem(v_mem), .v_req(v_req), .v_ready(v_ready), .v_addr(v_addr), .v_wd(v_wd), .v_be(v_be), .v_we(v_we), .v_rsp(v_rsp), .v_rd(v_rd),
        .q_valid(q_valid), .q_ready(q_ready), .q_we(q_we), .q_addr(q_addr), .q_wd(q_wd), .q_be(q_be), .q_beats(q_beats), .q_tag(q_tag), .a_valid(a_valid), .a_ready(a_ready), .a_rd(a_rd), .a_tag(a_tag), .a_last(a_last),
        .v_terug(v_terug), .v_lijn(v_lijn), .v_bezig(v_bezig), .m_bezig(m_bezig), .m_wacht(m_wacht), .m_woord(m_woord), .rij_n(rij_n), .v_wissel(v_wissel), .v_aan(v_aan), .v_kader(v_kader));

    integer fout = 0, zaad = 1, n, k, j, g, i, v;
    always @(posedge clk) begin if (kp_pop) begin kp_r <= kp_r + 1; if (!kp_v || !kp_aan) fout = fout + 1; end kp_g <= ($random(zaad) & 3) != 0; end
    task kp(input [31:0] w); begin kp_rij[kp_w] = w; kp_w = kp_w + 1; end endtask
    task meld(input ok, input [60*8-1:0] t); begin $display("%0s %0s", ok ? "OK   " : "FOUT ", t); if (!ok) fout = fout + 1; end endtask
    // --- geheugen, 64 bits, negen klokken
    reg [63:0] mem [0:4095];
    always @(posedge clk) begin
        m_gnt <= $random(zaad) & 1; rv <= {rv[L-2:0], m_req && m_gnt && !m_we};
        for (g = 1; g < L; g = g + 1) rd[g] <= rd[g-1];
        rd[0] <= mem[m_addr[14:3]];
        if (m_req && m_gnt && m_we) for (g = 0; g < 8; g = g + 1) if (m_be[g]) mem[m_addr[14:3]][8*g +: 8] <= m_wdata[8*g +: 8];
        if (m_req && m_addr[31:15] != 17'h00200) begin fout = fout + 1; $display("adres buiten het venster: %h", m_addr); end
    end
    // --- model van de Voodoo: 256 registers; elke opdracht wordt een klok later beantwoord, ook schrijven
    reg [31:0] regs [0:255]; integer gezien = 0; reg dicht_t = 0; reg [31:0] volg = 0;
    always @(posedge v_clk) begin
        v_ready <= !dicht && ($random(zaad) & 3) != 0; v_rsp <= 0;
        if (v_req && v_ready && dicht_t) begin            // op volgorde, niets kwijt en niets dubbel
            if (v_we && v_addr[9:2] != 8'h4A && v_wd != volg) begin fout = fout + 1; if (fout < 5) $display("volgorde: %h, verwacht %h", v_wd, volg); end
            if (v_we && v_addr[9:2] != 8'h4A) volg = volg + 1;
        end
        if (v_req && v_ready) begin
            v_rsp <= 1; v_rd <= v_we ? 32'hDEADBEEF : regs[v_addr[9:2]]; gezien = gezien + 1;
            if (v_we) for (i = 0; i < 4; i = i + 1) if (v_be[i]) regs[v_addr[9:2]][8*i +: 8] = v_wd[8*i +: 8];
        end
    end
    // --- een lezer zoals de encoder: begint alleen buiten onrust en houdt dan stop vast; de Voodoo wisselt bij elke terugslag
    reg         lezer = 0, vt = 0, k_begin = 0; integer duur = 0, gelezen = 0, mis = 0, uitstel = 0;
    always @(posedge v_clk) begin vt <= v_terug; if (lezer) begin v_wissel <= v_terug && !vt; if (v_terug && !vt) v_kader <= !v_kader; end end
    always @(posedge clk) begin
        if (lezer && !leest && !wil && ($random(zaad) & (onrust ? 15 : 1023)) == 0) wil <= 1;     // vaak juist tijdens een wissel
        if (wil && onrust) uitstel = uitstel + 1;
        if (wil && !onrust) begin
            wil <= 0; leest <= 1; duur <= 2000 + ($random(zaad) & 4095); k_begin <= v_kader; gelezen = gelezen + 1;
            if (zicht != (v_kader ? 32'h01000000 + 150 * 4096 : 32'h01000000)) mis = mis + 1;
        end
        if (leest) begin duur <= duur - 1; if (v_kader != k_begin) mis = mis + 1; if (duur == 0) leest <= 0; end
    end
    reg [31:0] kp_wil [0:255]; initial for (n = 0; n < 256; n = n + 1) kp_wil[n] = 0;
    reg [31:0] q, k_n; integer tijd;
    task bus(input we, input io, input [31:0] a, input [3:0] be, input [31:0] d); begin
        @(posedge clk); #1 b_req = 1; b_we = we; b_io = io; b_addr = a[31:2]; b_be = be; b_wd = d; #1;
        if (!mijn) begin q = 32'hxxxxxxxx; repeat (3) @(posedge clk); if (b_ack) fout = fout + 1; end
        else begin @(posedge clk); #1 while (!b_ack) begin @(posedge clk); #1; end q = b_rd; end
        #1 b_req = 0; end endtask
    task cfg(input [7:0] r); bus(1, 1, 32'hCF8, 15, 32'h8000_5000 | r); endtask
    // --- geheugenvragen: naast het echte geheugen een kopie zoals de Voodoo het ziet, byte voor byte
    reg [7:0] zien [0:32767]; reg [31:0] v_a [0:255]; integer v_n [0:255], v_t [0:255], open = 0, ok_n = 0;
    integer rij_t [0:4095], rij_a [0:4095], rij_l [0:4095], rw = 0, rr = 0; reg [127:0] verw;
    reg  [127:0] rij_d [0:4095];
    always @(posedge v_clk) begin
        a_ready <= $random(zaad) & 1;
        if (a_valid && a_ready) begin
            if (a_rd !== rij_d[rr] || a_tag !== rij_t[rr] || a_last !== rij_l[rr]) begin fout = fout + 1; if (fout < 5) $display("antwoord %0d: %h %h %b, verwacht %h %h %0d", rr, a_rd, a_tag, a_last, rij_d[rr], rij_t[rr], rij_l[rr]); end
            rr = rr + 1;
        end
    end
    initial begin
        void'($value$plusargs("zaad=%d", zaad)); void'($value$plusargs("half=%f", half));
        for (n = 0; n < 4096; n = n + 1) mem[n] = 0; for (n = 0; n < 32768; n = n + 1) zien[n] = 0; for (n = 0; n < 256; n = n + 1) regs[n] = 0;
        #200 rst = 0; #200;
        bus(0, 0, 32'hE0000200, 15, 0); meld(q === 32'hx, "nog geen venster: niet voor ons");
        bus(1, 1, 32'hCF8, 15, 32'h80004800); bus(0, 1, 32'hCFC, 15, 0); meld(q === 32'hx, "ander apparaat: niet voor ons");
        cfg(0); bus(0, 1, 32'hCFC, 15, 0); meld(q == 32'h0001121A, "PCI: 121A:0001");
        cfg(16); bus(1, 1, 32'hCFC, 15, ~0); bus(0, 1, 32'hCFC, 15, 0); meld(q == 32'hFF000008, "PCI: venster van 16 MB");
        bus(1, 1, 32'hCFC, 15, 32'hE2000000); cfg(4); bus(1, 1, 32'hCFC, 15, 2); cfg(64); bus(1, 1, 32'hCFC, 15, 3); bus(0, 1, 32'hCFC, 15, 0); meld(q == 3, "PCI: initEnable");
        #200 meld(v_mem && v_init && !v_remap, "standen over de klokgrens");
        // schrijven en teruglezen door elkaar: lezen ziet alles ervan
        v = fout;
        for (n = 0; n < 1500; n = n + 1) begin
            bus(1, 0, 32'hE2000000 + 4 + 4 * (n % 100), 15, n * 32'h10203 + 7);
            if ($random(zaad) % 5 == 0) begin bus(0, 0, 32'hE2000004 + 4 * (n % 100), 15, 0); if (q !== n * 32'h10203 + 7) fout = fout + 1; end
        end
        meld(fout == v, "1500 keer schrijven, lezen ziet alles ervan");
        bus(1, 0, 32'hE2000010, 4'b0100, 32'h00AB0000); bus(0, 0, 32'hE2000010, 15, 0); meld(q[23:16] == 8'hAB && q[31:24] == regs[4][31:24], "losse byte");
        // lange rij en statusregister: de Voodoo neemt niets aan, de bus loopt door
        #2000 bus(0, 0, 32'hE2000000, 15, 0); meld(q[30:28] == 0 && q[9:7] == 0 && q[27:12] == 16'hFFFF && q[5:0] == 63, "status in rust");
        dicht = 1; #100 dicht_t = 1; k = m_wacht; k_n = m_woord; tijd = $time;
        for (n = 0; n < 1000; n = n + 1) begin
            if (n == 300 || n == 600 || n == 900) bus(1, 0, 32'hE2000128, 15, 1);
            bus(1, 0, 32'hE2000004 + 4 * (n % 60), 15, n);
        end
        meld($time - tijd < 1003 * 60 && m_wacht == k && m_woord - k_n == 1003, "1003 woorden zonder wachten in de rij");
        bus(0, 0, 32'hE2000000, 15, 0); meld(q[30:28] == 3 && q[9:7] == 7 && rij_n > 900, "status antwoordt buiten de rij om: bezig, drie wissels te gaan");
        fork
            begin #30000 dicht = 0; end                      // de rij loopt vol: de bus wacht tot er plaats is
            for (n = 1000; n < 1200; n = n + 1) bus(1, 0, 32'hE2000004 + 4 * (n % 60), 15, n);
        join
        meld(m_wacht > k, "een volle rij laat de bus wachten");
        cfg(64); bus(1, 1, 32'hCFC, 15, 7); meld(volg == 1200, "schrijven in de configuratie wacht tot de rij leeg is"); bus(1, 1, 32'hCFC, 15, 3);
        @(posedge v_clk) #1 v_bezig = 1; #1000 bus(0, 0, 32'hE2000000, 15, 0); meld(q[30:28] == 3 && q[9:7] == 7, "rij leeg, chip nog bezig");
        repeat (2) begin @(posedge v_clk) #1 v_wissel = 1; @(posedge v_clk) #1 v_wissel = 0; #200; end
        bus(0, 0, 32'hE2000000, 15, 0); meld(q[30:28] == 1 && q[9:7] == 7, "twee wissels gedaan, een te gaan");
        @(posedge v_clk) #1 v_bezig = 0; #1000 bus(0, 0, 32'hE2000000, 15, 0); meld(q[30:28] == 0 && q[9:7] == 0, "alles stil: geen wissels meer, ook geen verdwaalde");
        bus(1, 0, 32'hE2000004, 15, volg); bus(0, 0, 32'hE2000000, 15, 0); meld(q[9:7] == 7, "meteen na schrijven bezig");
        #2000 dicht_t = 0; v = fout;
        // koppeling: pakketten van 1 tot 31 woorden naar registers 64 en verder, terwijl de bus registers 1 tot 59 schrijft; daarna een bericht en een wissel
        for (n = 0; n < 150; n = n + 1) begin k = 1 + ($random(zaad) & 31) % 31; j = 80 + ($random(zaad) & 63); kp(k << 24 | j << 2); for (g = 0; g < k; g = g + 1) begin kp(n << 16 | g * 7 + j); kp_wil[j + g] = n << 16 | g * 7 + j; end end
        #1000 meld(kp_r == 0, "koppeling uit: niets opgehaald");
        cfg(68); bus(1, 1, 32'hCFC, 15, 1); gezien = 0;
        for (n = 0; n < 400; n = n + 1) begin bus(1, 0, 32'hE2000004 + 4 * (n % 59), 15, n * 99); bus(0, 0, 32'hE2000004 + 4 * (n % 59), 15, 0); if (q !== n * 99) fout = fout + 1; end
        while (kp_r != kp_w) @(posedge clk);
        #3000 for (n = 80; n < 175; n = n + 1) if (regs[n] !== kp_wil[n]) fout = fout + 1;
        meld(fout == v && gezien == 800 + kp_w - 150, "koppeling: elk woord op zijn plaats, de bus ertussendoor");
        kp(1 << 24 | 1); kp(32'h1234BEEF); #500 cfg(68); bus(0, 1, 32'hCFC, 15, 0); meld(q == 32'hBEEF0001 && gezien == 800 + kp_w - 152, "bericht van de Verite aan de processor");
        dicht = 1; #200 kp(1 << 24 | 32'h128); kp(1); #1000 bus(0, 0, 32'hE2000000, 15, 0); meld(q[30:28] == 1 && q[9:7] == 7, "een wissel via de koppeling telt mee");
        dicht = 0; #2000 @(posedge v_clk) #1 v_wissel = 1; @(posedge v_clk) #1 v_wissel = 0; #1000; cfg(68); bus(1, 1, 32'hCFC, 15, 0);
        v = beeld_n;
        // beeldstand: 640 breed (10 tegels van 64), 480 hoog, beelden van 600 KB
        bus(1, 0, 32'hE2000214, 15, 32'h000000A0); bus(1, 0, 32'hE2000218, 15, 150 << 11); bus(1, 0, 32'hE200020C, 15, (480 << 16) | 639);
        @(posedge v_clk) #1 v_aan = 1; #2000 meld(aan && breed == 640 && hoog == 480 && stap_b == 1280 && zicht == 32'h01000000, "beeldstand 640x480");
        @(posedge v_clk) #1 v_kader = 1; v_wissel = 1; @(posedge v_clk) #1 v_wissel = 0; #2000 meld(zicht == 32'h01000000 + 150 * 4096 && beeld_n - v[7:0] == 8'd1, "wissel naar het tweede beeld");
        @(posedge v_terug) tijd = $time; @(posedge v_terug) meld(($time - tijd) - 2400 * 2 * half < 3 && ($time - tijd) - 2400 * 2 * half > -3, "beeldstraal: een beeld duurt BEELD klokken");
        lezer = 1; v = straal_n; #6000000 lezer = 0; #100000 meld(mis == 0 && gelezen > 50 && uitstel > 20 && straal_n != v[7:0], "geen wissel tijdens het lezen, en zicht klopt");
        $display("lezingen %0d, uitgesteld %0d, mis %0d, straal %0d", gelezen, uitstel, mis, straal_n - v[7:0]);
        @(posedge v_clk) #1 v_wissel = 0; #1000;
        // geheugen
        v = fout;
        for (n = 0; n < 3000; n = n + 1) begin
            @(posedge v_clk); #1 q_valid = 1; q_we = $random(zaad) & 1; q_beats = q_we ? 1 : 1 << ($random(zaad) & 3); q_tag = $random(zaad); q_wd = {$random(zaad), $random(zaad), $random(zaad), $random(zaad)};
            q_be = $random(zaad); if ($random(zaad) & 1) q_be = 16'h0003 << (2 * ($random(zaad) & 7)); q_addr = ($random(zaad) & 32'h3F0);
            #1 while (!q_ready) begin @(posedge v_clk); #2; end
            if (q_we) begin for (j = 0; j < 16; j = j + 1) if (q_be[j]) zien[q_addr + j] = q_wd[8*j +: 8]; end
            else for (j = 0; j < q_beats; j = j + 1) begin
                for (tijd = 0; tijd < 16; tijd = tijd + 1) verw[8*tijd +: 8] = zien[q_addr + 16 * j + tijd];
                rij_d[rw] = verw; rij_t[rw] = q_tag; rij_l[rw] = j == q_beats - 1; rw = rw + 1;
            end
            if (rw > 4000) n = 3000;
        end
        @(posedge v_clk) #1 q_valid = 0; #20000;
        meld(fout == v && rr == rw && rw > 1500, "geheugenbrug: elk antwoord goed en op volgorde"); 
        @(posedge v_clk) #1 q_valid = 1; q_we = 1; q_addr = 32'h700; q_be = 16'hFFFF; q_beats = 1; q_wd = 128'h0008_0007_0006_0005_0004_0003_0002_0001; @(posedge v_clk) #1 q_valid = 0; #500;
        meld(mem[12'h0E0] == 64'h0001_0002_0003_0004 && mem[12'h0E1] == 64'h0005_0006_0007_0008, "eerste punt staat boven in het woord");
        $display("%0d antwoorden, %0d fout", rr, fout); $finish;
    end
endmodule
`default_nettype wire
