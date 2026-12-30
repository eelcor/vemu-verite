// tb_bord.sv - trit_1768.sv zoals de host hem ziet, via JTAG. Leest regels uit +f=: "o <op> <arg hex>", "f <bestand> <aantal>" (stroom van woorden van 64 bits),
// "w" (wacht tot rust), "s <nummer>" (toont een statuswoord), "r <adres hex> <aantal woorden>" (leest het geheugen).
`timescale 1ns/1ps
`default_nettype none
module tb_bord;
    parameter P = 8, BYTES = 7, KOPPEN = 3, LAGEN = 2, CTX = 40, VOCAB = 266, FFN = 52, WDIEP = 64, GDIEP = 64;
    reg clk = 0, tck = 0, tms = 1, tdi = 0; wire tdo; reg bitje; reg [63:0] st, d; integer k, r, f, g, a, i; reg [31:0] x; reg [7:0] c; reg [1023:0] naam;
    always #5 clk = !clk;
    trit_1768 #(.OPSTART(6), .P(P), .BYTES(BYTES), .KOPPEN(KOPPEN), .LAGEN(LAGEN), .CTX(CTX), .VOCAB(VOCAB), .FFN(FFN), .WDIEP(WDIEP), .GDIEP(GDIEP)) bord (.clk_u59(clk), .leds(),
        .altera_reserved_ntrst(1'b1), .altera_reserved_tck(tck), .altera_reserved_tms(tms), .altera_reserved_tdi(tdi), .altera_reserved_tdo(tdo));
    task tik(input m, input d); begin tms = m; tdi = d; #2 bitje = tdo; tck = 1; #2 tck = 0; end endtask
    task ir(input [9:0] v); begin tik(1,0); tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 10; k = k + 1) tik(k == 9, v[k]); tik(1,0); tik(0,0); end endtask
    task dr(input [63:0] v, output [63:0] y); begin tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 64; k = k + 1) begin tik(k == 63, v[k]); y[k] = bitje; end tik(1,0); tik(0,0); end endtask
    task doe(input [7:0] op, input [31:0] arg); begin ir(10'h00E); dr({24'd0, op, arg}, st); for (k = 0; k < 8; k = k + 1) tik(0,0); end endtask
    task lees(input [3:0] w); begin doe(6, w); dr(64'd0, st); end endtask
    function [63:0] draai(input [63:0] x); draai = {x[7:0], x[15:8], x[23:16], x[31:24], x[39:32], x[47:40], x[55:48], x[63:56]}; endfunction
    // n woorden in een scan, zoals kabel.h: het hoogste byte eerst, van elk byte bit 0 eerst
    task stroom(input integer g, n, input schrijf); begin
        ir(10'h00C); tik(1,0); tik(0,0); tik(0,0);
        for (i = 0; i < n; i = i + 1) begin
            if (schrijf) r = $fscanf(g, "%h\n", d); else d = 0;
            d = draai(d);
            for (k = 0; k < 64; k = k + 1) begin tik(i == n - 1 && k == 63, d[k]); st[k] = bitje; end
            if (!schrijf) $display("r %h", draai(st));
        end
        tik(1,0); tik(0,0); for (k = 0; k < 8; k = k + 1) tik(0,0);
    end endtask
    initial begin
        r = $value$plusargs("f=%s", naam); f = $fopen(naam, "r"); repeat (6) tik(1,0); tik(0,0); #2000;
        while ($fscanf(f, " %c", c) == 1) case (c)
            "o": begin r = $fscanf(f, "%d %h", a, x); doe(a, x); end
            "f": begin r = $fscanf(f, "%s %d", naam, a); g = $fopen(naam, "r"); doe(4, 0); stroom(g, a, 1); $fclose(g); end
            "w": begin a = 0; lees(1); while (st[28] && a < 20000) begin #2000; lees(1); a = a + 1; end if (st[28]) $display("HANGT"); end
            "s": begin r = $fscanf(f, "%d", a); lees(a); $display("s %0d %h", a, st); end
            "r": begin r = $fscanf(f, "%h %d", x, a); doe(1, x); stroom(0, a, 0); end
        endcase
        $display("EIND"); $finish(0);
    end
endmodule
`default_nettype wire
