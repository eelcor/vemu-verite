// tb_rv_brug.sv - rv_brug met drie willekeurige meesters tegen een rekenmodel: caches die regels lezen en schrijven, losse acties, PCI-kaart en eigen registers.
// Verschillende klokken, een geheugen dat soms wacht. Voor Icarus: tests/rv_test.py. Geen kern of driver nodig.
`timescale 1ns/1ps
module tb_rv_brug;
    parameter real PK = 3.3;
    reg clk = 0, g_clk = 0, rst = 1; always #(PK) clk = !clk; always #5 g_clk = !g_clk;
    integer fout = 0, n_f = 0, n_d = 0, n_w = 0, n_c = 0, n_p = 0, i, zaad = 7;
    function integer rnd(input integer n); rnd = $unsigned($random(zaad)) % n; endfunction
    reg f_ar = 0, f_rr = 0, d_ar = 0, d_rr = 0, d_aw = 0, d_w = 0, d_br = 0, c_ar = 0, c_rr = 0, c_aw = 0, c_br = 0; wire f_ok, d_ok, aw_ok, w_ok, c_ok, caw_ok, cw_ok, f_v, d_v, c_v, b_v, cb_v, f_l, d_l;
    reg [31:0] f_a = 0, d_a = 0, aw_a = 0, c_a = 0; reg [1:0] d_id = 0; wire [1:0] d_rid, b_id; reg [63:0] wd = 0, cwd = 0; reg [7:0] cstrb = 0; reg wl = 0; wire [63:0] rd, crd;
    wire g_req, g_we, b_req, b_we, b_io; wire [30:0] g_addr; wire [7:0] g_be; wire [63:0] g_wd; wire [31:2] b_addr; wire [3:0] b_be; wire [31:0] b_wd, gel, luid, ven; reg g_gnt = 0, g_rv = 0, b_ack = 0; reg [63:0] g_rd = 0; reg [31:0] b_rd = 0; reg t_v = 0; reg [7:0] t_d = 0; wire klaar; wire [7:0] post;
    rv_brug dut (.clk(clk), .rst(rst), .f_arvalid(f_ar), .f_araddr(f_a), .f_arlen(8'd7), .f_arready(f_ok), .f_rvalid(f_v), .f_rready(f_rr), .f_rlast(f_l),
        .d_arvalid(d_ar), .d_araddr(d_a), .d_arlen(8'd7), .d_arid(d_id), .d_arready(d_ok), .d_rvalid(d_v), .d_rready(d_rr), .d_rlast(d_l), .d_rid(d_rid),
        .d_awvalid(d_aw), .d_awaddr(aw_a), .d_awid(2'd2), .d_awready(aw_ok), .d_wvalid(d_w), .d_wdata(wd), .d_wstrb(8'hFF), .d_wlast(wl), .d_wready(w_ok), .d_bvalid(b_v), .d_bready(d_br), .d_bid(b_id),
        .c_arvalid(c_ar), .c_araddr(c_a), .c_arready(c_ok), .c_rvalid(c_v), .c_rready(c_rr), .c_awvalid(c_aw), .c_awaddr(c_a), .c_awready(caw_ok), .c_wvalid(c_aw), .c_wdata(cwd), .c_wstrb(cstrb), .c_wready(cw_ok), .c_bvalid(cb_v), .c_bready(c_br),
        .rdata(rd), .c_rdata(crd), .g_clk(g_clk), .g_rst(rst), .g_req(g_req), .g_we(g_we), .g_addr(g_addr), .g_be(g_be), .g_wd(g_wd), .g_gnt(g_gnt), .g_rv(g_rv), .g_rd(g_rd),
        .b_req(b_req), .bus_we(b_we), .bus_io(b_io), .bus_addr(b_addr), .bus_be(b_be), .bus_wd(b_wd), .b_ack(b_ack), .b_rd(b_rd), .t_v(t_v), .t_d(t_d), .stand(2'd1), .gel_n(gel), .gel_luid(luid), .venster(ven), .post(post), .klaar(klaar));
    // geheugen: 4 KB gecached op 0 en 4 KB los op 0F000000; antwoorden na 9 klokken, op volgorde
    reg [63:0] mem [0:1023], los [0:511], pij [0:8]; reg [8:0] pv = 0; reg [31:0] kaart [0:255], poort [0:63]; wire bovenaan = g_addr[30:20] == 11'h0F2; wire [9:0] gi = {bovenaan, g_addr[11:3]};
    always @(posedge g_clk) begin
        g_gnt <= rnd(4) != 0; pv <= {pv[7:0], g_req && g_gnt && !g_we}; pij[0] <= mem[gi]; for (i = 1; i < 9; i = i + 1) pij[i] <= pij[i - 1]; g_rv <= pv[8]; g_rd <= pij[8];
        if (g_req && g_gnt && g_we) for (i = 0; i < 8; i = i + 1) if (g_be[i]) mem[gi][8 * i +: 8] <= g_wd[8 * i +: 8];
        b_ack <= 0;
        if (b_req && !b_ack && rnd(3) == 0) begin b_ack <= 1; b_rd <= b_io ? poort[b_addr[7:2]] : kaart[b_addr[9:2]]; if (b_we) for (i = 0; i < 4; i = i + 1) if (b_be[i]) begin if (b_io) poort[b_addr[7:2]][8 * i +: 8] <= b_wd[8 * i +: 8]; else kaart[b_addr[9:2]][8 * i +: 8] <= b_wd[8 * i +: 8]; end end
        if (b_req && b_ack && !b_io && b_addr[31:16] != 16'h1234) begin fout = fout + 1; $display("FOUT adres op de bus %h", {b_addr, 2'b00}); end
    end
    // model aan de kant van de kern: instructies uit het derde kwart van de regels, gegevens uit de eerste helft; elke regel is van een meester
    reg [63:0] m_mem [0:511], m_los [0:511]; reg [31:0] m_kaart [0:255], m_poort [0:63]; integer j, k, r_f, r_d, r_w; reg stop = 0; reg [2:0] klaar_n = 0;
    // de cache: een regel lezen of wegschrijven; soms meteen teruglezen wat net weggeschreven is
    task d_lees(input integer l); integer q; begin d_ar <= 1; d_a <= 32'h80000000 + 64 * l; d_id <= l; @(posedge clk); while (!d_ok) @(posedge clk); d_ar <= 0; q = 0; while (q < 8) begin d_rr <= rnd(4) != 0; @(posedge clk); if (d_v && d_rr) begin
        if (rd !== m_mem[8 * l + q] || d_l !== (q == 7) || d_rid !== d_id) begin fout = fout + 1; $display("FOUT regel %0d woord %0d: %h, moet %h", l, q, rd, m_mem[8 * l + q]); end q = q + 1; end end d_rr <= 0; n_d = n_d + 1; end endtask
    task d_schrijf(input integer l); integer q; begin d_aw <= 1; aw_a <= 32'h80000000 + 64 * l; @(posedge clk); while (!aw_ok) @(posedge clk); d_aw <= 0;
        for (q = 0; q < 8; q = q + 1) begin while (rnd(4) == 0) @(posedge clk); wd <= {$random(zaad), $random(zaad)}; wl <= q == 7; d_w <= 1; @(posedge clk); while (!w_ok) @(posedge clk); m_mem[8 * l + q] = wd; d_w <= 0; end
        d_br <= 1; @(posedge clk); while (!b_v) @(posedge clk); if (b_id !== 2'd2) fout = fout + 1; d_br <= 0; n_w = n_w + 1; end endtask
    task c_schrijf(input [31:0] a, input [31:0] v, input [3:0] be); begin c_aw <= 1; c_a <= a; cwd <= {v, v}; cstrb <= a[2] ? {be, 4'd0} : {4'd0, be}; @(posedge clk); while (!caw_ok) @(posedge clk); c_aw <= 0; c_br <= 1; @(posedge clk); while (!cb_v) @(posedge clk); c_br <= 0; end endtask
    reg [31:0] cq; task c_lees(input [31:0] a); begin c_ar <= 1; c_a <= a; @(posedge clk); while (!c_ok) @(posedge clk); c_ar <= 0; c_rr <= 1; @(posedge clk); while (!c_v) @(posedge clk); cq = a[2] ? crd[63:32] : crd[31:0]; c_rr <= 0; end endtask
    task moet(input [31:0] a, input [31:0] v); begin c_lees(a); if (cq !== v) begin fout = fout + 1; $display("FOUT los %h: %h, moet %h", a, cq, v); end end endtask
    integer q_f, l_f, l_d, l_c, b; reg [31:0] v_c, us1; reg [3:0] be_c;
    initial begin
        for (j = 0; j < 512; j = j + 1) begin mem[j] = {$random(zaad), $random(zaad)}; m_mem[j] = mem[j]; mem[512 + j] = {$random(zaad), $random(zaad)}; m_los[j] = mem[512 + j]; end
        for (j = 0; j < 256; j = j + 1) begin kaart[j] = $random(zaad); m_kaart[j] = kaart[j]; end for (j = 0; j < 64; j = j + 1) begin poort[j] = j; m_poort[j] = j; end
        #200 @(posedge clk) rst <= 0; repeat (20) @(posedge clk);
        fork
            for (r_f = 0; r_f < 1500; r_f = r_f + 1) begin l_f = 32 + rnd(32); f_ar <= 1; f_a <= 32'h80000000 + 64 * l_f; @(posedge clk); while (!f_ok) @(posedge clk); f_ar <= 0; q_f = 0;
                while (q_f < 8) begin f_rr <= rnd(8) != 0; @(posedge clk); if (f_v && f_rr) begin if (rd !== m_mem[8 * l_f + q_f] || f_l !== (q_f == 7)) begin fout = fout + 1; $display("FOUT instructies %0d.%0d", l_f, q_f); end q_f = q_f + 1; end end f_rr <= 0; n_f = n_f + 1; end
            for (r_d = 0; r_d < 1200; r_d = r_d + 1) begin l_d = rnd(32); if (rnd(2)) d_schrijf(l_d); if (rnd(4) == 0) l_d = rnd(32); d_lees(l_d); end
            begin
                for (r_w = 0; r_w < 3000; r_w = r_w + 1) begin l_c = rnd(256); v_c = $random(zaad); be_c = rnd(3) ? 4'hF : rnd(15) + 1;
                    case (rnd(6))
                        0: begin c_schrijf(32'h11200000 + 4 * l_c, v_c, be_c); for (b = 0; b < 4; b = b + 1) if (be_c[b]) m_los[l_c / 2][32 * (l_c % 2) + 8 * b +: 8] = v_c[8 * b +: 8]; n_c = n_c + 1; end
                        1: moet(32'h11200000 + 4 * l_c, m_los[l_c / 2] >> 32 * (l_c % 2));
                        2: begin c_schrijf(32'h12340000 + 4 * l_c, v_c, be_c); for (b = 0; b < 4; b = b + 1) if (be_c[b]) m_kaart[l_c][8 * b +: 8] = v_c[8 * b +: 8]; n_p = n_p + 1; end
                        3: moet(32'h12340000 + 4 * l_c, m_kaart[l_c]);
                        4: begin l_c = l_c % 64; c_schrijf(32'h10000000 + 4 * l_c, v_c, 4'hF); m_poort[l_c] = v_c; end
                        5: moet(32'h10000000 + 4 * (l_c % 64), m_poort[l_c % 64]);
                    endcase end
                moet(32'h10010008, 32'h00000000 | (cq & 0)); c_lees(32'h10010000); us1 = cq; #20000 @(posedge clk) c_lees(32'h10010000); if (cq - us1 < 19 || cq - us1 > 22) begin fout = fout + 1; $display("FOUT klok: %0d us", cq - us1); end moet(32'h10010004, 0); moet(32'h10010018, 1);
            end
        join
        c_schrijf(32'h11000F00, 32'hCAFE1768, 15); #400 @(posedge clk); if (mem[480][31:0] !== 32'hCAFE1768) begin fout = fout + 1; $display("FOUT venster op de eerste MB"); end
        repeat (3) begin @(posedge g_clk); t_v <= 1; t_d <= 8'h1E + klaar_n; klaar_n = klaar_n + 1; @(posedge g_clk); t_v <= 0; end #200 @(posedge clk);
        moet(32'h10010008, 32'h8000001E); moet(32'h10010008, 32'h8000001F); moet(32'h10010008, 32'h80000020); c_lees(32'h10010008); if (cq[31]) fout = fout + 1;
        c_schrijf(32'h10010010, 77, 15); c_schrijf(32'h10010014, 66, 15); c_schrijf(32'h1001001C, 32'h00100025, 15); if (klaar) fout = fout + 1; c_schrijf(32'h1001000C, 3, 15); #300;
        if (gel != 77 || luid != 66 || ven != 32'h00100025 || !klaar || post != 3) begin fout = fout + 1; $display("FOUT registers"); end
        $display("%0d regels instructies, %0d gelezen, %0d geschreven, %0d los, %0d naar de kaart: %0d fouten", n_f, n_d, n_w, n_c, n_p, fout); $finish;
    end
    initial begin #20_000_000 $display("VAST: te lang, %0d %0d %0d", n_f, n_d, r_w); $finish; end
endmodule
