// tb_trit.sv - laadt trit_kern met de uitvoer van rtl/pak.c, geeft tokens en schrijft op wat eruit komt, in dezelfde vorm als "pak ... uit".
//   +laad=laad.hex  +tok=lijst (per regel token en wil_uit)  +uit=bestand  +groei=1: het woord met de grootste uitkomst is het volgende token, tot +max tokens
`timescale 1ns/1ps
`default_nettype none
module tb_trit;
    parameter P = 8, BYTES = 7, KOPPEN = 3, LAGEN = 2, CTX = 40, VOCAB = 266, FFN = 52, WDIEP = 64, GDIEP = 64;
    reg clk = 0, rst = 1, l_we = 0, start = 0, wil = 0;
    always #2.5 clk = !clk;
    reg  [71:0] r;
    reg  [15:0] token, plaats;
    wire        bezig, uit_v;
    wire [15:0] uit_i, beste;
    wire signed [47:0] uit_l;
    wire [35:0] sch;
    wire [2:0]  fout;
    trit_kern #(.P(P), .BYTES(BYTES), .KOPPEN(KOPPEN), .LAGEN(LAGEN), .CTX(CTX), .VOCAB(VOCAB), .FFN(FFN), .WDIEP(WDIEP), .GDIEP(GDIEP)) k(.clk(clk), .rst(rst),
        .l_we(l_we), .l_vak(r[67:64]), .l_rij(r[63:48]), .l_deel(r[47:40]), .l_d(r[39:0]), .start(start), .wil_uit(wil), .token(token), .plaats(plaats), .bezig(bezig),
        .uit_v(uit_v), .uit_i(uit_i), .uit_l(uit_l), .beste(beste), .uit_schaal(sch), .fout(fout));
    reg [1023:0] naam;
    integer f, u, n, w, groei = 0, max = 0, volg, kl = 0, som = 0, spoor = 0, stil = 0;
    always @(posedge clk) begin
        kl <= kl + 1;
        if (uit_v) begin if (uit_i != volg) $fdisplay(u, "volgorde %0d", uit_i); $fdisplay(u, "%h", uit_l); volg = volg + 1; end
        if (spoor != 0 && k.neem) $display("%0d pc %0d deel %0d soort %0d", kl, k.pc - 3, k.op[3:0], k.op[12:8]);
        stil <= !bezig || k.neem ? 0 : stil + 1;
        if (!rst && (stil > 100000 || ^bezig === 1'bx)) begin $display("FOUT: opdracht %0d begint niet", k.pc - 3); $fdisplay(u, "hangt"); $fclose(u); $finish; end
    end
    initial begin
        n = $value$plusargs("groei=%d", groei); n = $value$plusargs("max=%d", max); n = $value$plusargs("spoor=%d", spoor);
        n = $value$plusargs("uit=%s", naam); u = $fopen(naam, "w");
        repeat (4) @(posedge clk); #1 rst = 0;
        n = $value$plusargs("laad=%s", naam); f = $fopen(naam, "r");
        while ($fscanf(f, "%h\n", r) == 1) begin l_we = 1; @(posedge clk); #1; end
        l_we = 0; $fclose(f);
        n = $value$plusargs("tok=%s", naam); f = $fopen(naam, "r"); plaats = 0;
        while ($fscanf(f, "%d %d\n", token, w) == 2) begin wil = w != 0; een; end
        while (groei != 0 && plaats < max && beste != 0) begin token = beste; wil = 1; een; end
        $fclose(u); $finish;
    end
    task een; begin
        volg = 0; som = kl; start = 1; @(posedge clk); #1 start = 0;
        while (bezig) begin @(posedge clk); #1; end
        repeat (3) @(posedge clk); #1;
        if (wil && volg != VOCAB) $fdisplay(u, "%0d uitkomsten", volg);
        if (wil) $fdisplay(u, "beste %0d schaal %h", beste, sch); else $fdisplay(u, "stil");
        for (n = 0; n <= plaats; n = n + 1) $fdisplay(u, "score %h", k.aand.sg.d[0].g.r.m[n]);     // van de laatste kop in de laatste laag
        if (fout != 0) $fdisplay(u, "fout %b", fout);
        $display("plaats %0d token %0d klokslagen %0d beste %0d", plaats, token, kl - som, beste);
        plaats = plaats + 1;
    end endtask
endmodule
