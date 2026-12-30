// tb_meting.sv - meting_1768.sv zoals de host hem ziet, via JTAG. Leest regels uit +f=: "o <op> <arg hex>", "w" (wacht tot rust), "s" (toont alle statuswoorden),
// "k <kanaal> <woord> <bit>" zet een bit om in het geheugen.
`timescale 1ns/1ps
`default_nettype none
module tb_meting;
    reg clk = 0, tck = 0, tms = 1, tdi = 0; wire tdo; reg bitje; reg [63:0] st; integer k, r, f, a, b; reg [31:0] x; reg [7:0] c; reg [1023:0] naam;
    always #5 clk = !clk;
    meting_1768 #(.OPSTART(6)) bord (.clk_u59(clk), .altera_reserved_ntrst(1'b1), .altera_reserved_tck(tck), .altera_reserved_tms(tms), .altera_reserved_tdi(tdi), .altera_reserved_tdo(tdo),
        .clk_y4(1'b0), .ddr_rzq(1'b0), .ddr_alert_n(1'b1), .clk_y3(1'b0), .ddr2_rzq(1'b0), .ddr2_alert_n(1'b1));
    task tik(input m, input d); begin tms = m; tdi = d; #25 bitje = tdo; tck = 1; #25 tck = 0; end endtask
    task ir(input [9:0] v); begin tik(1,0); tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 10; k = k + 1) tik(k == 9, v[k]); tik(1,0); tik(0,0); end endtask
    task dr(input [63:0] v, output [63:0] y); begin tik(1,0); tik(0,0); tik(0,0); for (k = 0; k < 64; k = k + 1) begin tik(k == 63, v[k]); y[k] = bitje; end tik(1,0); tik(0,0); end endtask
    task doe(input [7:0] op, input [31:0] arg); begin ir(10'h00E); dr({24'd0, op, arg}, st); for (k = 0; k < 8; k = k + 1) tik(0,0); end endtask
    task lees(input [3:0] w); begin doe(6, w); dr(64'd0, st); end endtask
    initial begin
        r = $value$plusargs("f=%s", naam); f = $fopen(naam, "r"); repeat (6) tik(1,0); tik(0,0); #2000;
        while ($fscanf(f, " %c", c) == 1) case (c)
            "o": begin r = $fscanf(f, "%d %h", a, x); doe(a, x); end
            "w": begin a = 0; lees(1); while (st[1:0] != 0 && a < 400) begin #1000; lees(1); a = a + 1; end if (st[1:0] != 0) $display("HANGT"); end
            "s": for (a = 0; a < 11; a = a + 1) begin lees(a); $display("st %0d %h", a, st); end
            "k": begin r = $fscanf(f, "%d %d %d", a, b, x); if (a == 1) bord.k1.ddr.mem[b][x] = !bord.k1.ddr.mem[b][x]; else bord.k2.ddr.mem[b][x] = !bord.k2.ddr.mem[b][x]; end
        endcase
        $display("EIND"); $finish(0);
    end
endmodule
`default_nettype wire
