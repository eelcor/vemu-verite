// sdram.sv - regeling voor 4 MB SDRAM van 64 bits breed, zoals op een V2x00-kaart: 2 banken, 1024 rijen, 256 kolommen.
//
// Tijden [S] tabel 5.13a: RAS minstens 6 cycli, precharge 3, latentie 3. [A] RCD 3, herstel na schrijven 2, verversen 9 cycli, en het
// geheugen loopt op dezelfde klok als de chip (op de echte kaart is dat een eigen klok, MClk).
// Bank = XOR van adresbits 21:11, zodat beeld en Z-buffer meestal niet steeds dezelfde bank openen. [S] De chip kan dit ook (MemAdrSwizzle),
// [A] maar hoe precies staat er niet bij.
// Eén opdracht per cyclus. Rijen blijven open; terwijl de voorste aanvraag bezig is, kan de rij van de volgende in de andere bank al open.
// SGRAM-blokvullingen (8 kolommen tegelijk) zitten er niet in.
`default_nettype none
module vrt_sdram #(parameter RCD = 3, RP = 3, RAS = 6, CL = 3, WR = 2, RFC = 9, VERVERS = 900, START = 20) (
    input  wire         clk, rst,
    input  wire         m_req, m_we,
    input  wire  [31:0] m_addr,
    input  wire  [7:0]  m_be,
    input  wire  [63:0] m_wdata,
    output wire         m_gnt, m_rv,
    output reg   [63:0] m_rdata,
    // naar de geheugenchips; alles komt uit een register
    output reg          ras_n, cas_n, we_n, ba,
    output reg   [10:0] ma,                                  // A10 bij precharge = alle banken
    output reg   [7:0]  dqm,                                 // 1 = byte niet schrijven
    output reg          dq_oe,
    output reg   [63:0] dq_o,
    input  wire  [63:0] dq_i
);
    // wachtrij: {we, buiten, rij, bank, kolom, be, data}
    reg  [92:0] r [0:3];
    reg  [1:0]  rp, wp;
    reg  [2:0]  aantal;
    reg         begonnen;
    assign m_gnt = aantal != 3'd4 && begonnen;
    wire        h_we, h_leeg, h_b, n_we, n_leeg, n_b;
    wire [9:0]  h_rij, n_rij;
    wire [7:0]  h_kol, h_be, n_kol, n_be;
    wire [63:0] h_d, n_d;
    wire [1:0]  rn = rp + 2'd1;
    assign {h_we, h_leeg, h_rij, h_b, h_kol, h_be, h_d} = r[rp];
    assign {n_we, n_leeg, n_rij, n_b, n_kol, n_be, n_d} = r[rn];
    wire        h_v = aantal != 0, n_v = aantal > 3'd1;

    reg  [1:0]  open;
    reg  [9:0]  rij [0:1];
    reg  [3:0]  t_cas [0:1], t_pre [0:1], t_act [0:1];       // cycli tot de opdracht in deze bank mag
    reg  [3:0]  t_wr;                                        // cycli tot de databus vrij is om te schrijven
    reg  [15:0] t_ver;
    reg         ver;                                         // er moet ververst worden
    reg  [3:0]  t_ref;
    reg  [2:0]  stap;                                        // opstarten
    reg  [15:0] t_start;
    reg  [CL+1:0] l_v, l_leeg;                               // leesacties onderweg
    assign m_rv = l_v[CL+1];

    wire h_raak = open[h_b] && rij[h_b] == h_rij;
    wire h_cas = h_v && !ver && h_raak && t_cas[h_b] == 0 && (!h_we || t_wr == 0);
    wire h_pre = h_v && !ver && open[h_b] && !h_raak && t_pre[h_b] == 0;
    wire h_act = h_v && !ver && !open[h_b] && t_act[h_b] == 0;
    wire n_an  = n_v && !ver && n_b != h_b && !h_cas && !h_pre && !h_act;
    wire n_pre = n_an && open[n_b] && rij[n_b] != n_rij && t_pre[n_b] == 0;
    wire n_act = n_an && !open[n_b] && t_act[n_b] == 0;
    wire v_pre = ver && open != 0 && (!open[0] || t_pre[0] == 0) && (!open[1] || t_pre[1] == 0);
    wire v_ref = ver && open == 0 && t_act[0] == 0 && t_act[1] == 0;
    wire d_pre = h_pre || n_pre, d_act = h_act || n_act;
    wire d_b = (h_pre || h_act) ? h_b : n_b;
    wire [9:0] d_rij = h_act ? h_rij : n_rij;

    integer b;
    always @(posedge clk) begin
        {ras_n, cas_n, we_n} <= 3'b111; dq_oe <= 0; dqm <= 8'h00;
        for (b = 0; b < 2; b = b + 1) begin
            if (t_cas[b] != 0) t_cas[b] <= t_cas[b] - 4'd1;
            if (t_pre[b] != 0) t_pre[b] <= t_pre[b] - 4'd1;
            if (t_act[b] != 0) t_act[b] <= t_act[b] - 4'd1;
        end
        if (t_wr != 0) t_wr <= t_wr - 4'd1;
        l_v <= {l_v[CL:0], h_cas && !h_we && begonnen}; l_leeg <= {l_leeg[CL:0], h_leeg};
        m_rdata <= l_leeg[CL] ? 64'd0 : dq_i;

        if (m_req && m_gnt) begin
            r[wp] <= {m_we, m_addr[31:22] != 0, m_addr[21:12], ^m_addr[21:11], m_addr[10:3], m_be, m_wdata}; wp <= wp + 2'd1;
        end
        if (begonnen && h_cas) rp <= rp + 2'd1;
        aantal <= aantal + {2'b0, m_req && m_gnt} - {2'b0, begonnen && h_cas};

        if (t_ver == 0) begin t_ver <= VERVERS; ver <= 1; end else t_ver <= t_ver - 16'd1;
        if (begonnen) begin
            if (h_cas) begin
                {ras_n, cas_n, we_n} <= {2'b10, !h_we}; ba <= h_b; ma <= {3'b0, h_kol};
                dqm <= h_we ? (h_leeg ? 8'hFF : ~h_be) : 8'h00; dq_oe <= h_we; dq_o <= h_d;
                if (h_we) begin if (t_pre[h_b] < WR) t_pre[h_b] <= WR; end
                else begin t_wr <= CL + 1; if (t_pre[h_b] < 2) t_pre[h_b] <= 4'd1; end
            end
            if (d_pre) begin {ras_n, cas_n, we_n} <= 3'b010; ba <= d_b; ma <= 0; open[d_b] <= 0; t_act[d_b] <= RP - 1; end
            if (d_act) begin
                {ras_n, cas_n, we_n} <= 3'b011; ba <= d_b; ma <= {1'b0, d_rij}; open[d_b] <= 1; rij[d_b] <= d_rij;
                t_cas[d_b] <= RCD - 1; t_pre[d_b] <= RAS - 1;
            end
            if (v_pre) begin {ras_n, cas_n, we_n} <= 3'b010; ma <= 11'h400; open <= 0; t_act[0] <= RP - 1; t_act[1] <= RP - 1; end
            if (v_ref) begin {ras_n, cas_n, we_n} <= 3'b001; ver <= 0; t_act[0] <= RFC - 1; t_act[1] <= RFC - 1; end
        end else if (t_start != 0) t_start <= t_start - 16'd1;
        else begin                                           // precharge, twee keer verversen, instelling zetten
            stap <= stap + 3'd1; t_start <= RFC;
            case (stap)
                3'd0: begin {ras_n, cas_n, we_n} <= 3'b010; ma <= 11'h400; end
                3'd1, 3'd2: {ras_n, cas_n, we_n} <= 3'b001;
                3'd3: begin {ras_n, cas_n, we_n} <= 3'b000; ba <= 0; ma <= CL << 4; end     // burst 1
                default: begin begonnen <= 1; t_ver <= VERVERS; ver <= 0; end
            endcase
        end
        if (rst) begin
            {ras_n, cas_n, we_n} <= 3'b111; begonnen <= 0; stap <= 0; t_start <= START; open <= 0; rp <= 0; wp <= 0; aantal <= 0; l_v <= 0;
            t_wr <= 0; ver <= 0; t_ver <= VERVERS; dq_oe <= 0;
            for (b = 0; b < 2; b = b + 1) begin t_cas[b] <= 0; t_pre[b] <= 0; t_act[b] <= 0; end
        end
    end
endmodule
`default_nettype wire
