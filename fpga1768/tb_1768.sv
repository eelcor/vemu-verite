// tb_1768.sv - het bordontwerp zoals de host het ziet: laden, starten en teruglezen via JTAG.
// +ram=hex (64-bits woorden vanaf 0) +n=woorden +fifo=hex +nf=woorden +van=adres +m=woorden terug +uit=bestand
`timescale 1ns/1ps
module tb_1768;
    reg clk = 0, tck = 0, tms = 1, tdi = 0;
    wire tdo;
    wire [8:0] leds;
    always #5 clk = !clk;
    verite_1768 #(.OPSTART(6), .LEDTIK(4)) bord (.altera_reserved_ntrst(1'b1), .clk_u59(clk), .leds(leds), .altera_reserved_tck(tck), .altera_reserved_tms(tms), .altera_reserved_tdi(tdi), .altera_reserved_tdo(tdo)
`ifdef DDR4
        , .clk_y4(1'b0), .ddr_rzq(1'b0), .ddr_alert_n(1'b1), .clk_y3(1'b0), .ddr2_rzq(1'b0), .ddr2_alert_n(1'b1)
`endif
    );
    reg [63:0] ram [0:65535];
    reg [31:0] fifo [0:4095];
    reg [1023:0] naam;
    integer n, nf, m, i, k, f, n2;
    reg [31:0] van;
    reg [63:0] w, st;
    reg bitje;
    task tik(input a, input b); begin tms = a; tdi = b; #25 bitje = tdo; tck = 1; #25 tck = 0; end endtask   // TDO telt zoals hij vlak voor de stijgende flank is
    task ir(input [9:0] x); begin tik(1,0); tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 10; k = k + 1) tik(k == 9, x[k]); tik(1,0); tik(0,0); end endtask
    task dr(input [63:0] x, output [63:0] y); begin tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 64; k = k + 1) begin tik(k == 63, x[k]); y[k] = bitje; end tik(1,0); tik(0,0); end endtask
    task doe(input [7:0] op, input [31:0] arg); begin ir(10'h00E); dr({24'd0, op, arg}, st); for (k = 0; k < 8; k = k + 1) tik(0,0); end endtask
    task lees_st(input [2:0] welk); begin doe(6, welk); dr(64'd0, st); end endtask
    function [63:0] draai(input [63:0] x); draai = {x[7:0], x[15:8], x[23:16], x[31:24], x[39:32], x[47:40], x[55:48], x[63:56]}; endfunction
    reg [8:0] gebrand = 0, oud = 0;                          // welke leds zijn aan geweest, en ook weer uit
    always @(posedge clk) if (!bord.rst) begin oud <= oud | leds; gebrand <= gebrand | (oud & ~leds); end
    initial begin
        if (!$value$plusargs("n=%d", n)) n = 0;
        if (!$value$plusargs("nf=%d", nf)) nf = 0;
        if (!$value$plusargs("m=%d", m)) m = 0;
        if (!$value$plusargs("van=%h", van)) van = 0;
        if ($value$plusargs("ram=%s", naam)) $readmemh(naam, ram, 0, n - 1);
        if (nf > 0 && $value$plusargs("fifo=%s", naam)) $readmemh(naam, fifo, 0, nf - 1);
        #4000;
`ifdef DDR4
        #10000;                                              // rij van tags leegmaken en kalibreren
`endif
        for (i = 0; i < 6; i = i + 1) tik(1,0);
        tik(0,0);
        lees_st(0); $display("naam %h", st);
        doe(3, 1); for (i = 0; i < 3; i = i + 1) doe(5, 32'hBAD00000 + i);     // een vorige sessie mag geen woorden achterlaten
        doe(3, 0); doe(2, 0); ir(10'h00C);
        tik(1,0); tik(0,0); tik(0,0);                        // één lange DR-scan
        for (i = 0; i < n; i = i + 1) begin w = draai(ram[i]); for (k = 0; k < 64; k = k + 1) tik(i == n - 1 && k == 63, w[k]); end
        tik(1,0); tik(0,0); for (k = 0; k < 8; k = k + 1) tik(0,0);
`ifdef DDR4
        // kanaal 2: zelfde lage adressen als het programma in kanaal 1, met andere inhoud; allebei moeten blijven staan
        doe(2, 32'h80000F80); ir(10'h00C); tik(1,0); tik(0,0); tik(0,0);
        for (i = 0; i < 48; i = i + 1) begin w = draai(64'hC2A1_0000_5E3D_0000 + i * 64'h0001_0001_0001_0001); for (k = 0; k < 64; k = k + 1) tik(i == 47 && k == 63, w[k]); end
        tik(1,0); tik(0,0); for (k = 0; k < 8; k = k + 1) tik(0,0);
`endif
        doe(4, 0);
        if (nf > 1) begin
            ir(10'h00C); tik(1,0); tik(0,0); tik(0,0);
            for (i = 0; i < nf / 2; i = i + 1) begin w = draai({fifo[2 * i], fifo[2 * i + 1]}); for (k = 0; k < 64; k = k + 1) tik(i == nf / 2 - 1 && k == 63, w[k]); end
            tik(1,0); tik(0,0); for (k = 0; k < 8; k = k + 1) tik(0,0);
        end
        if (nf % 2) doe(5, fifo[nf - 1]);
        doe(3, 1);
        st = 0; for (i = 0; i < 20000 && !st[2]; i = i + 1) begin #5000; lees_st(3); end
        $display("stand %h", st);
        lees_st(1); $display("tijd %0d", st[31:0]);
        lees_st(5); $display("ddr %h", st);
        lees_st(2); $display("instructies %0d halt %h", st[63:32], st[23:0]);
        if ($value$plusargs("q=%s", naam)) begin             // het beeld op `van` laten comprimeren en de stroom teruglezen
            $readmemh(naam, fifo, 0, 128);                   // 128 kwantisatiewoorden en {stap, ny, nx}
            for (i = 0; i < 128; i = i + 1) doe(7, fifo[i]);
            doe(8, van); van = 32'h8000; doe(9, van); doe(10, fifo[128]);
            st = 1; while (st[0]) lees_st(4);
            $display("jpeg %0d vol %0d", st[63:32], st[1]); m = (st[63:32] + 7) / 8;
        end
`ifdef DDR4
        doe(1, 32'h80000F80); ir(10'h00C); tik(1,0); tik(0,0); tik(0,0); n2 = 0;
        for (i = 0; i < 48; i = i + 1) begin for (k = 0; k < 64; k = k + 1) begin tik(i == 47 && k == 63, 0); w[k] = bitje; end if (draai(w) === 64'hC2A1_0000_5E3D_0000 + i * 64'h0001_0001_0001_0001) n2 = n2 + 1; end
        tik(1,0); tik(0,0); lees_st(7); $display("kanaal2 %0d van 48 goed, stand %h", n2, st);
`endif
        doe(1, van); ir(10'h00C); tik(1,0); tik(0,0); tik(0,0);
        if ($value$plusargs("uit=%s", naam)) begin
            f = $fopen(naam, "w");
            for (i = 0; i < m; i = i + 1) begin for (k = 0; k < 64; k = k + 1) begin tik(i == m - 1 && k == 63, 0); w[k] = bitje; end $fwrite(f, "%h\n", draai(w)); end
            $fclose(f);
        end
        $display("leds %b", gebrand);
        $finish;
    end
endmodule
