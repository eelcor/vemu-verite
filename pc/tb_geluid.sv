// tb_geluid.sv - geluid.sv los, zonder processor: poortopdrachten uit een bestand en een geheugen dat steeds anders lang wacht.
//   +in=bestand: regels "w poort waarde", "r poort masker waarde" (fout als het anders is), "p us" (wachten), "i n us" (wachten op n interrupts, met bevestigen)
//   +mem=hex: 1 MB geheugen vanaf 0     +uit=bestand: het geluid, 44100 paren van 16 bits per seconde
`timescale 1ns / 1ps
`default_nettype none
module tb_geluid #(parameter integer HZ = 57_000_000, TRAAG = 40) ();
    reg          clk = 0, a_clk = 0, rst_n = 0;
    always #(0.5e9 / HZ) clk = !clk;
    always #20.1 a_clk = !a_clk;
    reg  [15:0]  p = 0; reg p_rd = 0, p_wr = 0; reg [7:0] p_wd = 0; wire [7:0] q; wire mijn, i5, i7, i10, c_v, c_we, r_v, r_l; wire [31:0] c_a; wire [127:0] c_d; wire [15:0] c_m; wire [511:0] r_d;
    reg          spk = 0, c_rv = 0, neem = 0; reg [127:0] c_q = 0;
    reg  [7:0]   mem [0:1048575];
    integer      wacht = 0, k, fi, fu, a, b, c, n, fout = 0, ints = 0, regels = 0, luid = 0; reg [1023:0] naam; reg [7:0] soort; reg [7:0] lees; reg open = 0; reg [31:0] oa;
    wire         c_ok = c_v && !open && wacht == 0;
    geluid dut (.clk(clk), .rst_n(rst_n), .a_clk(a_clk), .hz(28'(HZ)), .p(p), .p_rd(p_rd), .p_wr(p_wr), .p_wd(p_wd), .mijn(mijn), .q(q), .irq5(i5), .irq7(i7), .irq10(i10), .luidspreker(spk),
        .c_valid(c_v), .c_write(c_we), .c_addr(c_a), .c_data(c_d), .c_mask(c_m), .c_ready(c_ok), .c_rv(c_rv), .c_rdata(c_q), .r_v(r_v), .r_luid(r_l), .r_d(r_d), .r_neem(neem));
    always @(posedge clk) begin
        c_rv <= 0; c_q <= {4{32'hDEADBEEF}};
        if (wacht != 0) wacht <= wacht - 1;
        if (c_ok) begin open <= 1; oa <= c_a; wacht <= $urandom % TRAAG;
            if (c_we) for (k = 0; k < 16; k = k + 1) if (c_m[k]) mem[{c_a[19:4], 4'(k)}] <= c_d[8 * k +: 8]; end
        else if (open && wacht == 0) begin open <= 0; c_rv <= 1; wacht <= $urandom % TRAAG; for (k = 0; k < 16; k = k + 1) c_q[8 * k +: 8] <= mem[{oa[19:4], 4'(k)}]; end
        neem <= r_v && !neem && $urandom % 8 == 0;
        if (r_v && neem) begin regels = regels + 1; luid = luid + 32'(r_l); for (k = 0; k < 64; k = k + 1) $fwrite(fu, "%c", r_d[8 * k +: 8]); end
    end
    task automatic poort(input integer x, input reg schrijf, input [7:0] w); begin
        @(posedge clk); p <= 16'(x); p_wd <= w; p_wr <= schrijf; p_rd <= !schrijf; @(posedge clk); p_wr <= 0; p_rd <= 0; #1 lees = q; repeat (3) @(posedge clk); end endtask     // de I/O-brug leest op dezelfde klok
    initial begin
        void'($value$plusargs("mem=%s", naam)); $readmemh(naam, mem);
        void'($value$plusargs("in=%s", naam)); fi = $fopen(naam, "r"); void'($value$plusargs("uit=%s", naam)); fu = $fopen(naam, "wb");
        repeat (200) @(posedge clk); rst_n <= 1; #20000;
        while ($fscanf(fi, " %c", soort) == 1) case (soort)
            "w": begin void'($fscanf(fi, "%h %h", a, b)); poort(a, 1, 8'(b)); #1000; end
            "r": begin void'($fscanf(fi, "%h %h %h", a, b, c)); poort(a, 0, 0); if ((lees & 8'(b)) != 8'(c) || !mijn) begin $display("FOUT poort %h: %h in plaats van %h", a, lees, c); fout = fout + 1; end #1000; end
            "p": begin void'($fscanf(fi, "%d", a)); repeat (a) #1000; end
            "s": begin void'($fscanf(fi, "%d", a)); spk <= 1'(a); end
            "i": begin void'($fscanf(fi, "%d %d", a, b)); n = 0; while (a > 0 && n < b) begin if (i5) begin a = a - 1; poort('h22E, 0, 0); poort('h22F, 0, 0); end #1000; n = n + 1; end
                if (a > 0) begin $display("FOUT interrupt blijft uit"); fout = fout + 1; end end
            default: begin $display("FOUT opdracht %c", soort); fout = fout + 1; end
        endcase
        #1000000; $display("KLAAR fouten=%0d regels=%0d luid=%0d", fout, regels, luid); $fclose(fu); $finish;
    end
endmodule
`default_nettype wire
