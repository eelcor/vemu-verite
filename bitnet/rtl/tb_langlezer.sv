// tb_langlezer.sv - een kanaal van de lange lezer tegen emif_snel.sv. Willekeurige opdrachten, of met +vol=<woorden> een lange opdracht om de snelheid te meten.
// +n= opdrachten, +traag= kans in procenten dat de afnemer niet klaarstaat, +blok= vast (anders willekeurig), +pauze= langste rust voor een opdracht, +zaad=
`timescale 1ns/1ps
`default_nettype none
module tb_langlezer;
    parameter LOG = 9;
    parameter real HALF = 2.5;                                  // halve periode van de rekenklok: 200 MHz
    reg clk = 0; always #HALF clk = !clk;
    reg rn = 0; wire u_clk, u_rst_n, a_ready, a_rv, a_read; wire [24:0] a_addr; wire [6:0] a_burst; wire [575:0] a_rdata;
    reg start = 0; reg [24:0] start_adr; reg [25:0] start_lengte; reg [2:0] start_blok;
    wire start_klaar, uit_geldig, uit_half, uit_laatste, uit_fout; wire [1023:0] uit; reg uit_klaar = 0;
    langlezer #(.LOG(LOG)) dut (.*);
    emif #(.AB(14)) ddr (.global_reset_n(rn), .pll_ref_clk(1'b0), .oct_rzqin(1'b0), .mem_alert_n(1'b1), .emif_usr_clk(u_clk), .emif_usr_reset_n(u_rst_n), .amm_ready_0(a_ready),
        .amm_read_0(a_read), .amm_write_0(1'b0), .amm_address_0(a_addr), .amm_readdata_0(a_rdata), .amm_writedata_0(576'd0), .amm_burstcount_0(a_burst),
        .amm_byteenable_0({72{1'b1}}), .amm_readdatavalid_0(a_rv));
    integer n = 200, traag = 0, blok = 0, pauze = 40, zaad = 1, vol = 0, r, i, k, fouten = 0, gezien = 0, woorden = 0, slecht = 0, slecht_v = 0, stil = 0, z2 = 5;
    reg [24:0] v_a [0:4095]; reg [25:0] v_l [0:4095];           // verwachte opdrachten
    integer vw = 0, vr = 0, plek = 0;
    reg [575:0] a, b; reg h, l, f, hing = 0; reg [1023:0] oud; realtime t0, t1;
    function par_fout(input [575:0] x); integer j; begin par_fout = 0; for (j = 0; j < 64; j = j + 1) if (^x[8*j +: 8] != x[512 + j]) par_fout = 1; end endfunction
    task opdracht(input [24:0] ad, input [25:0] le, input [2:0] bl); begin
        start <= 1; start_adr <= ad; start_lengte <= le; start_blok <= bl; @(posedge clk); while (!start_klaar) @(posedge clk);
        start <= 0; start_adr <= ~ad; start_lengte <= ~le; start_blok <= ~bl;
        if (le != 0) begin v_a[vw] = ad; v_l[vw] = le; vw = vw + 1; end
    end endtask
    initial begin
        r = $value$plusargs("n=%d", n); r = $value$plusargs("traag=%d", traag); r = $value$plusargs("blok=%d", blok); r = $value$plusargs("pauze=%d", pauze); r = $value$plusargs("zaad=%d", zaad); r = $value$plusargs("vol=%d", vol);
        #1; for (i = 0; i < 16384; i = i + 1) begin
            for (k = 0; k < 16; k = k + 1) a[32*k +: 32] = $random(zaad);
            for (k = 0; k < 64; k = k + 1) a[512 + k] = ^a[8*k +: 8];
            if (vol == 0 && $unsigned($random(zaad)) % 200 == 0) begin k = $unsigned($random(zaad)) % 576; a[k] = !a[k]; end        // hier en daar een omgevallen bit
            ddr.mem[i] = a;
        end
        rn = 1; repeat (5) @(posedge clk);
        if (vol != 0) begin wait (u_rst_n); repeat (5) @(posedge clk); t0 = $realtime; opdracht(25'd64, vol, blok); end
        else for (i = 0; i < n; i = i + 1) begin
            if (pauze > 0) repeat ($unsigned($random(zaad)) % (pauze + 1)) @(posedge clk);
            case ($unsigned($random(zaad)) % 5)
                0: k = $unsigned($random(zaad)) % 4;                                        // ook 0: doet niets
                1: k = 64 * ($unsigned($random(zaad)) % 6) + $unsigned($random(zaad)) % 3;
                2: k = 1 + $unsigned($random(zaad)) % 1500;
                default: k = 1 + $unsigned($random(zaad)) % 130;
            endcase
            opdracht($random(zaad), k, blok != 0 ? blok : $unsigned($random(zaad)) % 8);
        end
        while (vr != vw) @(posedge clk);
        repeat (300) @(posedge clk);
        if (uit_geldig) begin fouten = fouten + 1; $display("er blijft iets over"); end
        if (slecht != slecht_v || (vol == 0 && slecht == 0)) begin fouten = fouten + 1; $display("pariteit: %0d gemeld, %0d verwacht", slecht, slecht_v); end
        if (ddr.geleverd != woorden) begin fouten = fouten + 1; $display("%0d woorden geleverd, %0d gebruikt", ddr.geleverd, woorden); end
        if (vol != 0) $display("SNEL %0d MB/s", $rtoi(64.0 * vol / (t1 - t0) * 1000.0));
        $display("EIND %0d opdrachten, %0d woorden, %0d met een pariteitsfout, %0d fout", vw, woorden, slecht, fouten); $finish(0);
    end
    always @(posedge clk) begin
        uit_klaar <= $unsigned($random(z2)) % 100 >= traag;
        if (hing && (!uit_geldig || uit !== oud)) begin fouten = fouten + 1; $display("uitvoer bleef niet staan"); end
        hing = uit_geldig && !uit_klaar; oud = uit; stil = uit_geldig && uit_klaar || start ? 0 : stil + 1;
        if (^{uit_geldig, start_klaar} === 1'bx || stil > 20000 || fouten > 20) begin $display("FOUT: hangt, onbekend of te veel fouten"); $finish(0); end
        if (uit_geldig && uit_klaar) begin
            if (vr == vw) begin fouten = fouten + 1; $display("uitvoer zonder opdracht"); end
            else begin
                h = v_l[vr] - plek == 1; l = v_l[vr] - plek <= 2; a = ddr.mem[(v_a[vr] + plek) & 14'h3FFF]; b = h ? 576'd0 : ddr.mem[(v_a[vr] + plek + 1) & 14'h3FFF];
                f = par_fout(a) || !h && par_fout(b); slecht = slecht + uit_fout; slecht_v = slecht_v + f; woorden = woorden + (h ? 1 : 2);
                if (uit[511:0] !== a[511:0] || !h && uit[1023:512] !== b[511:0] || uit_half !== h || uit_laatste !== l || uit_fout !== f) begin fouten = fouten + 1; $display("opdracht %0d, woord %0d klopt niet", vr, plek); end
                plek = plek + 2; if (l) begin plek = 0; vr = vr + 1; t1 = $realtime; end
            end
        end
    end
endmodule
`default_nettype wire
