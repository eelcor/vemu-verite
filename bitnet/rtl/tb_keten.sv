// tb_keten.sv - de hele keten: gewichten in twee DDR4-kanalen (emif_snel.sv), langlezer2 en rekenrij met 8 banen van 32 bytes (1.280 eenheden).
// +map= met g, x en w zoals bij tb_rekenrij.sv, maar elke matrix heeft zijn eigen vector. De gewichten van matrix na matrix liggen achter elkaar in het geheugen.
// Uitvoer: U <nr> <rij> <masker> <laatste> <fout> <sommen>, en EIND met het aantal klokslagen en hoe vaak de rekenrij op gewichten wachtte.
`timescale 1ns/1ps
`default_nettype none
module tb_keten;
    parameter MAXKOL = 1536, MAXRIJ = 1536;
    localparam BANEN = 8, BYTES = 32, L = 5 * BYTES, GR = (MAXKOL + L - 1) / L, AG = $clog2(GR), BK = $clog2(MAXKOL + 1), BR = $clog2(MAXRIJ + 1), SB = $clog2(MAXKOL * 128 + 1) + 1;
    reg clk = 0, rst = 1, rn = 0; always #2.5 clk = !clk;
    wire [1:0] u_clk, u_rst_n, a_ready, a_rv, a_read; wire [49:0] a_addr; wire [13:0] a_burst; wire [1151:0] a_rdata;
    reg l_start = 0; reg [24:0] l_adr; reg [25:0] l_len; wire l_klaar, gew_geldig, half, laatste, pfout, gew_klaar; wire [2047:0] gew;
    langlezer2 lees (.clk(clk), .start(l_start), .start_adr(l_adr), .start_lengte(l_len), .start_blok(3'd5), .start_klaar(l_klaar), .uit_geldig(gew_geldig), .uit_half(half),
        .uit_laatste(laatste), .uit_fout(pfout), .uit(gew), .uit_klaar(gew_klaar), .*);
    genvar c;
    generate for (c = 0; c < 2; c = c + 1) begin : kan
        emif ddr (.global_reset_n(rn), .pll_ref_clk(1'b0), .oct_rzqin(1'b0), .mem_alert_n(1'b1), .emif_usr_clk(u_clk[c]), .emif_usr_reset_n(u_rst_n[c]), .amm_ready_0(a_ready[c]),
            .amm_read_0(a_read[c]), .amm_write_0(1'b0), .amm_address_0(a_addr[25*c +: 25]), .amm_readdata_0(a_rdata[576*c +: 576]), .amm_writedata_0(576'd0),
            .amm_burstcount_0(a_burst[7*c +: 7]), .amm_byteenable_0({72{1'b1}}), .amm_readdatavalid_0(a_rv[c]));
    end endgenerate
    reg x_we = 0, x_bank = 0, start = 0, start_bank = 0; reg [AG-1:0] x_adr; reg [8*L-1:0] x_data; reg [BR-1:0] start_rij; reg [BK-1:0] start_kol;
    wire [1:0] x_bezig; wire start_klaar, maat_fout, uit_geldig, uit_laatste, uit_fout; wire [SB*BANEN-1:0] uit_som; wire [BANEN-1:0] uit_masker; wire [BR-1:0] uit_rij;
    rekenrij #(.BANEN(BANEN), .BYTES(BYTES), .MAXKOL(MAXKOL), .MAXRIJ(MAXRIJ)) reken (.uit_klaar(1'b1), .*);
    reg [1023:0] map; reg [2047:0] w; reg [8*L-1:0] xv; integer f, fx, r, n = 0, m = 0, i, j, rij [0:255], kol [0:255], bank [0:255], nx, t0 = 0, klok = 0, wacht = 0, unr = 0, stil = 0, plek, pf = 0;
    reg aan = 0;
    function [575:0] pw(input [511:0] d); integer q; begin pw[511:0] = d; for (q = 0; q < 64; q = q + 1) pw[512 + q] = ^d[8*q +: 8]; end endfunction
    initial begin
        r = $value$plusargs("map=%s", map); #1;
        f = $fopen({map, "/w"}, "r"); i = 0;
        while ($fscanf(f, "%h", w) == 1) begin                      // woord van 256 bytes: onderste helft in kanaal 1
            kan[0].ddr.mem[i] = pw(w[511:0]); kan[0].ddr.mem[i+1] = pw(w[1023:512]); kan[1].ddr.mem[i] = pw(w[1535:1024]); kan[1].ddr.mem[i+1] = pw(w[2047:1536]); i = i + 2; end
        if (i > 65536) begin $display("X: past niet"); $finish(0); end
        f = $fopen({map, "/g"}, "r"); while ($fscanf(f, "%d %d %d %d", rij[n], kol[n], nx, bank[n]) == 4) n = n + 1;
        rn = 1; repeat (3) @(posedge clk); rst <= 0; wait (&u_rst_n); repeat (10) @(posedge clk); aan = 1;
        fork
            begin plek = 0;                                         // de lezer krijgt zijn opdrachten zo vroeg als hij wil
                for (j = 0; j < n; j = j + 1) begin
                    l_start <= 1; l_adr <= plek; l_len <= 2 * ((rij[j] + BANEN - 1) / BANEN) * ((kol[j] + L - 1) / L); @(posedge clk); while (!l_klaar) @(posedge clk);
                    plek = plek + 2 * ((rij[j] + BANEN - 1) / BANEN) * ((kol[j] + L - 1) / L); l_start <= 0; @(posedge clk); end
            end
            begin fx = $fopen({map, "/x"}, "r");
                for (m = 0; m < n; m = m + 1) begin
                    while (x_bezig[m & 1]) @(posedge clk);
                    for (i = 0; i < (kol[m] + L - 1) / L; i = i + 1) begin r = $fscanf(fx, "%h", xv); x_we <= 1; x_bank <= m; x_adr <= i; x_data <= xv; @(posedge clk); end
                    x_we <= 0; start <= 1; start_bank <= m; start_rij <= rij[m]; start_kol <= kol[m]; @(posedge clk); while (!start_klaar) @(posedge clk); start <= 0; @(posedge clk);
                end
            end
        join
    end
    always @(posedge clk) begin
        klok <= klok + 1; if (aan && gew_klaar && !gew_geldig) wacht = wacht + 1; if (t0 == 0 && gew_geldig && gew_klaar) t0 = klok;
        if (gew_geldig && gew_klaar && pfout) pf = pf + 1;
        stil = uit_geldig || !aan ? 0 : stil + 1;
        if (uit_geldig) begin $display("U %0d %0d %h %b %b %h", unr, uit_rij, uit_masker, uit_laatste, uit_fout, uit_som); if (uit_laatste) unr = unr + 1; end
        if (aan && unr == n || stil > 20000) begin $display("EIND %0d matrices, %0d klokslagen, %0d wachten, %0d pariteit, %0d paren over", unr, klok - t0, wacht, pf, lees.kan[0].lees.uit_geldig); $finish(0); end
    end
endmodule
`default_nettype wire
