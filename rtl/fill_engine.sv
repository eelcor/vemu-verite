// fill_engine.sv - Fill Engine van de Vérité V2x00: fill, mbrush, mblt, mbltf, mbltfo, cbrush8/16/32 en cbltf [S] 2.11.
//
// - De wachtrij houdt opdrachten en schrijfacties naar de parameterregisters (a0-a3, a8-a15) in volgorde. De RISC kan
//   daardoor de volgende regel klaarzetten terwijl deze regel nog loopt.
// - Per cyclus één woord van 64 bits. Alleen gewijzigde bytes worden geschreven.
// - Schrijfmasker a1 werkt per bit, zoals bij SGRAM. Is een byte maar deels vrijgegeven, dan leest de engine eerst.
// - Een mogelijk doelregister onder de parameters geldt pas voor de volgende opdracht. [A]
// - Het startadres moet op pixelgrootte uitgelijnd zijn [S]; lagere bits tellen hier niet mee. [A]
`default_nettype none
module fill_engine #(parameter LOG = 4) (
    input  wire         clk, rst,
    // van de kern
    input  wire         gw_even, gw_odd,
    input  wire  [5:0]  gw_row,
    input  wire  [31:0] gw_deven, gw_dodd,
    input  wire         eng_valid,
    input  wire  [7:0]  eng_op,
    input  wire  [31:0] eng_addr, eng_len,
    output wire         ready, idle,
    output wire         fifo_done,              // alle woorden van mbltfo/mbltf/cbltf zijn opgehaald
    // invoer-FIFO
    input  wire  [31:0] fin_q0,
    input  wire         fin_leeg,
    output wire         fin_pop,
    // geheugen: req blijft staan tot gnt, daarna volgt één ack
    output wire         m_req, m_we,
    output wire  [31:0] m_addr,
    output wire  [7:0]  m_be,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt, m_ack,
    input  wire  [63:0] m_rdata
);
    // ------------------------------------------------------------ wachtrij
    localparam W = 119;
    wire is_fill = eng_valid && eng_op >= 8'hE7 && eng_op <= 8'hEF;
    wire is_par  = gw_row[5:3] == 0 && (gw_row[2] || !gw_row[1]);
    wire pe = gw_even && is_par, po = gw_odd && is_par;
    wire [12:0] len_in = (eng_len > 32'd4096) ? 13'd4096 : eng_len[12:0];     // [S] ten hoogste 1984
    reg  [W-1:0] rij [0:(1 << LOG) - 1];
    reg  [LOG-1:0] rp, wp;
    reg  [LOG:0]   aantal;
    wire push = is_fill || pe || po;
    wire pop;
    wire        q_fill, q_e, q_o;
    wire [3:0]  q_op;
    wire [2:0]  q_row;
    wire [31:0] q_addr, q_de, q_do;
    wire [12:0] q_len;
    assign {q_fill, q_op, q_addr, q_len, q_e, q_o, q_row, q_de, q_do} = rij[rp];
    wire vol_rij = aantal != 0;
    assign ready = aantal <= (1 << LOG) - 5;                 // er kunnen er nog drie onderweg zijn
    always @(posedge clk) begin
        if (push) rij[wp] <= {is_fill, eng_op[3:0], eng_addr, len_in, pe, po, gw_row[2:0], gw_deven, gw_dodd};
        if (rst) begin rp <= 0; wp <= 0; aantal <= 0; end
        else begin
            if (push) wp <= wp + 1'b1;
            if (pop)  rp <= rp + 1'b1;
            aantal <= aantal + {{LOG{1'b0}}, push} - {{LOG{1'b0}}, pop};
        end
    end

    // ------------------------------------------------------------ parameters
    reg [3:0]  fmt;                                          // {chroma-key, bytes per pixel}
    reg [5:0]  offs;
    reg [31:0] wmask, kleur1;
    reg [31:0] pat [0:7];                                    // a8-a15
    reg        bezig, nul, gestart;
    wire       stil  = !bezig && !nul;
    wire       start = stil && vol_rij && q_fill && !gestart;
    assign pop = stil && vol_rij && (start ? !(q_e || q_o) : 1'b1);
    wire       zet = pop && !start;
    always @(posedge clk) if (zet) begin
        if (q_row[2]) begin
            if (q_e) pat[{q_row[1:0], 1'b0}] <= q_de;
            if (q_o) pat[{q_row[1:0], 1'b1}] <= q_do;
        end else if (!q_row[0]) begin
            if (q_e) fmt <= {q_de[7], q_de[2:0]};
            if (q_o) wmask <= q_do;
        end else begin
            if (q_e) kleur1 <= q_de;
            if (q_o) offs <= q_do[5:0];
        end
    end
`ifndef SYNTHESIS
    integer n;                                               // alleen voor de vergelijking: de emulator begint met nullen
    initial begin fmt = 0; offs = 0; wmask = 0; kleur1 = 0; for (n = 0; n < 8; n = n + 1) pat[n] = 0; end
