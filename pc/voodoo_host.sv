// voodoo_host.sv - alles rond een Voodoo 1 (zSST, niet meegeleverd): PCI-configuratie, venster van 16 MB, geheugenbrug, beeldstraal en beeldwissel.
//
// Drie dingen in twee klokken. clk is die van de bus en het geheugen (100 MHz), v_clk die van de Voodoo (los daarvan, 50 tot 66 MHz):
//   bus      apparaat SLOT op bus 0; hij deelt de bus met de Vérité. mijn = 1: deze opdracht is voor hem, de ander moet hem dan niet zien.
//            CF8 schrijven leest hij alleen mee. Met ALLEEN = 1 is er geen andere kaart en beantwoordt hij alles, met enen als er niemand thuis is.
//            Schrijven gaat in een rij van 2^LANG woorden (blok-RAM) en is dan voor de processor klaar; lezen loopt door dezelfde rij, dus na alles wat ervoor
//            stond. Alleen het statusregister antwoordt meteen, buiten de rij om: bezig (bits 9:7) is 1 zolang er nog iets in de rij of in de chip zit, en de
//            wachtende wissels (30:28) zijn ook die in de rij. Zonder dat zou elke statusvraag wachten tot de rij leeg is (ronde 47).
//            Schrijven in de configuratie wacht tot de chip alles heeft aangenomen: initEnable geldt anders al voor opdrachten die nog in de rij staan.
//   geheugen 128 bits met label van de Voodoo naar 64 bits op volgorde. Schrijven en lezen gaan door dezelfde rij, dus een leesactie ziet altijd
//            wat ervoor geschreven is; memory_writes_idle mag daarom 1 blijven. De Voodoo telt bytes van laag naar hoog. In het geheugen staan de vier
//            punten van een woord andersom, met het eerste punt boven: zo leest de beelduitvoer van de Vérité (565) ze ook.
//   beeld    zicht, stap, breed en hoog van het beeld dat te zien moet zijn; aan = de Voodoo heeft de monitor (VGA losgekoppeld).
//            Leest iemand het beeld, dan houdt hij stop hoog en wacht de straal met de terugslag, en daarmee met wisselen. Tijdens onrust mag niemand
//            beginnen met lezen: de wissel is dan toegestaan en zicht klopt misschien nog niet (hooguit een microseconde). Wisselen zonder
//            terugslag (swapbufferCMD met bit 0 laag) gaat meteen; dan kan een beeld scheuren, net als op een monitor.
//   koppel   de uitvoer van een Vérité rechtstreeks in de lange rij, zonder processor (ronde 55). Dat bestond niet op de echte kaart. Bit 0 van configuratieregister
//            0x44 zet het aan. De stroom is een kopwoord (adres | aantal << 24) met zoveel woorden voor opeenvolgende registers. Staat bit 0 van het adres aan, dan is
//            het een bericht voor de processor: het laatste woord staat dan in bits 31:16 van 0x44. De bus gaat voor als beide iets hebben.
//   Voodoo 2 (V2 = 1): apparaat 0002, versie 2; de rest zit in voodoo2_voor.sv en voodoo2_tmus.sv. Staat de CMDFIFO aan, dan antwoorden ook cmdFifoReadPtr en cmdFifoDepth
//            buiten de rij om: Glide kijkt daar voortdurend naar om te zien of er plaats is. De leeswijzer kan wat achterlopen; dan lijkt er minder plaats, en dat is veilig.
// PCI-registers [B]: fabrikant 121A, apparaat 0001, één venster van 16 MB op 0x10, initEnable op 0x40 (bit 0 fbiInit schrijven, bit 2 DAC terug via fbiInit2).
`default_nettype none
module voodoo_host #(parameter [4:0] SLOT = 5'd10, parameter ALLEEN = 0, parameter [31:0] BASIS = 32'd0, parameter integer BEELD = 833_333, parameter integer LIJNEN = 525, parameter integer LANG = 15, parameter V2 = 0) (
    input  wire         clk, rst,
    input  wire         b_req, b_we, b_io,
    input  wire  [31:2] b_addr,
    input  wire  [3:0]  b_be,
    input  wire  [31:0] b_wd,
    output wire         mijn,
    output reg          b_ack,
    output reg   [31:0] b_rd,
    // uitvoer-FIFO van de Vérité; k_aan = de koppeling staat aan, de Vérité hoort zijn woorden dan niet aan de processor te geven
    input  wire         k_v,
    input  wire  [31:0] k_d,
    output wire         k_pop,
    output reg          k_aan,
    // geheugen van de kaart, antwoorden op volgorde
    output wire         m_req, m_we,
    output wire  [31:0] m_addr,
    output wire  [7:0]  m_be,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt, m_rv,
    input  wire  [63:0] m_rdata,
    // beeld, in clk
    output reg   [31:0] zicht,
    output reg   [15:0] stap_b,
    output reg   [10:0] breed, hoog,
    output reg   [7:0]  beeld_n,                             // telt de wissels
    output reg          aan,
    input  wire         stop,
    output reg          onrust,
    output reg   [7:0]  straal_n,                            // telt de beelden van de straal
    // Voodoo
    input  wire         v_clk,
    output reg          v_rst_n,
    output reg          v_init, v_remap, v_mem,              // initEnable bit 0 en 2, geheugen aan
    output wire         v_req,
    input  wire         v_ready,
    output wire  [23:0] v_addr,
    output wire  [31:0] v_wd,
    output wire  [3:0]  v_be,
    output wire         v_we,
    input  wire         v_rsp,
    input  wire  [31:0] v_rd,
    input  wire         q_valid,                             // geheugenvraag van de Voodoo
    output wire         q_ready,
    input  wire         q_we,
    input  wire  [31:0] q_addr,
    input  wire  [127:0] q_wd,
    input  wire  [15:0] q_be,
    input  wire  [7:0]  q_beats, q_tag,
    output wire         a_valid,                             // antwoord
    input  wire         a_ready,
    output wire  [127:0] a_rd,
    output wire  [7:0]  a_tag,
    output wire         a_last,
    output wire         v_terug,                             // verticale terugslag, met het nummer van de beeldlijn
    output wire  [11:0] v_lijn,
    input  wire         v_bezig,                             // de chip heeft nog werk, ook een wissel die op de terugslag wacht
    output reg   [31:0] m_bezig, m_wacht, m_woord,           // meten, in clk: klokken dat de Voodoo bezig is, dat de bus op hem wacht, en geschreven woorden
    output wire  [15:0] rij_n,                               // woorden in de lange rij
    input  wire         v_wissel, v_aan, v_kader,            // beeld gewisseld, videokant actief, welk beeld (0 of 1) is te zien
    input  wire         v_rij_aan, v_halve,                  // alleen Voodoo 2, zie voodoo2_voor.sv: de CMDFIFO staat aan, fbiInit6 bit 30
    input  wire  [23:0] v_rij_ptr                            // en cmdFifoReadPtr
);
    // ------------------------------------------------------------ reset van de Voodoo
    reg r1;
    always @(posedge v_clk or posedge rst) if (rst) {v_rst_n, r1} <= 2'b00; else {v_rst_n, r1} <= {r1, 1'b1};

    // ------------------------------------------------------------ PCI
    reg  [31:0] cf8;
    reg  [7:0]  bar, irq;
    reg  [1:0]  cmd;
    reg  [31:0] init;
    wire        op_cf8 = b_io && b_addr == 30'h33E;
    wire        op_cfc = b_io && b_addr == 30'h33F && cf8[31] && cf8[23:8] == {8'd0, SLOT, 3'd0};
    wire        op_ven = !b_io && cmd[1] && b_addr[31:24] == bar;
    assign mijn = ALLEEN != 0 || op_cfc || op_ven;
    reg  [15:0] post;                                        // laatste bericht van de Vérité
    reg         leest;                                       // wacht op een woord van de Voodoo
    reg         h_vol, onderweg;                             // de lange rij is vol; er is iets geschreven of gevraagd dat de chip nog niet heeft
    wire        op_st = op_ven && !b_we && b_addr[23:22] == 2'b00 && b_addr[9:2] == 8'h00;    // statusregister, van welke chip dan ook
    // Voodoo 2: de stand van de CMDFIFO, met een wisselbit uit v_clk
    reg         rij_b;                                       // aan volgens de bus, dus al terwijl de opdracht nog in de rij staat
    reg         kr_aan; reg [23:0] kr_ptr;
    wire        op_ptr = V2 != 0 && kr_aan && op_ven && !b_we && b_addr[23:21] == 3'b000 && (b_addr[9:2] == 8'h7A || b_addr[9:2] == 8'h7D);
    wire        neem = b_req && !b_ack && op_ven && !op_st && !op_ptr && !leest && !h_vol;
    wire [31:0] stand;
    reg  [31:0] r;
    always @* begin
        r = ~32'd0;
        if (op_cf8) r = cf8;
        else if (op_cfc) case (cf8[7:2])
            6'h00: r = V2 != 0 ? 32'h0002_121A : 32'h0001_121A;
            6'h01: r = {30'd0, cmd};
            6'h02: r = 32'h0400_0002;                        // klasse multimedia, versie 2 [A]
            6'h04: r = {bar, 24'd8};                         // mag vooruit gelezen worden
            6'h0F: r = {16'd0, 8'd1, irq};
            6'h10: r = V2 != 0 ? {init[31:20], 8'h14, init[11:0]} : init;    // fabriek 1, versie 4 [B: Glide]
            6'h11: r = {post, 15'd0, k_aan};
            default: r = 32'd0;
        endcase
    end
    reg         rt, rt1, rt2, rt3;                           // wisselt in v_clk als er een woord gelezen is
    reg  [31:0] v_q;
    reg  [2:0]  init_v1, init_v2;
    always @(posedge clk) begin
        b_ack <= 0;
        {rt3, rt2, rt1} <= {rt2, rt1, rt};
        if (b_req && !b_ack && b_we && op_cf8 && &b_be) cf8 <= b_wd;
        if (b_req && !b_ack && op_st) begin b_ack <= 1; b_rd <= stand; end
        if (b_req && !b_ack && op_ptr) begin b_ack <= 1; b_rd <= b_addr[2] ? {16'd0, rij_n} : {8'd0, kr_ptr}; end
        if (neem && b_we && b_addr[23:21] == 3'b000 && b_addr[9:2] == 8'h93 && init[0] && b_be[1]) rij_b <= V2 != 0 && b_wd[8];
        if (b_req && !b_ack && mijn && !op_ven && !(b_we && op_cfc && onderweg)) begin
            b_ack <= 1; b_rd <= r;
            if (b_we && op_cfc) case (cf8[7:2])
                6'h01: if (b_be[0]) cmd <= b_wd[1:0];
                6'h04: if (b_be[3]) bar <= b_wd[31:24];
                6'h0F: if (b_be[0]) irq <= b_wd[7:0];
                6'h10: begin if (b_be[0]) init[7:0] <= b_wd[7:0]; if (b_be[1]) init[15:8] <= b_wd[15:8]; if (b_be[2]) init[23:16] <= b_wd[23:16]; if (b_be[3]) init[31:24] <= b_wd[31:24]; end
                6'h11: if (b_be[0]) k_aan <= b_wd[0];
                default: ;
            endcase
        end
        if (neem) begin if (b_we) b_ack <= 1; else leest <= 1; end
        if (leest && rt3 != rt2) begin leest <= 0; b_ack <= 1; b_rd <= v_q; end
        if (rst) begin b_ack <= 0; cf8 <= 0; bar <= 0; irq <= 0; cmd <= 0; init <= 0; k_aan <= 0; rij_b <= 0; leest <= 0; rt1 <= 0; rt2 <= 0; rt3 <= 0; end
    end
    always @(posedge v_clk) begin {v_remap, v_init, v_mem} <= init_v2; init_v2 <= init_v1; init_v1 <= {init[2], init[0], cmd[1]}; end

    generate if (V2 != 0) begin : g_v2
        reg         kt, k1, k2, k3; reg [3:0] kn; reg [24:0] kq;
        always @(posedge v_clk) begin
            kn <= kn + 4'd1; if (kn == 0) kq <= {v_rij_aan, v_rij_ptr}; if (kn == 2) kt <= !kt;      // kq staat al stil als kt aankomt, en nog elf tikken daarna
            if (!v_rst_n) begin kt <= 0; kn <= 0; end
        end
        always @(posedge clk) begin
            {k3, k2, k1} <= {k2, k1, kt}; if (k3 != k2) {kr_aan, kr_ptr} <= kq;
            if (rst) begin k1 <= 0; k2 <= 0; k3 <= 0; kr_aan <= 0; kr_ptr <= 0; end
        end
    end else begin : g_v1
        always @(posedge clk) begin kr_aan <= 0; kr_ptr <= 0; end
    end endgenerate

    // ------------------------------------------------------------ koppeling: kopwoord uit elkaar halen, de rest als schrijfopdracht in de lange rij
    reg  [7:0]  k_n;                                         // woorden die nog bij het kopwoord horen
    reg  [23:0] k_a;
    wire        k_w = k_aan && k_v && k_n != 0 && !k_a[0] && !neem && !h_vol && cmd[1];
    assign k_pop = k_aan && k_v && (k_n == 0 || k_a[0] || k_w);
    always @(posedge clk) begin
        if (k_pop) begin
            if (k_n == 0) {k_n, k_a} <= k_d;
            else begin k_n <= k_n - 8'd1; k_a[23:2] <= k_a[23:2] + 22'd1; if (k_a[0]) post <= k_d[15:0]; end
        end
        if (rst || !k_aan) begin k_n <= 0; k_a <= 0; post <= 0; end
    end
    wire        erin = neem || k_w;

    // ------------------------------------------------------------ opdrachten naar de Voodoo
    wire        h_leeg;
    wire [58:0] h_q;
    wire        h_pop = v_req && v_ready;
    assign v_req = !h_leeg;
    assign {v_we, v_be, v_addr[23:2], v_wd} = h_q;
    assign v_addr[1:0] = 2'b00;
    // De lange rij. Een woord wordt pas opgehaald als er in h_rij zeker plaats voor is; hl telt wat er opgehaald is, h_weg wat de chip heeft.
    (* ramstyle = "M20K, no_rw_check" *) reg [58:0] lang [0:(1 << LANG) - 1];
    reg  [LANG:0] lw, lw_q, lr, ln;
    reg  [58:0]   lq, ld, lin;
    reg           lp, lin_v;
    reg  [4:0]    hl;
    wire [4:0]    h_weg;
    wire [4:0]    h_open = hl - h_weg;                       // onderweg naar de chip
    wire          haal = lr != lw_q && !h_open[4];
    wire [LANG:0] lr_n = lr + haal;
    assign rij_n = {{(15 - LANG){1'b0}}, ln};
    always @(posedge clk) begin
        lin_v <= erin; lin <= neem ? {b_we, b_be, b_addr[23:2], b_wd} : {5'h1F, k_a[23:2], k_d};
        if (lin_v) lang[lw[LANG-1:0]] <= lin;
        lq <= lang[lr_n[LANG-1:0]];                          // lw_q loopt een cyclus achter: dan staat het woord er al
        lw <= lw + lin_v; lw_q <= lw; lr <= lr_n; ln <= ln + erin - haal;
        lp <= haal; ld <= lq; hl <= hl + haal;               // lq is al het voorste woord, haal schuift door
        h_vol <= ln >= (1 << LANG) - 4;
        onderweg <= erin || ln != 0 || h_open != 0;
        if (rst) begin lin_v <= 0; lw <= 0; lw_q <= 0; lr <= 0; ln <= 0; lp <= 0; hl <= 0; h_vol <= 0; onderweg <= 0; end
    end
    voodoo_rij #(.B(59), .A(4)) h_rij (.w_clk(clk), .w_rst(rst), .w(lp), .d(ld), .vol(), .weg(h_weg), .r_clk(v_clk), .r_rst(!v_rst_n), .r(h_pop), .q(h_q), .leeg(h_leeg));

    // Het statusregister. Bezig valt pas weg als er 15 klokken lang niets onderweg is en de chip stil is: zijn bezig-bit komt later aan dan h_weg.
    // Wissels tellen vanaf het schrijven tot de chip gewisseld heeft; is alles stil, dan is de telling hoe dan ook nul.
    reg         c_bezig, c_wt, c_terug, c_kader;             // in v_clk
    reg         cb1, cb2, w1, w2, w3, tr1, tr2, kd1, kd2;
    reg  [3:0]  rust_c;
    wire        rustig = &rust_c;
    reg  [7:0]  wissels;
    reg  [11:0] lang_stil;                                   // met de CMDFIFO aan telt een losse swapbufferCMD al mee voordat het pakket komt: dan langer wachten met nul maken
    wire        w_nul = rij_b ? &lang_stil : rustig;
    wire        w_erbij = neem ? b_we && b_addr[23:22] == 2'b00 && !(b_addr[21] && rij_b) && b_addr[9:2] == 8'h4A : k_w && k_a[23:22] == 2'b00 && k_a[9:2] == 8'h4A, w_eraf = w3 != w2 && wissels != 0;
    assign stand = {1'b0, wissels > 7 ? 3'd7 : wissels[2:0], 16'hFFFF, 1'b0, kd2, {3{!rustig || onderweg}}, tr2, h_vol ? 6'd0 : 6'd63};
    always @(posedge v_clk) begin
        c_bezig <= v_bezig; c_terug <= v_terug; c_kader <= v_kader; if (v_wissel) c_wt <= !c_wt;
        if (!v_rst_n) begin c_bezig <= 0; c_wt <= 0; c_terug <= 0; c_kader <= 0; end
    end
    always @(posedge clk) begin
        {cb2, cb1} <= {cb1, c_bezig}; {w3, w2, w1} <= {w2, w1, c_wt}; {tr2, tr1} <= {tr1, c_terug}; {kd2, kd1} <= {kd1, c_kader};
        rust_c <= erin || onderweg || cb2 ? 4'd0 : rustig ? rust_c : rust_c + 4'd1;
        lang_stil <= !rustig || erin ? 12'd0 : &lang_stil ? lang_stil : lang_stil + 12'd1;
        wissels <= w_nul && !erin ? 8'd0 : wissels + w_erbij - w_eraf;
        if (cb2 || onderweg) m_bezig <= m_bezig + 32'd1;
        if (leest || b_req && !b_ack && op_ven && !op_st && h_vol) m_wacht <= m_wacht + 32'd1;
        if (neem && b_we || k_w) m_woord <= m_woord + 32'd1;
        if (rst) begin cb1 <= 0; cb2 <= 0; w1 <= 0; w2 <= 0; w3 <= 0; tr1 <= 0; tr2 <= 0; kd1 <= 0; kd2 <= 0; rust_c <= 0; lang_stil <= 0; wissels <= 0; m_bezig <= 0; m_wacht <= 0; m_woord <= 0; end
    end
    reg         open;                                        // de Voodoo is met een leesactie bezig; elk antwoord van nu af is daarvan
    // Schrijven naar deze drie gaat bij zSST niet door zijn rij; daarom staan de waarden hier meteen klaar. fbiInit1 en 2 geven de plaats van de beelden.
    reg  [3:0]  tegels;
    reg         tegel16;                                     // Voodoo 2: fbiInit1 bit 24, zestien tegels erbij
    reg  [8:0]  maat;
    reg  [9:0]  hb, vb;
    wire        reg_w = h_pop && v_we && v_addr[23:22] == 2'b00 && v_init && !(V2 != 0 && v_addr[21]);
    always @(posedge v_clk) begin
        if (h_pop && !v_we) open <= 1;
        if (open && v_rsp) begin open <= 0; v_q <= v_rd; rt <= !rt; end
        if (reg_w) case (v_addr[9:2])
            8'h85: begin if (v_be[0]) tegels <= v_wd[7:4]; if (v_be[3]) tegel16 <= V2 != 0 && v_wd[24]; end                                 // fbiInit1
            8'h86: begin if (v_be[1]) maat[4:0] <= v_wd[15:11]; if (v_be[2]) maat[8:5] <= v_wd[19:16]; end   // fbiInit2
            8'h83: begin if (v_be[0]) hb[7:0] <= v_wd[7:0]; if (v_be[1]) hb[9:8] <= v_wd[9:8]; if (v_be[2]) vb[7:0] <= v_wd[23:16]; if (v_be[3]) vb[9:8] <= v_wd[25:24]; end  // videoDimensions
            default: ;
        endcase
        if (!v_rst_n) begin open <= 0; rt <= 0; tegels <= 0; tegel16 <= 0; maat <= 0; hb <= 0; vb <= 0; end
    end

    // ------------------------------------------------------------ beeldstraal: BEELD klokken per beeld, LIJNEN lijnen, de laatste 45 zijn de terugslag
    localparam integer PER = BEELD / LIJNEN;
    reg  [15:0] punt;
    reg  [11:0] lijn;
    assign v_lijn = lijn;
    assign v_terug = lijn >= LIJNEN - 45;
    // Vlak voor de terugslag vraagt de straal om toestemming (vr_t); is die er aan het eind van de lijn nog niet, dan wacht hij. PER moet boven de 32 liggen.
    reg          vr_t, ok_t, na_t, ok1, ok2, vr1, vr2, na1, na2, na3;
    wire         laatste = lijn == LIJNEN - 46;              // laatste beeldlijn
    always @(posedge v_clk) begin
        {ok2, ok1} <= {ok1, ok_t};
        if (laatste && punt == PER - 12) vr_t <= !vr_t;
        if (lijn == LIJNEN - 45 && punt == 24) na_t <= !na_t;   // de wissel is gedaan en zicht is onderweg, zie zt hieronder
        if (punt != PER - 1) punt <= punt + 16'd1;
        else if (!laatste || ok2 == vr_t) begin punt <= 0; lijn <= lijn == LIJNEN - 1 ? 12'd0 : lijn + 12'd1; end
        if (!v_rst_n) begin punt <= 0; lijn <= 0; vr_t <= 0; na_t <= 0; ok1 <= 0; ok2 <= 0; end
    end
    always @(posedge clk) begin
        {vr2, vr1} <= {vr1, vr_t}; {na3, na2, na1} <= {na2, na1, na_t};
        if (vr2 != ok_t && !stop && !onrust) begin ok_t <= vr2; onrust <= 1; end
        if (na3 != na2) begin onrust <= 0; straal_n <= straal_n + 8'd1; end
        if (rst) begin ok_t <= 0; vr1 <= 0; vr2 <= 0; na1 <= 0; na2 <= 0; na3 <= 0; onrust <= 0; straal_n <= 0; end
    end

    // stand van het beeld naar clk: hij staat stil als het wisselbit aankomt
    reg         zt, z1, z2, z3, kader_q, aan_q, bezig;
    reg  [2:0]  rust;
    reg  [31:0] s_zicht;
    reg  [15:0] s_stap;
    reg  [10:0] s_breed, s_hoog;
    reg         s_aan;
    reg  [57:0] vorig;
    wire        halve = V2 != 0 && v_halve;
    wire [57:0] nu = {v_kader, v_aan, tegels, maat, hb, vb, tegel16, halve, 21'd0};
    always @(posedge v_clk) begin
        vorig <= nu; if (rust != 0) rust <= rust - 3'd1;
        if (nu != vorig || v_wissel) bezig <= 1;
        else if (bezig && rust == 0) begin
            bezig <= 0; rust <= 3'd7; zt <= !zt; s_aan <= v_aan; s_breed <= {1'b0, hb} + 11'd1; s_hoog <= {1'b0, vb};
            s_stap <= {4'd0, tegel16, tegels, halve, 6'd0}; s_zicht <= BASIS + (v_kader ? {11'd0, maat, 12'd0} : 32'd0);
        end
        if (!v_rst_n) begin zt <= 0; bezig <= 0; rust <= 0; vorig <= 0; s_aan <= 0; s_breed <= 0; s_hoog <= 0; s_stap <= 0; s_zicht <= BASIS; end
    end
    always @(posedge clk) begin
        {z3, z2, z1} <= {z2, z1, zt};
        if (z3 != z2) begin if (zicht != s_zicht) beeld_n <= beeld_n + 8'd1; zicht <= s_zicht; stap_b <= s_stap; breed <= s_breed; hoog <= s_hoog; aan <= s_aan; end
        if (rst) begin z1 <= 0; z2 <= 0; z3 <= 0; beeld_n <= 0; zicht <= BASIS; stap_b <= 0; breed <= 0; hoog <= 0; aan <= 0; end
    end

    // ------------------------------------------------------------ geheugen: vraagrij naar clk, 64 bits tegelijk, antwoordrij terug
    wire         g_vol, g_leeg, g_we;
    wire [31:4]  g_a;
    wire [127:0] g_d, g_dd;
    wire [15:0]  g_b, g_bb;
    wire [3:0]   g_n;
    wire [7:0]   g_t;
    wire         klaar;
    assign q_ready = !g_vol;
    voodoo_rij #(.B(185), .A(4)) g_rij (.w_clk(v_clk), .w_rst(!v_rst_n), .w(q_valid && !g_vol), .d({q_we, q_addr[31:4], q_beats[3:0], q_tag, q_be, q_wd}), .vol(g_vol),
        .r_clk(clk), .r_rst(rst), .r(klaar), .q({g_we, g_a, g_n, g_t, g_b, g_d}), .leeg(g_leeg));
    wire [127:0] a_ruw;
    genvar i;
    generate for (i = 0; i < 8; i = i + 1) begin : g_om      // punt i van de Voodoo staat in het woord op plaats 3 - i
        assign g_dd[16 * i +: 16] = g_d[16 * (i ^ 3) +: 16];
        assign g_bb[2 * i +: 2] = g_b[2 * (i ^ 3) +: 2];
        assign a_rd[16 * i +: 16] = a_ruw[16 * (i ^ 3) +: 16];
    end endgenerate
    reg  [3:0]   slag;
    reg          half;                                       // eerst bits 63:0, dan 127:64
    reg  [5:0]   uit_n, in_n;                                // gevraagde en ontvangen stukken van 128 bits
    wire [5:0]   weg_n;                                      // door de Voodoo opgehaald (loopt achter)
    reg  [8:0]   label [0:31];
    reg          in_h;
    reg  [63:0]  in_l;
    wire         ruimte = uit_n - weg_n != 6'd32;
    wire [7:0]   be_nu = half ? g_bb[15:8] : g_bb[7:0];
    wire         sla = g_we && be_nu == 0;                   // niets te schrijven in deze helft
    assign m_req = !g_leeg && !sla && (g_we || half || ruimte);
    assign m_we = g_we;
    assign m_addr = BASIS + {g_a + slag, half, 3'd0};
    assign m_be = g_we ? be_nu : 8'hFF;
    assign m_wdata = half ? g_dd[127:64] : g_dd[63:0];
    wire         verder = !g_leeg && (sla || m_req && m_gnt);
    assign klaar = verder && half && slag == g_n - 4'd1;
    always @(posedge clk) begin
        if (verder) begin half <= !half; if (half) slag <= klaar ? 4'd0 : slag + 4'd1; end
        if (verder && !g_we && half) begin label[uit_n[4:0]] <= {slag == g_n - 4'd1, g_t}; uit_n <= uit_n + 6'd1; end
        if (m_rv) begin in_h <= !in_h; if (!in_h) in_l <= m_rdata; else in_n <= in_n + 6'd1; end
        if (rst) begin half <= 0; slag <= 0; uit_n <= 0; in_n <= 0; in_h <= 0; end
    end
    wire         a_leeg;
    voodoo_rij #(.B(137), .A(5)) a_rij (.w_clk(clk), .w_rst(rst), .w(m_rv && in_h), .d({label[in_n[4:0]], m_rdata, in_l}), .vol(), .weg(weg_n),
        .r_clk(v_clk), .r_rst(!v_rst_n), .r(a_valid && a_ready), .q({a_last, a_tag, a_ruw}), .leeg(a_leeg));
    assign a_valid = !a_leeg;
endmodule

// rij tussen twee klokken, 2^A plaatsen van B bits; het voorste woord staat klaar in q. weg = het aantal opgehaalde woorden, gezien vanaf de schrijfkant.
module voodoo_rij #(parameter integer B = 8, parameter integer A = 4) (
    input  wire         w_clk, w_rst, w,
    input  wire [B-1:0] d,
    output wire         vol,
    output wire [A:0]   weg,
    input  wire         r_clk, r_rst, r,
    output wire [B-1:0] q,
    output wire         leeg
);
    (* ramstyle = "MLAB, no_rw_check" *) reg [B-1:0] mem [0:(1 << A) - 1];
    reg  [A:0] wp, wg, wg1, wg2, rp, rg, rg1, rg2;           // grijs = b ^ (b >> 1): per stap verandert er één bit
    wire [A:0] wn = wp + 1'b1, rn = rp + 1'b1;
    integer    k;
    reg  [A:0] wegb;
    always @* begin wegb[A] = rg2[A]; for (k = A - 1; k >= 0; k = k - 1) wegb[k] = wegb[k + 1] ^ rg2[k]; end
    assign weg = wegb;
    wire [A:0] bezet = wp - wegb;                            // in A+1 bits, anders loopt het verschil niet rond
    assign vol = bezet[A];
    assign leeg = wg2 == rg;
    assign q = mem[rp[A-1:0]];
    always @(posedge w_clk) begin
        rg1 <= rg; rg2 <= rg1;
        if (w && !vol) begin mem[wp[A-1:0]] <= d; wp <= wn; wg <= wn ^ (wn >> 1); end
        if (w_rst) begin wp <= 0; wg <= 0; rg1 <= 0; rg2 <= 0; end
    end
    always @(posedge r_clk) begin
        wg1 <= wg; wg2 <= wg1;
        if (r && !leeg) begin rp <= rn; rg <= rn ^ (rn >> 1); end
        if (r_rst) begin rp <= 0; rg <= 0; wg1 <= 0; wg2 <= 0; end
    end
endmodule
`default_nettype wire
