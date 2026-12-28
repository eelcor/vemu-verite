// tb_delen.sv - toetst ide_schijf.sv en toetsenbord.sv los van de rest (Icarus), met registers zoals een driver ze gebruikt.
`default_nettype none
module tb_delen;
    reg clk = 0, rst_n = 0; always #5 clk = !clk;
    integer fout = 0, i, j, w;
    task meld(input goed, input [8*70-1:0] t); begin $display("%s %0s", goed ? "OK   " : "FOUT ", t); if (!goed) fout = fout + 1; end endtask

    // ------------------------------------------------------------ schijf van 5 * 1008 sectoren; woord k van sector s begint als {s, k}
    reg [3:0] a = 0; reg rd = 0, wr = 0, w32 = 0; reg [31:0] wd = 0; wire [31:0] q;
    wire irq, m_req, m_we, vuil; wire [27:0] m_lba; wire [2:0] m_regel; wire [511:0] m_wd; reg m_klaar = 0; reg [511:0] m_q = 0;
    ide_schijf d (.clk(clk), .rst_n(rst_n), .a(a), .rd(rd), .wr(wr), .w32(w32), .wd(wd), .q(q), .irq(irq), .aanwezig(1'b1), .sectoren(28'd5040), .cilinders(16'd5),
        .m_req(m_req), .m_we(m_we), .m_lba(m_lba), .m_regel(m_regel), .m_wd(m_wd), .m_klaar(m_klaar), .m_q(m_q), .vuil_v(vuil), .bezig());
    reg [31:0] mem [0:5040*128-1]; integer vuiltel = 0, d_t = 0, g;
    initial for (i = 0; i < 5040 * 128; i = i + 1) mem[i] = {i[22:7], 9'd0, i[6:0]};
    always @(posedge clk) begin
        m_klaar <= 0; if (vuil) vuiltel = vuiltel + 1;
        d_t = m_req && !m_klaar ? d_t + 1 : 0;
        if (d_t == 7) begin
            for (g = 0; g < 16; g = g + 1) if (m_we) mem[m_lba * 128 + m_regel * 16 + g] = m_wd[32 * g +: 32]; else m_q[32 * g +: 32] <= mem[m_lba * 128 + m_regel * 16 + g];
            m_klaar <= 1; d_t = 0;
        end
    end
    reg [31:0] x;
    task uit(input [3:0] r, input [31:0] v, input breed); begin @(negedge clk) a = r; wd = v; w32 = breed; wr = 1; @(negedge clk) wr = 0; repeat (2) @(negedge clk); end endtask
    task in(input [3:0] r, input breed); begin @(negedge clk) a = r; w32 = breed; rd = 1; @(negedge clk) rd = 0; x = q; repeat (2) @(negedge clk); end endtask
    task klaar; begin in(14, 0); w = 0; while (x[7] && w < 5000) begin in(14, 0); w = w + 1; end end endtask
    task opdracht(input [7:0] c, input [7:0] n, input [27:0] lba, input l); begin uit(2, n, 0); uit(3, lba[7:0], 0); uit(4, lba[15:8], 0); uit(5, lba[23:16], 0); uit(6, {1'b1, l, 1'b1, 1'b0, lba[27:24]}, 0); uit(7, c, 0); end endtask
    integer goed; reg [15:0] id [0:255];
    task leessector(input integer s, input breed); begin
        klaar; goed = goed && x[7:0] == 8'h58 && irq; in(7, 0); goed = goed && !irq;
        for (i = 0; i < 128; i = i + 1) if (breed) begin in(0, 1); goed = goed && x == mem[s * 128 + i]; end
            else begin in(0, 0); goed = goed && x[15:0] == mem[s * 128 + i][15:0]; in(0, 0); goed = goed && x[15:0] == mem[s * 128 + i][31:16]; end
    end endtask

    // ------------------------------------------------------------ toetsenbord
    reg c60 = 0, c64 = 0, c92 = 0, krd = 0, kwr = 0, t_v = 0; reg [7:0] kwd = 0, t_d = 0; wire [7:0] kq; wire kirq, a20, her; reg her_g = 0;
    toetsenbord #(.GAT(20)) k (.clk(clk), .rst_n(rst_n), .c60(c60), .c64(c64), .c92(c92), .rd(krd), .wr(kwr), .wd(kwd), .q(kq), .t_v(t_v), .t_d(t_d), .irq(kirq), .a20(a20), .herstart(her));
    always @(posedge clk) if (her) her_g <= 1;
    task ku(input [7:0] poort, input [7:0] v); begin @(negedge clk) {c60, c64, c92} = {poort == 8'h60, poort == 8'h64, poort == 8'h92}; kwd = v; kwr = 1; @(negedge clk) kwr = 0; repeat (4) @(negedge clk); end endtask
    task ki(input [7:0] poort); begin @(negedge clk) {c60, c64, c92} = {poort == 8'h60, poort == 8'h64, poort == 8'h92}; krd = 1; @(negedge clk) krd = 0; x = kq; repeat (2) @(negedge clk); end endtask
    task kb(input [7:0] v); begin w = 0; ki(8'h64); while (!x[0] && w < 100) begin ki(8'h64); w = w + 1; end ki(8'h60); goed = goed && w < 100 && x[7:0] == v; end endtask
    task toets(input [7:0] v); begin @(negedge clk) t_v = 1; t_d = v; @(negedge clk) t_v = 0; end endtask

    initial begin
        repeat (4) @(negedge clk); rst_n = 1; repeat (4) @(negedge clk);
        in(7, 0); goed = x == 8'h50; in(2, 0); goed = goed && x == 1; in(3, 0); goed = goed && x == 1; meld(goed, "ide: klaar na de reset, met de kenmerken van een schijf");
        opdracht(8'hEC, 1, 0, 0); klaar; goed = x == 8'h58 && irq;
        for (i = 0; i < 256; i = i + 1) begin in(0, 0); id[i] = x[15:0]; end
        klaar; meld(goed && x == 8'h50 && id[1] == 5 && id[3] == 16 && id[6] == 63 && {id[61], id[60]} == 5040 && {id[58], id[57]} == 5040 && id[27] == "VE" && id[28] == "RI" && id[49] == 16'h0200, "ide: gegevens van de schijf (EC)");
        goed = 1; opdracht(8'h20, 3, 28'd700, 1); leessector(700, 0); leessector(701, 1); leessector(702, 0); klaar; meld(goed && x == 8'h50 && !irq, "ide: drie sectoren lezen, 16 en 32 bits, een interrupt per sector");
        goed = 1; opdracht(8'h20, 1, {4'd2, 16'd3, 8'd5}, 0); leessector(3 * 1008 + 2 * 63 + 4, 0); meld(goed, "ide: adres als cilinder, kop en sector");
        uit(2, 32, 0); uit(6, 8'hA7, 0); uit(7, 8'h91, 0); in(7, 0); goed = 1; opdracht(8'h20, 1, {4'd2, 16'd3, 8'd5}, 0); leessector((3 * 8 + 2) * 32 + 4, 0); meld(goed, "ide: andere indeling (opdracht 91)");
        opdracht(8'h30, 2, 28'd900, 1); klaar; goed = x == 8'h58 && !irq;
        for (i = 0; i < 128; i = i + 1) uit(0, 32'hA5000000 + i, 1);
        klaar; goed = goed && x == 8'h58 && irq; in(7, 0);
        for (i = 0; i < 256; i = i + 1) uit(0, 16'h7000 + i, 0);
        klaar; goed = goed && x == 8'h50 && irq && vuiltel == 2; in(7, 0);
        for (i = 0; i < 128; i = i + 1) goed = goed && mem[900 * 128 + i] == 32'hA5000000 + i && mem[901 * 128 + i] == {16'h7001 + 16'd2 * i[15:0], 16'h7000 + 16'd2 * i[15:0]} && mem[902 * 128 + i] == {16'd902, 9'd0, i[6:0]} && mem[899 * 128 + i] == {16'd899, 9'd0, i[6:0]};
        meld(goed, "ide: twee sectoren schrijven, de buren blijven heel");
        goed = 1; opdracht(8'h20, 0, 28'd1000, 1); for (j = 0; j < 256; j = j + 1) leessector(1000 + j, 1); klaar; meld(goed && x == 8'h50, "ide: aantal 0 is 256 sectoren");
        opdracht(8'h20, 1, 28'd5040, 1); klaar; goed = x == 8'h51 && irq; in(1, 0); goed = goed && x == 8'h10; opdracht(8'hC8, 1, 0, 1); klaar; in(1, 0); goed = goed && x == 8'h04; meld(goed, "ide: voorbij het einde en een onbekende opdracht geven een fout");
        in(7, 0); uit(14, 2, 0); opdracht(8'h10, 1, 0, 1); goed = !irq; uit(14, 0, 0); goed = goed && irq; opdracht(8'h20, 4, 28'd10, 1); repeat (30) @(negedge clk); uit(14, 4, 0); in(7, 0); goed = goed && x[7]; uit(14, 0, 0); klaar; goed = goed && x == 8'h50;
        opdracht(8'h20, 1, 28'd11, 1); leessector(11, 1); meld(goed, "ide: interrupt uitzetten, en een reset midden in het lezen");
        uit(6, 8'hB0, 0); uit(2, 8'h55, 0); in(7, 0); goed = x == 0; in(2, 0); goed = goed && x != 8'h55; uit(6, 8'hA0, 0); in(7, 0); meld(goed && x == 8'h50, "ide: er is geen tweede schijf");

        goed = 1; ku(8'h64, 8'hAA); kb(8'h55); ku(8'h64, 8'hAB); kb(8'h00); ku(8'h64, 8'h60); ku(8'h60, 8'h61); ku(8'h64, 8'h20); kb(8'h61); meld(goed, "toetsenbord: zelftest en opdrachtbyte");
        goed = 1; ku(8'h60, 8'hFF); kb(8'hFA); kb(8'hAA); ku(8'h60, 8'hED); kb(8'hFA); ku(8'h60, 8'h07); kb(8'hFA); ku(8'h60, 8'hF2); kb(8'hFA); kb(8'hAB); kb(8'h41); meld(goed, "toetsenbord: opdrachten aan het toetsenbord zelf");
        toets(8'hE0); toets(8'h48); repeat (30) @(negedge clk); goed = kirq; ki(8'h60); goed = goed && x == 8'hE0 && !kirq; repeat (30) @(negedge clk); goed = goed && kirq; kb(8'h48);
        ku(8'h64, 8'hAD); toets(8'h1E); repeat (40) @(negedge clk); ki(8'h64); goed = goed && !x[0]; ku(8'h64, 8'hAE); kb(8'h1E); meld(goed, "toetsenbord: toetsen in volgorde, elk met een eigen interrupt");
        goed = a20; ku(8'h64, 8'hD1); ku(8'h60, 8'hDD); goed = goed && !a20; ku(8'h92, 8'h02); goed = goed && a20; ku(8'h92, 8'h00); goed = goed && !a20; ku(8'h64, 8'hD1); ku(8'h60, 8'hDF); goed = goed && a20 && !her_g; ku(8'h64, 8'hFE); meld(goed && her_g, "toetsenbord: A20 via 8042 en poort 92, en herstart");
        $display("%0d fout", fout); $finish(0);
    end
endmodule
`default_nettype wire