`endif

    // ------------------------------------------------------------ opdracht starten
    localparam MBLTFO = 4'h7, FILL = 4'h8, MBRUSH = 4'h9, MBLT = 4'hA, MBLTF = 4'hB, CBLTF = 4'hF;
    wire [1:0] lb0 = fmt[2:0] == 3'd2 ? 2'd1 : fmt[2:0] == 3'd4 ? 2'd2 : 2'd0;    // 2log van bytes per pixel
    wire       is_c0 = q_op[3:2] == 2'b11;                                        // cbrush en cbltf
    wire       is_f0 = q_op == MBLTFO || q_op == MBLTF || q_op == CBLTF;
    wire [2:0] s0 = (lb0 == 2) ? {q_addr[2], 2'b0} : (lb0 == 1) ? {q_addr[2:1], 1'b0} : q_addr[2:0];
    reg  [5:0] off0;
    always @* case (q_op)
        MBLT:   off0 = offs;
        CBLTF:  off0 = (lb0 == 0) ? {4'b0, offs[1:0]} : (lb0 == 1) ? {5'b0, offs[0]} : 6'd0;
        default: off0 = {1'b0, offs[4:0]};
    endcase
    reg  [3:0]  op;
    reg  [1:0]  lb;
    reg  [28:0] adr;                                         // woordadres
    reg  [2:0]  s;                                           // eerste byte in dit woord
    reg  [14:0] rest;                                        // bytes te gaan
    reg  [15:0] q;                                           // plaats van byte 0 in de bron: bytes bij kleur, anders bits
    wire is_c = op[3:2] == 2'b11;
    wire is_f = op == MBLTFO || op == MBLTF || op == CBLTF;

    // ------------------------------------------------------------ bron: a8-a15 of de laatste vier FIFO-woorden
    reg  [31:0] ring [0:3];
    reg  [13:0] gehaald;
    wire [13:0] wi = is_c ? q[15:2] : {{3{q[15]}}, q[15:5]};
    wire [2:0]  over = 3'd7 - s;
    wire        slot = rest <= {11'b0, 1'b0, over} + 15'd1;  // laatste woord van de regel
    wire [2:0]  lst  = slot ? s + rest[2:0] - 3'd1 : 3'd7;   // laatste byte in dit woord
    wire [15:0] qe   = q + (is_c ? {13'b0, lst} : {13'b0, lst >> lb});
    wire [13:0] nodig = (is_c ? qe[15:2] : {{3{qe[15]}}, qe[15:5]}) + 14'd1;
    wire        heb  = !is_f || gehaald == nodig;
    reg  [2:0]  msk;
    always @* case (op)
        MBRUSH: msk = 3'd0;
        4'hC:   msk = (lb == 0) ? 3'd1 : (lb == 1) ? 3'd3 : 3'd7;
        4'hD:   msk = (lb == 0) ? 3'd3 : 3'd7;
        default: msk = 3'd7;
    endcase
    wire [2:0]  i0 = wi[2:0] & msk, i1 = (wi[2:0] + 3'd1) & msk, i2 = (wi[2:0] + 3'd2) & msk;
    wire [31:0] w0 = is_f ? ring[i0[1:0]] : pat[i0];
    wire [31:0] w1 = is_f ? ring[i1[1:0]] : pat[i1];
    wire [31:0] w2 = is_f ? ring[i2[1:0]] : pat[i2];
    wire [63:0] ms = {w0, w1} << q[4:0];
    wire [7:0]  bits = ms[63:56];
    wire [95:0] cs = {w0, w1, w2} << {q[1:0], 3'b0};
    wire [63:0] cbytes = cs[95:32];

    // ------------------------------------------------------------ één woord maken; index 7 = laagste adres
    reg  [63:0] data, wm;
    reg  [7:0]  gelijk, be;
    reg         deels, bit_k, key_k;
    wire [31:0] pat0 = pat[0];                               // achtergrondkleur van mbltfo
    integer i;
    reg  [2:0]  kol;
    always @* begin
        wm = {wmask, wmask};
        for (i = 0; i < 8; i = i + 1)                        // chroma-key: elke pixel tegen de lage bits van a2
            gelijk[7 - i] = cbytes[8 * (7 - i) +: 8] == kleur1[8 * ((lb == 0) ? 0 : (lb == 1) ? 1 - (i & 1) : 3 - (i & 3)) +: 8];
        deels = 0;
        data = 0;
        be = 0;
        kol = 0; bit_k = 0; key_k = 0;
        for (i = 0; i < 8; i = i + 1) begin
            kol = i[2:0] >> lb;
            bit_k = bits[3'd7 - kol];
            key_k = (lb == 0) ? gelijk[7 - i] : (lb == 1) ? &gelijk[6 - (i & 6) +: 2] : &gelijk[4 - (i & 4) +: 4];
            data[8 * (7 - i) +: 8] = is_c ? cbytes[8 * (7 - i) +: 8]
                                   : (op == MBLTFO && !bit_k) ? pat0[8 * (3 - (i & 3)) +: 8] : kleur1[8 * (3 - (i & 3)) +: 8];
            be[7 - i] = i[2:0] >= s && i[2:0] <= lst && wm[8 * (7 - i) +: 8] != 0
                     && (op == FILL || op == MBLTFO || (is_c ? !(op == CBLTF && fmt[3] && key_k) : bit_k));
            if (be[7 - i] && wm[8 * (7 - i) +: 8] != 8'hFF) deels = 1;
        end
    end

    // ------------------------------------------------------------ uitgang met lezen-wijzigen-schrijven
    reg         o_v, o_lees, o_wacht, o_uit;
    reg  [28:0] o_adr;
    reg  [7:0]  o_be;
    reg  [63:0] o_data;
    reg  [31:0] o_wm;
    wire        o_vrij = !o_v || (!o_lees && m_gnt);
    wire        maak = bezig && heb && o_vrij;
    assign m_req = o_v && !o_wacht;
    assign m_we = !o_lees;
    assign m_addr = {o_adr, 3'b0};
    assign m_be = o_be;
    assign m_wdata = o_data;
    assign idle = stil && !vol_rij && !o_v && !o_uit;
    assign fin_pop = !fin_leeg && (nul || (bezig && !heb));
    assign fifo_done = (maak && slot && is_f) || (nul && fin_pop) || (start && is_f0 && q_len == 0 && off0 == 0);

    always @(posedge clk) begin
        if (fin_pop) ring[gehaald[1:0]] <= fin_q0;
        if (rst) begin
            bezig <= 0; nul <= 0; gestart <= 0; o_v <= 0; o_lees <= 0; o_wacht <= 0; o_uit <= 0;
        end else begin
            if (pop) gestart <= 0;
            else if (start) gestart <= 1;
            if (start) begin
                bezig <= q_len != 0;
                nul <= q_len == 0 && is_f0 && off0 != 0;     // lengte 0 met offset: het eerste woord vervalt wel
            end else if (nul) nul <= !fin_pop;
            else if (maak && slot) bezig <= 0;

            if (o_vrij) begin
                o_v <= maak && be != 0;
                o_lees <= maak && deels;
            end else if (o_lees) begin
                if (m_gnt) o_wacht <= 1;
                else if (o_wacht && m_ack) begin o_wacht <= 0; o_lees <= 0; end
            end
            if (m_gnt) o_uit <= 1;
            else if (m_ack) o_uit <= 0;
        end
        if (start) begin
            op <= q_op; lb <= lb0; adr <= q_addr[31:3]; s <= s0; gehaald <= 0;
            rest <= {2'b0, q_len} << lb0;
            q <= is_c0 ? ({10'b0, off0} << lb0) - {13'b0, s0} : {10'b0, off0} - {13'b0, s0 >> lb0};
        end else begin
            if (fin_pop) gehaald <= gehaald + 1'b1;
            if (maak) begin
                adr <= adr + 1'b1; s <= 0;
                rest <= rest - {12'b0, over} - 15'd1;
                q <= q + (is_c ? 16'd8 : 16'd8 >> lb);
            end
        end
        if (o_vrij) begin o_adr <= adr; o_be <= be; o_data <= data; o_wm <= wmask; end
        else if (o_wacht && m_ack) o_data <= (o_data & {o_wm, o_wm}) | (m_rdata & ~{o_wm, o_wm});
    end
endmodule
`default_nettype wire
