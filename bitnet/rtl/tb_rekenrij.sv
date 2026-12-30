// tb_rekenrij.sv - laat rekenrij.sv een lijst matrices uitrekenen. rekenrij_toets.py maakt de bestanden en vergelijkt de uitkomst met C.
// +map=<map> met g (per matrix: rij kol xwoorden bank; 0 xwoorden = de vector die al in de bank staat), x en w (hexwoorden op volgorde); +in=, +uit= en +xh=: kans in procenten dat er een klokslag wordt gehaperd; +max=: na zoveel klokslagen stoppen.
// Uitvoer: S <nr> <klokslag> bij een start, M bij een geweigerde start, U <nr> <klokslag> <rij> <masker> <laatste> <fout> <sommen> per groep rijen.
`default_nettype none
module tb_rekenrij;
    parameter BANEN = 4, BYTES = 13, MAXKOL = 1536, MAXRIJ = 1536, LOGF = 4;
    localparam L = 5 * BYTES, GR = (MAXKOL + L - 1) / L, AG = GR > 1 ? $clog2(GR) : 1;
    localparam BK = $clog2(MAXKOL + 1), BR = $clog2(MAXRIJ + 1), SB = $clog2(MAXKOL * 128 + 1) + 1;
    reg clk = 0, rst = 1;
    always #5 clk = ~clk;
    integer klok = 0;
    always @(posedge clk) klok <= klok + 1;

    reg  x_we = 0, x_bank = 0, start = 0, start_bank = 0, gew_geldig = 0, uit_klaar = 0;
    reg  [AG-1:0] x_adr = 0;
    reg  [8*L-1:0] x_data = 0;
    reg  [BR-1:0] start_rij = 0;
    reg  [BK-1:0] start_kol = 0;
    reg  [8*BYTES*BANEN-1:0] gew = 0;
    wire [1:0] x_bezig;
    wire start_klaar, maat_fout, gew_klaar, uit_geldig, uit_laatste, uit_fout;
    wire [SB*BANEN-1:0] uit_som;
    wire [BANEN-1:0] uit_masker;
    wire [BR-1:0] uit_rij;
    rekenrij #(.BANEN(BANEN), .BYTES(BYTES), .MAXKOL(MAXKOL), .MAXRIJ(MAXRIJ), .LOGF(LOGF)) dut(.*);

    reg [1023:0] map;
    reg [8*L-1:0] xv;
    integer fg, fx, fw, hin = 0, huit = 0, hx = 0, s1 = 1, s2 = 2, s3 = 3, r, nr = 0, bk, unr = 0, a, rijen, kolommen, nx, max = 20000000, stil = 0;
    reg klaar_g = 0, klaar_w = 0;
    initial begin
        if (!$value$plusargs("map=%s", map)) $finish(0);
        r = $value$plusargs("in=%d", hin); r = $value$plusargs("uit=%d", huit); r = $value$plusargs("xh=%d", hx); r = $value$plusargs("max=%d", max);
        fg = $fopen({map, "/g"}, "r"); fx = $fopen({map, "/x"}, "r"); fw = $fopen({map, "/w"}, "r");
        repeat (3) @(posedge clk); rst <= 0; @(posedge clk);
        while ($fscanf(fg, "%d %d %d %d", rijen, kolommen, nx, bk) == 4) begin
            for (a = 0; a < nx; a = a + 1) begin                    // vector in de vrije bank, terwijl de vorige matrix nog loopt
                while (x_bezig[bk] || $unsigned($random(s3)) % 100 < hx) @(posedge clk);
                x_we <= 1; x_bank <= bk; x_adr <= a; r = $fscanf(fx, "%h", xv); x_data <= xv;
                @(posedge clk); x_we <= 0; x_data <= {L{8'h5A}}; if (hx > 0) @(posedge clk);
            end
            start <= 1; start_bank <= bk; start_rij <= rijen; start_kol <= kolommen;
            @(posedge clk); while (!start_klaar) @(posedge clk);
            $display("S %0d %0d", nr, klok); start <= 0; start_bank <= ~start_bank; start_rij <= ~start_rij; start_kol <= ~start_kol;
            @(posedge clk); if (maat_fout) $display("M %0d", nr);
            nr = nr + 1;
        end
        klaar_g = 1;
    end

    // gewichten: een nieuw woord zodra het vorige weg is; tijdens haperen staat er rommel
    reg vol = 0;
    reg [8*BYTES*BANEN-1:0] volgend;
    initial begin
        wait (!rst);
        vol = $fscanf(fw, "%h", volgend) == 1;
        while (vol) begin
            if ($unsigned($random(s1)) % 100 < hin) begin gew_geldig <= 0; gew <= ~volgend; @(posedge clk); end
            else begin
                gew_geldig <= 1; gew <= volgend; @(posedge clk); while (!gew_klaar) @(posedge clk);
                vol = $fscanf(fw, "%h", volgend) == 1;
            end
        end
        gew_geldig <= 0; gew <= {BANEN*BYTES{8'hFF}}; klaar_w = 1;
    end

    // uitkomsten: een geweigerd antwoord moet blijven staan
    reg wacht = 0;
    reg [SB*BANEN-1:0] oud;
    always @(posedge clk) begin
        uit_klaar <= !rst && $unsigned($random(s2)) % 100 >= huit;
        if (!rst) begin
            if (^{uit_geldig, gew_klaar, start_klaar, x_bezig} === 1'bx) begin $display("X: onbekend stuursignaal"); $finish(0); end
            if (wacht && (!uit_geldig || uit_som !== oud)) $display("X: uitkomst bleef niet staan");
            wacht <= uit_geldig && !uit_klaar; oud <= uit_som;
            if (uit_geldig && uit_klaar) begin
                $display("U %0d %0d %0d %h %b %b %h", unr, klok, uit_rij, uit_masker, uit_laatste, uit_fout, uit_som);
                if (uit_laatste) unr = unr + 1;
            end
            stil = (uit_geldig || gew_geldig && gew_klaar || x_we || start) ? 0 : stil + 1;
            if (stil > 200) begin if (!klaar_g || !klaar_w) $display("X: blijft hangen"); $display("EIND %0d", klok); $finish(0); end
            if (klok > max) begin $display("X: duurt te lang"); $finish(0); end
        end
    end
endmodule
`default_nettype wire
