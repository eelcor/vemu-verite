// ide_schijf.sv - een IDE-schijf (PIO, 28 bits LBA of CHS) met de inhoud in gewoon geheugen, dus zonder hulp van de host.
//
// De registers zitten op 1F0-1F7 (a = 0-7) en 3F6 (a = 14). Er is één sector tegelijk in de buffer. Alleen schijf 0 bestaat; de andere geeft overal 0, dan ziet de BIOS hem niet.
// Naar het geheugen gaan regels van 64 bytes: m_req blijft hoog tot m_klaar. vuil_v meldt elke sector die is geschreven, voor de kopie op de host.
// Opdrachten: 10-1F, 20/21, 30/31, 40/41, 70-7F, 90, 91, E0-E7, EC, EF; de rest geeft een fout (abort). Geen DMA en geen blokken (C4-C6).
`default_nettype none
module ide_schijf (
    input  wire         clk, rst_n,
    input  wire  [3:0]  a,
    input  wire         rd, wr, w32,                         // één klok; w32 = 32 bits tegelijk op a = 0
    input  wire  [31:0] wd,
    output reg   [31:0] q,                                   // een klok na rd
    output wire         irq,
    input  wire         aanwezig,
    input  wire  [27:0] sectoren,
    input  wire  [15:0] cilinders,                           // bij 16 koppen en 63 sectoren per spoor
    output reg          m_req, m_we,
    output wire  [27:0] m_lba,
    output reg   [2:0]  m_regel,                             // welke 64 bytes van de sector
    output reg   [511:0] m_wd,
    input  wire         m_klaar,
    input  wire  [511:0] m_q,
    output reg          vuil_v,
    output wire         bezig
);
    localparam RUST = 4'd0, REKEN = 4'd1, KIJK = 4'd2, HAAL = 4'd3, VUL = 4'd4, UIT = 4'd5, IN = 4'd6, PAK = 4'd7, BEWAAR = 4'd8, WIE = 4'd9, RESET = 4'd10, REKEN2 = 4'd11;
    reg  [3:0]  st;
    reg  [7:0]  fout, aantal, sector, cil_l, cil_h, kop, cmd;
    reg         err, drq, irq_r, nien, srst, laatste_id;
    reg  [8:0]  nog;                                         // sectoren te gaan
    reg  [8:0]  begin_n;                                     // idem bij het begin: de eerste sector schrijven gaat zonder interrupt
    reg  [27:0] lba;
    reg  [4:0]  koppen;                                      // indeling die de pc gebruikt (opdracht 91)
    reg  [7:0]  spoor;
    reg  [8:0]  p;                                           // woord van 16 bits waar de pc is
    reg  [7:0]  k;
    wire        ik = aanwezig && !kop[4];
    wire        bsy = st != RUST && st != UIT && st != IN;
    wire [7:0]  status = !ik ? 8'h00 : bsy ? 8'h80 : {1'b0, 1'b1, 1'b0, 1'b1, drq, 2'b00, err};
    wire        lees = cmd[7:1] == 7'h10, schrijf = cmd[7:1] == 7'h18, controle = cmd[7:1] == 7'h20;
    assign irq = irq_r && !nien;
    assign m_lba = lba;
    assign bezig = bsy || drq;

    // ------------------------------------------------------------ sectorbuffer, twee helften van 16 bits; één schrijfkant en één leeskant
    reg  [15:0] laag [0:127], hoog [0:127];
    reg  [15:0] l_q, h_q;
    wire        pc_w = wr && a == 0 && st == IN;
    wire        e_w = st == VUL || st == WIE;
    wire        ww_l = pc_w ? w32 || !p[0] : e_w && (st == VUL || !k[0]);
    wire        ww_h = pc_w ? w32 || p[0] : e_w && (st == VUL || k[0]);
    wire [6:0]  wa = pc_w ? p[7:1] : st == WIE ? k[7:1] : {m_regel, k[3:0]};
    reg  [511:0] schuif;
    reg  [15:0] id;
    wire [15:0] wl = pc_w ? wd[15:0] : st == WIE ? id : schuif[15:0];
    wire [15:0] wh = pc_w ? (w32 ? wd[31:16] : wd[15:0]) : st == WIE ? id : schuif[31:16];
    wire [6:0]  ra = st == PAK ? {m_regel, k[3:0]} : p[7:1];
    always @(posedge clk) begin
        if (ww_l) laag[wa] <= wl;
        if (ww_h) hoog[wa] <= wh;
        l_q <= laag[ra]; h_q <= hoog[ra];
    end

    // antwoord op opdracht EC
    localparam [319:0] NAAM = "VERITE-1768 SCHIJF IN DDR4              ";
    wire [27:0] vol = cilinders * 16'd1008;
    always @* case (k)
        8'd0: id = 16'h0040;
        8'd1, 8'd54: id = cilinders;
        8'd3, 8'd55: id = 16'd16;
        8'd6, 8'd56: id = 16'd63;
        8'd10, 8'd11, 8'd12, 8'd13, 8'd14, 8'd15, 8'd16, 8'd17, 8'd18: id = "  ";
        8'd19: id = " 1";
        8'd23: id = "1.";
        8'd24: id = "0 ";
        8'd25, 8'd26: id = "  ";
        8'd49: id = 16'h0200;                                // LBA
        8'd51: id = 16'h0200;
        8'd53: id = 16'h0001;
        8'd57: id = vol[15:0];
        8'd58: id = {4'd0, vol[27:16]};
        8'd60: id = sectoren[15:0];
        8'd61: id = {4'd0, sectoren[27:16]};
        8'd80: id = 16'h000E;
        default: id = k >= 8'd27 && k <= 8'd46 ? NAAM[16 * (46 - k) +: 16] : 16'd0;
    endcase

    // ------------------------------------------------------------ registers en opdrachten
    reg  [20:0] spoor_n;
    wire        c_w = wr && a == 7 && ik && !bsy;
    always @(posedge clk) begin
        vuil_v <= 0;
        if (rd) case (a)
            4'd0: q <= !(st == UIT) ? 32'd0 : w32 ? {h_q, l_q} : {16'd0, p[0] ? h_q : l_q};
            4'd1: q <= {24'd0, ik ? fout : 8'd0};
            4'd2: q <= {24'd0, ik ? aantal : 8'd0};
            4'd3: q <= {24'd0, ik ? sector : 8'd0};
            4'd4: q <= {24'd0, ik ? cil_l : 8'd0};
            4'd5: q <= {24'd0, ik ? cil_h : 8'd0};
            4'd6: q <= {24'd0, kop};
            4'd7, 4'd14: q <= {24'd0, status};
            default: q <= 32'd0;
        endcase
        if (rd && a == 7) irq_r <= 0;
        if (wr && !bsy) case (a)
            4'd2: aantal <= wd[7:0];
            4'd3: sector <= wd[7:0];
            4'd4: cil_l <= wd[7:0];
            4'd5: cil_h <= wd[7:0];
            4'd6: kop <= wd[7:0];
            default: ;
        endcase
        if (wr && a == 14) begin nien <= wd[1]; srst <= wd[2]; end

        case (st)
            REKEN: begin                                     // CHS: (cilinder * koppen + kop) * spoor + sector - 1
                spoor_n <= {cil_h, cil_l} * koppen + kop[3:0];
                lba <= {kop[3:0], cil_h, cil_l, sector}; st <= kop[6] ? KIJK : REKEN2;
            end
            REKEN2: begin lba <= spoor_n * spoor + sector - 28'd1; st <= KIJK; end
            KIJK: begin
                m_regel <= 0; k <= 0; p <= 0;
                if (lba >= sectoren || (!kop[6] && (sector == 0 || sector > spoor || kop[3:0] >= koppen))) begin fout <= 8'h10; err <= 1; irq_r <= 1; st <= RUST; end
                else if (controle) begin
                    lba <= lba + 28'd1; nog <= nog - 9'd1; aantal <= aantal - 8'd1;
                    if (nog == 1) begin irq_r <= 1; st <= RUST; end
                end else if (lees) begin m_req <= 1; m_we <= 0; st <= HAAL; end
                else begin drq <= 1; irq_r <= nog != begin_n; st <= IN; end
            end
            HAAL: if (m_klaar) begin m_req <= 0; schuif <= m_q; k <= 0; st <= VUL; end
            VUL: begin
                schuif <= schuif >> 32; k <= k + 8'd1;
                if (k[3:0] == 15) begin
                    m_regel <= m_regel + 3'd1; k <= 0;
                    if (m_regel == 7) begin drq <= 1; irq_r <= 1; st <= UIT; end else begin m_req <= 1; st <= HAAL; end
                end
            end
            WIE: begin k <= k + 8'd1; if (k == 255) begin drq <= 1; irq_r <= 1; st <= UIT; end end
            UIT: if (rd && a == 0) begin
                p <= p + (w32 ? 9'd2 : 9'd1);
                if (p[7:1] == 127 && (w32 || p[0])) begin
                    drq <= 0; nog <= nog - 9'd1;
                    if (!laatste_id) aantal <= aantal - 8'd1;
                    if (nog == 1) st <= RUST; else begin lba <= lba + 28'd1; st <= KIJK; end
                end
            end
            IN: if (wr && a == 0) begin
                p <= p + (w32 ? 9'd2 : 9'd1);
                if (p[7:1] == 127 && (w32 || p[0])) begin drq <= 0; m_regel <= 0; k <= 0; st <= PAK; end
            end
            PAK: begin                                       // l_q en h_q horen bij de k van een klok eerder
                k <= k + 8'd1; if (k != 0) m_wd <= {h_q, l_q, m_wd[511:32]};
                if (k == 16) begin m_req <= 1; m_we <= 1; st <= BEWAAR; end
            end
            BEWAAR: if (m_klaar) begin
                m_req <= 0; k <= 0; m_regel <= m_regel + 3'd1;
                if (m_regel != 7) st <= PAK;
                else begin
                    vuil_v <= 1; nog <= nog - 9'd1; aantal <= aantal - 8'd1;
                    if (nog == 1) begin irq_r <= 1; st <= RUST; end else st <= RESET;    // RESET met srst = 0: lba ophogen
                end
            end
            RESET: if (!srst) begin
                if (schrijf) begin lba <= lba + 28'd1; st <= KIJK; end else st <= RUST;
            end
            default: ;
        endcase

        if (c_w) begin
            cmd <= wd[7:0]; irq_r <= 0; err <= 0; fout <= 0; drq <= 0; k <= 0; p <= 0; laatste_id <= 0;
            nog <= {aantal == 0, aantal}; begin_n <= {aantal == 0, aantal};
            casez (wd[7:0])
                8'h20, 8'h21, 8'h30, 8'h31, 8'h40, 8'h41: st <= REKEN;
                8'hEC: begin nog <= 1; laatste_id <= 1; st <= WIE; end
                8'h91: begin koppen <= kop[3:0] + 5'd1; spoor <= aantal; irq_r <= 1; end
                8'h90: begin fout <= 8'h01; irq_r <= 1; end
                8'b0001_????, 8'b0111_????, 8'b1110_0???, 8'hEF: irq_r <= 1;
                default: begin fout <= 8'h04; err <= 1; irq_r <= 1; end
            endcase
        end
        if (!rst_n || (wr && a == 14 && wd[2])) begin
            // een lopende geheugenopdracht maakt de brug af; het antwoord telt dan niet meer (zie pc_dos.sv)
            st <= RESET; cmd <= 0; m_req <= 0; irq_r <= 0; drq <= 0; err <= 0; fout <= 8'h01; aantal <= 1; sector <= 1; cil_l <= 0; cil_h <= 0; kop <= 0; koppen <= 16; spoor <= 63; k <= 0; p <= 0; laatste_id <= 0;
        end
        if (!rst_n) begin nien <= 0; srst <= 0; vuil_v <= 0; m_we <= 0; m_regel <= 0; end
    end
endmodule
`default_nettype wire
