// trit_1768.sv - het taalmodel trit op de Catapult 1768: het model en een begin komen over de JTAG-kabel, daarna schrijft de kaart zelf door.
// Bediening met fpga1768/jtag_brug.sv en bitnet/trit1768.py. Alles behalve de kabel loopt op de klok uit de PLL (bitnet/bord_quartus.py).
//
// Opdrachten:  20 vak voor de laadstroom   21 een token van het begin: {plek[8:0], token[15:0]}   22 instellen: {alles, door, 5'b0, max[8:0], 7'b0, begin[8:0]}
//              23 schrijven, met het eindtoken   24 stoppen na dit token   25 tellers van het laden op nul
//   alles: ook uitkomsten voor de tokens van het begin; door: niet stoppen bij het eindtoken; max: hoeveel tokens er hooguit ingaan
// Laadstroom (opdracht 4 van de brug): per woord {rij[15:0], deel[7:0], gegevens[39:0]}. Adres en gegevens staan ver voor en na het schrijfsein stil, want die
// paden mogen vier klokslagen duren. Het sein is een klokslag of acht hoog; vaker hetzelfde schrijven kan geen kwaad.
// Status:  0 naam   1 {klokslagen sinds het begin, fout[2:0], loopt, 3'b0, tokens klaar[8:0], beste[15:0]}   2 {woorden geladen, CTX, VOCAB}   3 controlegetal van het laden   4 klok in kHz
// Geheugen (lezen over USER0): per token 16 bytes: {fout[2:0], 13'b0, beste[15:0], klokslagen[31:0]} en het controlegetal h over alle uitkomsten:
//   h = 0; per woord h = draai1(h) ^ {nummer[15:0], uitkomst[47:0]}; ten slotte h = draai1(h) ^ schaal[35:0]
`default_nettype none
module trit_1768 #(parameter OPSTART = 16, P = 32, BYTES = 26, KOPPEN = 6, LAGEN = 8, CTX = 256, VOCAB = 4096, FFN = 1536, WDIEP = 3411, GDIEP = 673, KHZ = 200000) (
    input  wire         clk_u59,                                 // 100 MHz
    output reg   [8:0]  leds,
    input  wire         altera_reserved_tck, altera_reserved_tms, altera_reserved_tdi, altera_reserved_ntrst,
    output wire         altera_reserved_tdo
);
    wire tck, tms, tdi, tdo, clk, vast;
`ifdef QUARTUS
    twentynm_jtag tap (.tck(altera_reserved_tck), .tms(altera_reserved_tms), .tdi(altera_reserved_tdi), .tdo(altera_reserved_tdo), .ntrst(altera_reserved_ntrst),
        .tdouser(tdo), .tckutap(tck), .tmsutap(tms), .tdiutap(tdi));
    reg [7:0] p_tel = 0; reg p_rst = 1;                         // Quartus eist een echte reset op de PLL: 2,5 us na het laden
    always @(posedge clk_u59) begin if (!(&p_tel)) p_tel <= p_tel + 8'd1; p_rst <= !(&p_tel); end
    trit_pll pll (.rst(p_rst), .refclk(clk_u59), .locked(vast), .outclk_0(clk));
