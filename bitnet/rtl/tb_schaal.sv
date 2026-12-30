// tb_schaal.sv - trit_schaal los, 64 opdrachten achter elkaar, tegen de regels van ref_schaal.c (+in=bestand)
`timescale 1ns/1ps
`default_nettype none
module tb_schaal;
    reg clk = 0, rst = 1, l_we = 0, geef = 0;
    always #2.5 clk = !clk;
    reg  [3:0]   f [0:63], bi [0:63];
    reg  [35:0]  a [0:63], b [0:63], m [0:63], uit [0:63];
    reg  [55:0]  s [0:63];
    reg  [11:0]  n [0:63];
    integer      i, j, h, r, fout = 0, tel = 0;
    reg  [5:0]   nu, na, na2;
    reg  [8:0]   la, ca;
    reg  [35:0]  ld;
    wire         kan, vrij;
    wire [35:0]  cq;
    wire [26:0]  rr;
    wire signed [6:0] rk;
    wire [8:0]   aa = 9'd128 + 2 * nu, ab = 9'd129 + 2 * nu;
    wire [119:0] op = {59'd0, bi[nu][3:0], n[nu], 1'b0, nu[3:0], ab, aa, 3'd0, nu, 1'b0, f[nu], 8'd1};
    always @(posedge clk) begin na <= nu; na2 <= na; end                // som2 hoort bij klokslag 5; hier los per opdracht aangeboden
    reg  [5:0]   n3, n4;
    always @(posedge clk) begin n3 <= na2; n4 <= n3; end
    trit_schaal u(.clk(clk), .rst(rst), .go(geef && kan), .op(op), .kan(kan), .vrij(vrij), .lees(9'd128), .lees_open(), .mx_nu(m[nu]), .som2(s[n4]), .es(16'd0), .posk(16'd0), .h(), .h_som(32'd0), .h_ve(12'sd0),
        .c_ra(ca), .c_q(cq), .r_vak(ca[4:0]), .r_r(rr), .r_k(rk), .ks_we(), .vs_we(), .ks_wa(), .ks_d(), .l_we(l_we), .l_a(la), .l_d(ld), .uit_we(), .uit_a(), .uit_d());
    reg [1023:0] naam;
    initial begin
        r = $value$plusargs("in=%s", naam); h = $fopen(naam, "r"); nu = 0; ca = 0;
        repeat (3) @(posedge clk); #1 rst = 0;
        r = 8;
        while (r == 8) begin
            for (i = 0; i < 64 && r == 8; i = i + 1) r = $fscanf(h, "%h %h %h %h %h %h %h %h\n", f[i], a[i], b[i], m[i], s[i], n[i], bi[i], uit[i]);
            if (r == 8) begin
                l_we = 1; for (i = 0; i < 128; i = i + 1) begin la = 128 + i; ld = i % 2 ? b[i/2] : a[i/2]; @(posedge clk); #1; end
                l_we = 0; geef = 1; i = 0;
                while (i < 64) begin nu = i; #1; if (kan) i = i + 1; @(posedge clk); #1; end
                geef = 0; repeat (3) @(posedge clk); #1; while (!vrij) begin @(posedge clk); #1; end
                for (i = 0; i < 64; i = i + 1) begin
                    ca = f[i] == 10 ? i % 16 : i; repeat (3) @(posedge clk); #1;
                    // een vak voor de omkering wordt gedeeld door vier opdrachten: alleen de laatste is nog te lezen
                    j = i + 16; while (j < 64 && f[j] != 10) j = j + 16;
                    if (f[i] != 10 || j >= 64) begin
                        tel = tel + 1;
                        if ((f[i] == 10 ? {2'd0, rk, rr} : cq) !== uit[i]) begin fout = fout + 1; if (fout < 6) $display("FOUT soort %0d a %h b %h m %h n %h: %h %h in plaats van %h", f[i], a[i], b[i], m[i], n[i], cq, {rk, rr}, uit[i]); end
                    end
                end
            end
        end
        $display("%0d vergeleken, %0d fout", tel, fout); $finish;
    end
endmodule
