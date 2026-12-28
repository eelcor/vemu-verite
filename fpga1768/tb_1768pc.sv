// tb_1768pc.sv - het bordontwerp met de pc erop (macro PC), zoals de host het ziet via JTAG. Voor Verilator, zie pc/bouw.sh.
// Zet de pc aan, wacht op beeld nummer +beeld, houdt hem daarna uit en leest dat beeld terug naar +uit=bestand.
`timescale 1ns/1ps
module tb_1768pc;
    reg clk = 0, tck = 0, tms = 1, tdi = 0;
    wire tdo;
    wire [8:0] leds;
    always #5 clk = !clk;
    verite_1768 #(.OPSTART(6), .LEDTIK(4), .VTIK(4000)) bord (.altera_reserved_ntrst(1'b1), .clk_u59(clk), .leds(leds), .altera_reserved_tck(tck), .altera_reserved_tms(tms), .altera_reserved_tdi(tdi), .altera_reserved_tdo(tdo)
`ifdef DDR4
        , .clk_y4(1'b0), .ddr_rzq(1'b0), .ddr_alert_n(1'b1), .clk_y3(1'b0), .ddr2_rzq(1'b0), .ddr2_alert_n(1'b1)
`endif
    );
    reg [1023:0] naam;
    integer i, k, f, wissels = 0, doel;
    reg [63:0] st, w;
    reg [31:0] vorig = 0;
    reg bitje;
    task tik(input a, input b); begin tms = a; tdi = b; #25 bitje = tdo; tck = 1; #25 tck = 0; end endtask
    task ir(input [9:0] x); begin tik(1,0); tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 10; k = k + 1) tik(k == 9, x[k]); tik(1,0); tik(0,0); end endtask
    task dr(input [63:0] x, output [63:0] y); begin tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 64; k = k + 1) begin tik(k == 63, x[k]); y[k] = bitje; end tik(1,0); tik(0,0); end endtask
    task doe(input [7:0] op, input [31:0] arg); begin ir(10'h00E); dr({24'd0, op, arg}, st); for (k = 0; k < 8; k = k + 1) tik(0,0); end endtask
    task lees_st(input [2:0] welk); begin doe(6, welk); dr(64'd0, st); end endtask
    function [63:0] draai(input [63:0] x); draai = {x[7:0], x[15:8], x[23:16], x[31:24], x[39:32], x[47:40], x[55:48], x[63:56]}; endfunction
    initial begin
        if (!$value$plusargs("beeld=%d", doel)) doel = 0;
        #14000;
        for (i = 0; i < 6; i = i + 1) tik(1,0);
        tik(0,0); lees_st(0); $display("naam %h", st);
        doe(3, 1);                                           // aan
        while (wissels <= doel) begin
            #2000 lees_st(6);
            if (st[63:32] != vorig) begin vorig = st[63:32]; $display("beeld %0d op %h na %0t, eip %h", wissels, vorig, $time, st[31:0]); wissels = wissels + 1; end
        end
        doe(3, 0); #2000 doe(1, vorig); ir(10'h00C); tik(1,0); tik(0,0); tik(0,0);
        if ($value$plusargs("uit=%s", naam)) begin
            f = $fopen(naam, "w");
            for (i = 0; i < 19200; i = i + 1) begin for (k = 0; k < 64; k = k + 1) begin tik(i == 19199 && k == 63, 0); w[k] = bitje; end $fwrite(f, "%h\n", draai(w)); end
            $fclose(f);
        end
        tik(1,0); tik(0,0); lees_st(5); $display("ddr %h, leds %b", st, leds);
        $finish;
    end
endmodule
