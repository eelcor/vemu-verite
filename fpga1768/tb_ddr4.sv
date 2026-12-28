// tb_ddr4.sv - willekeurige aanvragen aan ddr4_mem, vergeleken met een eenvoudig geheugen. +zaad=n +n=aanvragen +soort=0..2
`timescale 1ns/1ps
module tb_ddr4;
    reg clk = 0, rst = 1; always #5 clk = !clk;
    reg         req = 0, we = 0, lg = 0; reg [1:0] wie = 0; reg [30:0] a = 0; reg [7:0] be = 0; reg [63:0] d = 0;
    wire        gnt, rv; wire [1:0] rwie; wire [63:0] q; wire [15:0] pf, ms;
    wire        uc, ur, ar, av, rd, wr; wire [24:0] ua; wire [575:0] uw, uq; wire [6:0] ub;
    reg         wis = 0;
    parameter LOGR = 9;
    ddr4_mem #(.LOGR(LOGR)) dut (.clk(clk), .rst(rst), .m_req(req), .m_we(we), .m_leeg(lg), .m_wie(wie), .m_addr(a), .m_be(be), .m_wdata(d), .m_gnt(gnt), .m_rv(rv), .m_rwie(rwie), .m_rdata(q),
        .tel_wis(wis), .pfout(pf), .missers(ms), .u_clk(uc), .u_rst_n(ur), .a_ready(ar), .a_rv(av), .a_read(rd), .a_write(wr), .a_addr(ua), .a_wdata(uw), .a_burst(ub), .a_rdata(uq));
    emif ddr (.global_reset_n(!rst), .emif_usr_clk(uc), .emif_usr_reset_n(ur), .amm_ready_0(ar), .amm_read_0(rd), .amm_write_0(wr), .amm_address_0(ua), .amm_readdata_0(uq),
        .amm_writedata_0(uw), .amm_burstcount_0(ub), .amm_byteenable_0({72{1'b1}}), .amm_readdatavalid_0(av));
    reg [63:0] ref_ [0:524287];
    reg [66:0] verw [0:255];                                 // {bekend, wie, data}
    reg [66:0] x;
    integer zaad, n, soort, i, k, wp = 0, rp = 0, fout = 0, gelezen = 0, basis = 0, t = 0, t0;
    reg [18:0] w;
    always @(posedge clk) begin
        t <= t + 1;
        if (rv) begin
            x = verw[rp % 256]; if (rp == wp) begin $display("FOUT: antwoord te veel"); $finish; end
            rp = rp + 1; gelezen = gelezen + 1;
            if (x[65:64] !== rwie || x[63:0] !== q) begin fout = fout + 1; if (fout < 5) $display("FOUT lezing %0d: %h verwacht %h, wie %0d/%0d", rp, q, x[63:0], rwie, x[65:64]); end
        end
    end
    // Het model heeft maar 4 MB en kijkt niet naar de hoge adresbits. In deze proef volgen die uit de lage, dus hier zijn ze na te kijken.
    always @(posedge uc) if (ar && (rd || wr) && ua[24:21] !== (ua[15:12] ^ 4'h5)) begin fout = fout + 1; if (fout < 5) $display("FOUT: adres %h", ua); end
    task geef; begin
        @(negedge clk); req = 1; #1; while (!gnt) begin @(negedge clk); #1; end
        if (we && !lg) for (k = 0; k < 8; k = k + 1) if (be[k]) ref_[a[21:3]][8*k +: 8] = d[8*k +: 8];
        if (!we) begin verw[wp % 256] = {1'b1, wie, lg ? 64'd0 : ref_[a[21:3]]}; wp = wp + 1; end
        @(posedge clk); #1 req = 0;
    end endtask
    initial begin
        if (!$value$plusargs("zaad=%d", zaad)) zaad = 1;
        if (!$value$plusargs("n=%d", n)) n = 20000;
        if (!$value$plusargs("soort=%d", soort)) soort = 0;
        #100 rst = 0; ddr.zaad = zaad * 77;
        // gebied vullen: 24 regels die in dezelfde rijen vallen, op hoge en lage adressen
        we = 1; be = 8'hFF;
        for (i = 0; i < 64 * 32 * 4; i = i + 1) begin wie = 1; a = adres(i / 32 % 64, i / 2048, i % 32); d = {$random(zaad), $random(zaad)}; geef; end
        // Tijdens het vullen leest de proef nooit beschreven geheugen; daar klopt de pariteit niet van. Alles is nu beschreven.
        if ($test$plusargs("kapot")) begin for (i = 0; i < 20000 && rp != wp; i = i + 1) @(posedge clk); for (i = 0; i < 65536; i = i + 1) ddr.mem[i][37] = !ddr.mem[i][37]; end
        wis = 1; @(posedge clk); #1 wis = 0; t0 = t;
        for (i = 0; i < n; i = i + 1) begin
            wie = $urandom(zaad); lg = $urandom(zaad) % 50 == 0; we = $urandom(zaad) % 3 == 0; be = $urandom(zaad); d = {$random(zaad), $random(zaad)};
            if (soort == 0) a = adres($urandom(zaad) % 64, $urandom(zaad) % 4, $urandom(zaad) % 32);                 // veel missers
            else if (soort == 1) a = adres($urandom(zaad) % 8 == 0 ? $urandom(zaad) % 64 : i / 500 % 64, i / 7000 % 4, $urandom(zaad) % 32);
            else begin a = adres(i / 32 % 64, i / 2048 % 4, i % 32); we = i / 2048 % 3 == 1; lg = 0; end                // achter elkaar
            geef;
            if (soort != 2 && $urandom(zaad) % 16 == 0) repeat ($urandom(zaad) % 12) @(posedge clk);
        end
        for (i = 0; i < 20000 && rp != wp; i = i + 1) @(posedge clk);
        $display("klaar: %0d gelezen, %0d open, %0d fout, %0d pariteitsfouten, %0d missers, %0d cycli", gelezen, wp - rp, fout, pf, ms, t - t0); $finish;
    end
    // regel r (0..63) van groep g: 16 verschillende tags in 4 rijen, samen steeds 16 regels voor 4 wegen; laag deel (21:0) uniek
    function [30:0] adres(input integer r, input integer g, input integer woord);
        adres = {r[5:2] ^ 4'h5, 5'd0, r[5:2], 1'b0, g[1:0], 5'd0, r[1:0], 8'd0} | {23'd0, woord[4:0], 3'd0};
    endfunction
endmodule