`else
    assign {tck, tms, tdi, altera_reserved_tdo} = {altera_reserved_tck, altera_reserved_tms, altera_reserved_tdi, tdo};
    reg s_clk = 0; always #2.5 s_clk = !s_clk;
    assign clk = s_clk, vast = 1'b1;
`endif
    reg  [OPSTART-1:0] op_start = 0;
    reg  [1:0]  vq = 0;
    reg         rst = 1, k_rst = 1;
    always @(posedge clk) begin
        vq <= {vq[0], vast}; if (!vq[1]) op_start <= 0; else if (!(&op_start)) op_start <= op_start + 1'b1;
        rst <= !(&op_start); k_rst <= rst;
    end

    wire        op_v, j_req, j_we, q_v;
    wire [7:0]  op;
    wire [31:0] arg, j_addr;
    wire [63:0] q_d;
    reg  [63:0] status;
    wire [63:0] j_q;
    reg  [2:0]  j_rv = 0;
    jtag_brug brug (.tck(tck), .tms(tms), .tdi(tdi), .tdo(tdo), .clk(clk), .rst(rst), .op_v(op_v), .op(op), .arg(arg), .status(status), .m_req(j_req), .m_we(j_we), .m_addr(j_addr), .m_wdata(),
        .m_gnt(1'b1), .m_rv(j_rv[2]), .m_rdata(j_q), .q_v(q_v), .q_d(q_d));

    // ------------------------------------------------------------ laden
    (* preserve, dont_merge, noprune *) reg [68:0] laad_q = 0;   // {schrijfsein, vak, rij, deel, gegevens}; naar de kern vier klokslagen de tijd
    reg  [3:0]  vak = 0;
    reg  [4:0]  l_tel = 0;
    reg  [31:0] geladen = 0;
    reg  [63:0] l_h = 0;
    always @(posedge clk) begin
        if (q_v) begin laad_q[67:0] <= {vak, q_d}; l_tel <= 5'd1; geladen <= geladen + 1'b1; l_h <= {l_h[62:0], l_h[63]} ^ q_d; end
        else if (l_tel != 0) l_tel <= l_tel + 5'd1;
        laad_q[68] <= l_tel[4:3] == 2'b01 && !q_v && !rst;       // klokslag 8 tot en met 15; daarna nog 16 klokslagen rust
        if (op_v && op == 8'd20) vak <= arg[3:0];
        if (op_v && op == 8'd25) begin geladen <= 0; l_h <= 0; end
    end

    // ------------------------------------------------------------ de kern
    reg         start = 0, wil = 0;
    reg  [15:0] token = 0;
    reg  [8:0]  n = 0;                                          // het token dat nu gaat
    wire        bezig, uit_v;
    wire [15:0] uit_i, beste;
    wire signed [47:0] uit_l;
    wire [35:0] schaal;
    wire [2:0]  fout;
    trit_kern #(.P(P), .BYTES(BYTES), .KOPPEN(KOPPEN), .LAGEN(LAGEN), .CTX(CTX), .VOCAB(VOCAB), .FFN(FFN), .WDIEP(WDIEP), .GDIEP(GDIEP)) k(.clk(clk), .rst(k_rst),
        .l_we(laad_q[68]), .l_vak(laad_q[67:64]), .l_rij(laad_q[63:48]), .l_deel(laad_q[47:40]), .l_d(laad_q[39:0]),
        .start(start), .wil_uit(wil), .token(token), .plaats({7'd0, n}), .bezig(bezig), .uit_v(uit_v), .uit_i(uit_i), .uit_l(uit_l), .beste(beste), .uit_schaal(schaal), .fout(fout));

    // ------------------------------------------------------------ schrijven
    localparam RUST = 0, HAAL = 1, GA = 2, LOOPT = 3, NA = 4, BEWAAR = 5, VERDER = 6;
    wire [15:0] b_q;
    reg  [15:0] eind = 0, vorige = 0;
    reg  [8:0]  n_beg = 0, n_max = 0;
    reg         alles = 0, door = 0, stop = 0;
    reg  [2:0]  st = RUST;
    reg  [3:0]  tel = 0;
    reg  [31:0] tijd = 0, duur = 0;
    reg  [63:0] h = 0, uq = 0, r_d;
    reg         uv = 0, r_we = 0;
    reg  [9:0]  r_a, j_a;
    wire [8:0]  n1 = n + 9'd1;
    // het begin en de uitslagen; als losse arrays in dit blok maakte Quartus er 65.000 registers van
    geh_diep #(.DIEP(512), .W(16), .A(9)) beg(.clk(clk), .en(1'b1), .ra(n), .q(b_q), .we(op_v && op == 8'd21), .wa(arg[24:16]), .wd(arg[15:0]));
    geh_diep #(.DIEP(1024), .W(64), .A(10)) res(.clk(clk), .en(1'b1), .ra(j_a), .q(j_q), .we(r_we), .wa(r_a), .wd(r_d));
    always @(posedge clk) begin
        j_a <= j_addr[12:3]; j_rv <= {j_rv[1:0], j_req && !j_we};
        uv <= uit_v; uq <= {uit_i, uit_l};
        if (st == GA) h <= 0; else if (uv) h <= {h[62:0], h[63]} ^ uq;
        r_we <= 0; start <= 0; tel <= tel + 4'd1; duur <= duur + 1'b1;
        if (st != RUST) tijd <= tijd + 1'b1;
        if (op_v && op == 8'd24) stop <= 1;
        case (st)
            RUST: if (op_v) case (op)
                8'd22: begin {alles, door} <= arg[31:30]; n_max <= arg[24:16]; n_beg <= arg[8:0]; end
                8'd23: if (n_beg != 0 && n_max != 0) begin eind <= arg[15:0]; n <= 0; tijd <= 0; stop <= 0; tel <= 0; st <= HAAL; end
                default: ;
            endcase
            HAAL: if (tel[2]) begin token <= n < n_beg ? b_q : vorige; wil <= alles || n1 >= n_beg; st <= GA; end
            GA: begin start <= 1; duur <= 0; tel <= 0; st <= LOOPT; end
            LOOPT: if (tel < 4'd6) begin end                    // bezig komt pas na start op
                else if (bezig) tel <= 4'd6;
                else begin tel <= 0; r_d <= {fout, 13'd0, wil ? beste : 16'd0, duur}; st <= NA; end
            NA: if (tel[3]) begin                                // de laatste uitkomst is binnen, beste en de schaal staan vast
                r_we <= 1; r_a <= {n, 1'b0}; r_d[60:48] <= 0; r_d[63:61] <= fout; r_d[47:32] <= wil ? beste : 16'd0; vorige <= beste; st <= BEWAAR; end
            BEWAAR: begin r_we <= 1; r_a <= {n, 1'b1}; r_d <= {h[62:0], h[63]} ^ {28'd0, schaal}; st <= VERDER; end
            VERDER: begin
                n <= n1; tel <= 0;
                st <= stop || n1 == n_max || n1 == CTX || (n1 >= n_beg && vorige == eind && !door) ? RUST : HAAL;
            end
            default: st <= RUST;
        endcase
        if (rst) begin st <= RUST; n <= 0; end
    end

    reg  [3:0]  kies = 0;
    always @(posedge clk) begin
        if (op_v && op == 8'd6) kies <= arg[3:0];
        case (kies)
            4'd0: status <= 64'h5452_4954_3137_3638;             // TRIT1768
            4'd1: status <= {tijd, fout, st != RUST, 3'd0, n, vorige};
            4'd2: status <= {geladen, 16'(CTX), 16'(VOCAB)};
            4'd3: status <= l_h;
            4'd4: status <= {32'd0, 32'(KHZ)};
            default: status <= 0;
        endcase
        leds <= {fout != 0, st != RUST, l_tel != 0, n[4:0], vast};
    end
endmodule
`default_nettype wire
