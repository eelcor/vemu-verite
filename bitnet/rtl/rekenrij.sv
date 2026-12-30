// rekenrij.sv - ternaire rekenrij: een matrix van -1, 0 en +1 maal een vector van int8, bit voor bit gelijk aan maal() in bitnet/kern.c.
//
// - BANEN rijen van de matrix tegelijk, en per rij BYTES bytes van vijf gewichten per klokslag. Samen BANEN x BYTES x 5 eenheden.
//   Een matrix kost daardoor ceil(rij / BANEN) x ceil(kol / (5 x BYTES)) woorden, en een woord per klokslag.
// - Volgorde van de woorden: eerst alle kolomgroepen van rij 0 tot en met BANEN-1, dan die van de volgende BANEN rijen. In een woord staat
//   baan 0 onderaan; binnen een baan staat de laagste kolom in de laagste byte en daar in het laagste cijfer (grondtal 3, cijfer = gewicht + 1).
//   De bytes zijn dezelfde als in het .trit-bestand, alleen anders gelegd; zie bitnet/README.md.
// - De maten staan bij start en mogen per matrix anders zijn. Wat voorbij de laatste kolom of rij staat telt niet mee, wat er ook staat.
// - Bytes 243 tot 255 bestaan niet: zo'n byte telt als vijf nullen en uit_fout staat aan bij de rijen waar hij in zat (trit.c weigert ze bij het laden).
// - De som is zo breed als nodig is voor MAXKOL x 128 en wordt nergens afgekapt. x = -128 mag, al komt die waarde in kern.c niet voor.
// - De pijplijn staat nooit stil. In plaats daarvan gaat er pas een woord in als er straks plaats is voor de uitkomst (2^LOGF groepen).
//   LOGF moet zo groot zijn dat 2^LOGF >= vertraging, anders blijft alles goed maar loopt hij niet elke klokslag.
`default_nettype none

// Een baan: vijf keuzes per byte, optelboom, som per rij. Uitkomst 3 + K klokslagen na het woord, met K = ceil(log2(5 x BYTES)).
module rekenbaan #(parameter BYTES = 13, SB = 19) (
    input  wire                 clk,
    input  wire [BYTES-1:0]     aan,                        // deze rij bestaat
    input  wire [8*BYTES-1:0]   w,                          // klokslag 0
    input  wire [5*BYTES-1:0]   m,                          // klokslag 0: deze kolom bestaat
    input  wire [40*BYTES-1:0]  x,                          // klokslag 1
    input  wire                 tel, eerste,                // bij de uitkomst van de boom
    output reg  [SB-1:0]        som,
    output reg                  mis                         // klokslag 1: ongeldige byte gezien
);
    localparam L = 5 * BYTES, K = $clog2(L);
    // ------------------------------------------------------------ byte naar vijf keer (min, kies)
    // Het masker zit hier en niet verderop: een kale tabel met een register erachter wordt bij synthese een blok-RAM per byte (gezien met Yosys).
    function automatic [2559:0] maak_tabel(input integer leeg);
        integer v, i, r;
        begin
            maak_tabel = 0;
            for (v = 0; v < 243; v = v + 1) begin
                r = v;
                for (i = 0; i < 5; i = i + 1) begin
                    maak_tabel[10*v + 2*i]     = r % 3 != 1;
                    maak_tabel[10*v + 2*i + 1] = r % 3 == 0;
                    r = r / 3;
                end
            end
        end
    endfunction
    localparam [2559:0] TABEL = maak_tabel(0);
    reg  [L-1:0] kies, min;
    wire [BYTES-1:0] fout;
    genvar b, i, k;
    generate for (b = 0; b < BYTES; b = b + 1) begin : by
        wire [7:0] v = w[8*b +: 8];
        wire [9:0] t = TABEL[10*v +: 10];
        assign fout[b] = v > 8'd242 && m[5*b +: 5] != 0;
        for (i = 0; i < 5; i = i + 1) begin : tr
            always @(posedge clk) begin
                kies[5*b + i] <= t[2*i]     && m[5*b + i] && aan[b];
                min [5*b + i] <= t[2*i + 1] && m[5*b + i] && aan[b];
            end
        end
    end endgenerate
    always @(posedge clk) mis <= (aan & fout) != 0;

    // ------------------------------------------------------------ optelboom
    // -x = ~x + 1. Die enen gaan als overdracht de optellers in: elke opteller neemt er een mee en geeft er een door (r), de laatste gaat in de som.
    wire [8*L-1:0] blad;
    generate for (i = 0; i < L; i = i + 1) begin : bl
        assign blad[8*i +: 8] = (x[8*i +: 8] & {8{kies[i]}}) ^ {8{min[i]}};
    end
    for (k = 1; k <= K; k = k + 1) begin : laag
        localparam N = (L + (1 << k) - 1) >> k, V = (L + (1 << (k-1)) - 1) >> (k-1), W = 8 + k;
        wire [V*(W-1)-1:0] vs;
        wire [V-1:0]       vr;
        reg  [N*W-1:0]     s;
        reg  [N-1:0]       r;
        if (k == 1) begin : in assign vs = blad; assign vr = min; end
        else        begin : in assign vs = laag[k-1].s; assign vr = laag[k-1].r; end
        for (i = 0; i < N; i = i + 1) begin : op
            wire [W-1:0] a = {vs[2*i*(W-1) + W-2], vs[2*i*(W-1) +: W-1]};
            if (2*i + 1 < V) begin : twee
                wire [W-1:0] c = {vs[(2*i+1)*(W-1) + W-2], vs[(2*i+1)*(W-1) +: W-1]};
                always @(posedge clk) begin s[i*W +: W] <= a + c + {{(W-1){1'b0}}, vr[2*i]}; r[i] <= vr[2*i + 1]; end
            end else begin : een
                always @(posedge clk) begin s[i*W +: W] <= a; r[i] <= vr[2*i]; end
            end
        end
    end endgenerate
    wire signed [7+K:0]  top = laag[K].s;
    wire signed [SB-1:0] erbij = top;
    always @(posedge clk) if (tel) som <= (eerste ? {SB{1'b0}} : som) + erbij + {{(SB-1){1'b0}}, laag[K].r};
endmodule

module rekenrij #(parameter BANEN = 4, BYTES = 13, MAXKOL = 1536, MAXRIJ = 1536, LOGF = 4,
    parameter L  = 5 * BYTES,                               // hieronder: afgeleid, niet zelf zetten
    parameter GR = (MAXKOL + L - 1) / L,
    parameter AG = GR > 1 ? $clog2(GR) : 1,
    parameter BK = $clog2(MAXKOL + 1),
    parameter BR = $clog2(MAXRIJ + 1),
    parameter SB = $clog2(MAXKOL * 128 + 1) + 1
) (
    input  wire                 clk, rst,
    // de vector: twee banken, zodat de volgende al geladen kan worden. Niet schrijven in een bank die bezig is.
    input  wire                 x_we, x_bank,
    input  wire [AG-1:0]        x_adr,                      // kolomgroep: kolom x_adr x L en verder
    input  wire [8*L-1:0]       x_data,
    output wire [1:0]           x_bezig,
    // een matrix; mag zodra start_klaar, ook als er nog uitkomsten onderweg zijn
    input  wire                 start, start_bank,
    input  wire [BR-1:0]        start_rij,
    input  wire [BK-1:0]        start_kol,
    output wire                 start_klaar,
    output reg                  maat_fout,                  // laatste start had een maat van 0 of te groot en is niet uitgevoerd
    // gewichten
    input  wire                 gew_geldig,
    input  wire [8*BYTES*BANEN-1:0] gew,
    output wire                 gew_klaar,
    // uitkomsten: BANEN rijen tegelijk, vanaf rij uit_rij; blijven staan tot uit_klaar
    output wire                 uit_geldig,
    output wire [SB*BANEN-1:0]  uit_som,
    output wire [BANEN-1:0]     uit_masker,                 // welke banen een echte rij zijn; de andere geven 0
    output wire [BR-1:0]        uit_rij,
    output wire                 uit_laatste, uit_fout,
    input  wire                 uit_klaar
);
    localparam K = $clog2(L), DIEP = 1 << LOGF;
    genvar g;
    integer j;

    // ------------------------------------------------------------ teller
    reg             laadt, bank;
    reg  [BR-1:0]   rij, rest_rij;
    reg  [BK-1:0]   kol, rest_kol;
    reg  [AG-1:0]   groep;
    reg  [LOGF:0]   onderweg;                               // groepen rijen die een plaats in de uitvoerrij hebben
    wire            kol_l = rest_kol <= L, rij_l = rest_rij <= BANEN;
    assign          gew_klaar   = laadt && !onderweg[LOGF];
    assign          start_klaar = !laadt;
    wire            neem = gew_geldig && gew_klaar, sluit = neem && kol_l, pak = uit_geldig && uit_klaar;
    wire            goed = start_rij != 0 && start_kol != 0 && start_rij <= MAXRIJ && start_kol <= MAXKOL;
    wire [L-1:0]     kolmasker;
    wire [BANEN-1:0] rijmasker;
    generate
        for (g = 0; g < L; g = g + 1)     begin : km assign kolmasker[g] = rest_kol > g; end
        for (g = 0; g < BANEN; g = g + 1) begin : rm assign rijmasker[g] = rest_rij > g; end
    endgenerate
    always @(posedge clk) begin
        if (rst) begin laadt <= 0; onderweg <= 0; maat_fout <= 0; end
        else begin
            onderweg <= onderweg + {{LOGF{1'b0}}, sluit} - {{LOGF{1'b0}}, pak};
            if (start && start_klaar) begin laadt <= goed; maat_fout <= !goed; end
            else if (sluit && rij_l) laadt <= 0;
        end
        if (start && start_klaar) begin
            bank <= start_bank; rij <= 0; rest_rij <= start_rij; kol <= start_kol; rest_kol <= start_kol; groep <= 0;
        end else if (sluit) begin
            rij <= rij + BANEN; rest_rij <= rest_rij - BANEN; rest_kol <= kol; groep <= 0;
        end else if (neem) begin
            rest_kol <= rest_kol - L; groep <= groep + 1'b1;
        end
    end

    // ------------------------------------------------------------ klokslag 0 en 1: woord, maskers en vector
    reg  [8*BYTES*BANEN-1:0] w0;
    reg  [L-1:0]     m0;
    (* preserve, dont_merge *) reg [BANEN*BYTES-1:0] aan0;  // per byte een eigen kopie: een sein per baan moest naar 260 registers
    reg  [AG:0]      adr0;
    reg  [K+2:0]     pv, pe, pl;                            // geldig, eerste en laatste groep van een rij, per klokslag
    reg  [8*L-1:0]   xmem [0:(2 << AG) - 1];
    reg  [8*L-1:0]   x1;
    always @(posedge clk) begin
        w0 <= gew; m0 <= kolmasker; for (j = 0; j < BANEN; j = j + 1) aan0[BYTES*j +: BYTES] <= {BYTES{rijmasker[j]}}; adr0 <= {bank, groep};
        pe <= {pe[K+1:0], groep == 0}; pl <= {pl[K+1:0], kol_l};
        if (rst) pv <= 0; else pv <= {pv[K+1:0], neem};
        if (x_we) xmem[{x_bank, x_adr}] <= x_data;
        x1 <= xmem[adr0];
    end
    assign x_bezig = {(laadt && bank) || (pv[0] && adr0[AG]), (laadt && !bank) || (pv[0] && !adr0[AG])};

    // ------------------------------------------------------------ banen
    wire [SB*BANEN-1:0] som;
    wire [BANEN-1:0]    mis;
    generate for (g = 0; g < BANEN; g = g + 1) begin : ba
        rekenbaan #(.BYTES(BYTES), .SB(SB)) baan(.clk(clk), .aan(aan0[BYTES*g +: BYTES]), .w(w0[8*BYTES*g +: 8*BYTES]), .m(m0), .x(x1),
            .tel(pv[K+1]), .eerste(pe[K+1]), .som(som[SB*g +: SB]), .mis(mis[g]));
    end endgenerate
    reg  [K+1:2] pf;                                        // ongeldige byte, loopt mee met de boom
    reg          fout;
    always @(posedge clk) begin
        pf <= {pf[K:2], mis != 0};
        if (pv[K+1]) fout <= (!pe[K+1] && fout) || pf[K+1];
    end

    // ------------------------------------------------------------ uitvoerrij; nummer en masker gaan er bij het laatste woord al in
    reg  [SB*BANEN:0]       somrij [0:DIEP-1];
    reg  [BR+BANEN:0]       kenrij [0:DIEP-1];
    reg  [LOGF-1:0]         kp, wp, rp;
    reg  [LOGF:0]           aantal;
    wire                    zet = pv[K+2] && pl[K+2];
    assign uit_geldig = aantal != 0;
    assign {uit_fout, uit_som} = somrij[rp];
    assign {uit_laatste, uit_masker, uit_rij} = kenrij[rp];
    always @(posedge clk) begin
        if (sluit) kenrij[kp] <= {rij_l, rijmasker, rij};
        if (zet)   somrij[wp] <= {fout, som};
        if (rst) begin kp <= 0; wp <= 0; rp <= 0; aantal <= 0; end
        else begin
            if (sluit) kp <= kp + 1'b1;
            if (zet)   wp <= wp + 1'b1;
            if (pak)   rp <= rp + 1'b1;
            aantal <= aantal + {{LOGF{1'b0}}, zet} - {{LOGF{1'b0}}, pak};
        end
    end
endmodule
`default_nettype wire
