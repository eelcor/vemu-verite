// rv_brug.sv - alles wat een VexiiRiscv-kern van de machine ziet: DDR4, de PCI-poort, klok, toetsen en de tellers van het geluid. Eigen werk; zie docs/RISCV.md.
//
// Drie AXI-poorten aan de kant van de kern (clk): instructies (f), gegevens via de cache (d) en alles buiten de cache om (c). Aan de andere kant (g_clk) een
// geheugenpoort zoals die van ddr4_mem.sv, met antwoorden op volgorde, en een PCI-poort zoals die van vrt_host.sv. Geen kern van derden in dit bestand.
//   80000000 geheugen, via de caches: adres 0 van de geheugenpoort
//   10000000 I/O-poorten van de PCI-kant (CF8 en CFC), 64 KB
//   10010000 eigen registers, zie onderaan
//   11000000 geheugen buiten de caches om, voor wat de host leest: de eerste MB van het geheugen (tekst op B8000), en vanaf 11100000 dat op 0F100000 (geluid)
//   12000000 tot 20000000: geheugen van de PCI-kaarten, zelfde adres op de bus
// Alles gaat op volgorde door een rij naar het geheugen en een naar de PCI-kant. Schrijven is klaar zodra het in de rij staat; een leesactie erna haalt het niet in.
// Tussen de twee rijen is er geen volgorde. Losse acties zijn hooguit 32 bits. De caches vragen hele regels, vanaf het begin van een regel [M].
`default_nettype none
module rv_brug (
    input  wire         clk, rst,
    input  wire         f_arvalid, input  wire [31:0] f_araddr, input wire [7:0] f_arlen, output wire f_arready,
    output wire         f_rvalid, input  wire         f_rready, output wire f_rlast,
    input  wire         d_arvalid, input  wire [31:0] d_araddr, input wire [7:0] d_arlen, input wire [1:0] d_arid, output wire d_arready,
    output wire         d_rvalid, input  wire         d_rready, output wire d_rlast, output wire [1:0] d_rid,
    input  wire         d_awvalid, input  wire [31:0] d_awaddr, input wire [1:0] d_awid, output wire d_awready,
    input  wire         d_wvalid, input  wire [63:0] d_wdata, input wire [7:0] d_wstrb, input wire d_wlast, output wire d_wready,
    output reg          d_bvalid, input  wire         d_bready, output reg [1:0] d_bid,
    input  wire         c_arvalid, input  wire [31:0] c_araddr, output wire c_arready,
    output wire         c_rvalid, input  wire         c_rready,
    input  wire         c_awvalid, input  wire [31:0] c_awaddr, output wire c_awready,
    input  wire         c_wvalid, input  wire [63:0] c_wdata, input wire [7:0] c_wstrb, output wire c_wready,
    output reg          c_bvalid, input  wire         c_bready,
    output wire [63:0]  rdata, c_rdata,                      // rdata: voor f en d
    // geheugen
    input  wire         g_clk, g_rst,
    output reg          g_req, g_we,
    output reg   [30:0] g_addr,
    output reg   [7:0]  g_be,
    output reg   [63:0] g_wd,
    input  wire         g_gnt, g_rv,
    input  wire  [63:0] g_rd,
    // PCI, een opdracht tegelijk
    output reg          b_req, bus_we, bus_io,
    output reg   [31:2] bus_addr,
    output reg   [3:0]  bus_be,
    output reg   [31:0] bus_wd,
    input  wire         b_ack,
    input  wire  [31:0] b_rd,
    // in de klok van het geheugen
    input  wire         t_v,                                 // toets (set 1)
    input  wire  [7:0]  t_d,
    input  wire  [1:0]  stand,
    output reg   [31:0] gel_n, gel_luid,
    output reg   [31:0] venster,                             // {begin van het scherm, cursor}
    output reg   [7:0]  post,
    output reg          klaar                                // het programma is gestopt
);
    parameter integer TIK = 100;                             // klokslagen van g_clk per microseconde
    localparam F = 2'd0, D = 2'd1, C = 2'd2;
    // ------------------------------------------------------------ kant van de kern: een opdracht per klok de rij in; schrijven gaat voor en houdt lezen tegen
    reg          m_w, p_w;                                   // naar de rij van het geheugen en die van de PCI-kant
    reg  [107:0] m_d;                                        // {schrijven, wie, id, aantal - 1, adres / 8, bytes, gegevens}: 1 + 2 + 2 + 3 + 28 + 8 + 64
    reg  [66:0]  p_d;                                        // {schrijven, adres / 4, bytes, gegevens}
    wire [5:0]   m_weg, p_weg;
    reg  [5:0]   m_n, p_n;
    reg          m_ok, p_ok;
    reg          schrijft, c_open;                           // bezig met een regel; er is een losse leesactie onderweg
    reg  [31:3]  s_a;
    reg  [1:0]   s_id;
    wire         vrij = !schrijft && m_ok;
    assign d_awready = vrij && !d_bvalid;
    wire         neem_aw = d_awvalid && d_awready;
    assign d_wready = schrijft && m_ok;
    wire         neem_w = d_wvalid && d_wready;
    wire         c_ok = !schrijft && m_ok && p_ok && !d_awvalid;
    wire         neem_cw = c_ok && c_awvalid && c_wvalid && !c_bvalid;
    assign c_awready = neem_cw, c_wready = neem_cw;
    assign c_arready = c_ok && !c_open && !(c_awvalid && c_wvalid);
    wire         neem_cr = c_arvalid && c_arready;
    assign d_arready = vrij && !d_awvalid && !(c_awvalid && c_wvalid) && !(c_arvalid && !c_open);
    wire         neem_dr = d_arvalid && d_arready;
    assign f_arready = d_arready && !d_arvalid;
    wire         neem_fr = f_arvalid && f_arready;
    wire [31:0]  c_a = neem_cw ? c_awaddr : c_araddr;
    wire         c_mem = c_a[31:24] == 8'h11;
    always @(posedge clk) begin
        m_w <= 0; p_w <= 0;
        m_ok <= m_n - m_weg < 6'd28; p_ok <= p_n - p_weg < 6'd28;      // m_ok loopt twee klokken achter; daarom de ruimte
        if (neem_aw) begin schrijft <= 1; s_a <= d_awaddr[31:3]; s_id <= d_awid; end
        if (neem_w) begin
            m_w <= 1; m_d <= {1'b1, D, 2'd0, 3'd0, s_a[30:3], d_wstrb, d_wdata}; s_a <= s_a + 29'd1;
            if (d_wlast) begin schrijft <= 0; d_bvalid <= 1; d_bid <= s_id; end
        end
        if (d_bvalid && d_bready) d_bvalid <= 0;
        if (c_bvalid && c_bready) c_bvalid <= 0;
        if (neem_cw) c_bvalid <= 1;
        if (neem_cr) c_open <= 1;
        if (neem_cw || neem_cr) begin
            m_w <= c_mem; p_w <= !c_mem;
            m_d <= {neem_cw, C, 2'd0, 3'd0, c_a[23:20] == 0 ? 7'd0 : 7'h0F, c_a[23:3], c_wstrb, c_wdata};
            p_d <= {neem_cw, c_a[31:2], neem_cr ? 4'hF : c_a[2] ? c_wstrb[7:4] : c_wstrb[3:0], c_a[2] ? c_wdata[63:32] : c_wdata[31:0]};
        end
        if (neem_dr) begin m_w <= 1; m_d <= {1'b0, D, d_arid, d_arlen[2:0], d_araddr[30:3], 72'd0}; end
        if (neem_fr) begin m_w <= 1; m_d <= {1'b0, F, 2'd0, f_arlen[2:0], f_araddr[30:3], 72'd0}; end
        if (c_rvalid && c_rready) c_open <= 0;
        m_n <= m_n + m_w; p_n <= p_n + p_w;
        if (rst) begin m_w <= 0; p_w <= 0; m_ok <= 0; p_ok <= 0; m_n <= 0; p_n <= 0; schrijft <= 0; c_open <= 0; d_bvalid <= 0; c_bvalid <= 0; end
    end

    // antwoorden: van het geheugen {laatste, wie, id, gegevens}, met een register ervoor; van de PCI-kant 32 bits
    wire         a_leeg, q_leeg;
    wire [68:0]  a_q;
    wire [31:0]  p_q;
    reg          u_v;
    reg  [68:0]  u;
    wire         u_weg = u[67:66] == F ? f_rready : u[67:66] == D ? d_rready : c_rready;
    wire         a_pop = !a_leeg && (!u_v || u_weg);
    wire         u_c = u_v && u[67:66] == C;
    always @(posedge clk) begin
        if (a_pop) begin u_v <= 1; u <= a_q; end else if (u_weg) u_v <= 0;
        if (rst) u_v <= 0;
    end
    assign f_rvalid = u_v && u[67:66] == F, d_rvalid = u_v && u[67:66] == D, c_rvalid = u_c || !q_leeg;
    assign f_rlast = u[68], d_rlast = u[68], d_rid = u[65:64], rdata = u[63:0], c_rdata = u_c ? u[63:0] : {p_q, p_q};

    // ------------------------------------------------------------ kant van het geheugen
    wire         m_leeg, m_pop, p_leeg;
    wire [107:0] mq;
    wire [66:0]  pq;
    wire [6:0]   a_weg;
    voodoo_rij #(.B(108), .A(5)) m_rij (.w_clk(clk), .w_rst(rst), .w(m_w), .d(m_d), .vol(), .weg(m_weg), .r_clk(g_clk), .r_rst(g_rst), .r(m_pop), .q(mq), .leeg(m_leeg));
    reg  [6:0]   vraag_n;                                    // gevraagde woorden; er komt alleen een vraag bij als het antwoord zeker past
    reg  [2:0]   over;
    reg  [6:0]   label [0:15];                               // {wie, id, aantal - 1} van elke open leesopdracht
    reg  [3:0]   lw, lr;
    reg  [2:0]   r_i;
    wire [6:0]   lb = label[lr];
    wire [6:0]   open_w = vraag_n - a_weg;
    wire [3:0]   open_l = lw - lr;
    assign m_pop = !m_leeg && (!g_req || g_gnt && over == 0) && (mq[107] || open_w <= 7'd56 && open_l != 4'd15);
    always @(posedge g_clk) begin
        if (g_req && g_gnt) begin if (over == 0) g_req <= 0; else begin over <= over - 3'd1; g_addr <= g_addr + 31'd8; end end
        if (m_pop) begin
            g_req <= 1; g_we <= mq[107]; g_addr <= {mq[99:72], 3'd0}; g_be <= mq[71:64]; g_wd <= mq[63:0]; over <= mq[107] ? 3'd0 : mq[102:100];
            if (!mq[107]) begin label[lw] <= mq[106:100]; lw <= lw + 4'd1; vraag_n <= vraag_n + {4'd0, mq[102:100]} + 7'd1; end
        end
        if (g_rv) begin if (r_i == lb[2:0]) begin r_i <= 0; lr <= lr + 4'd1; end else r_i <= r_i + 3'd1; end
        if (g_rst) begin g_req <= 0; over <= 0; lw <= 0; lr <= 0; r_i <= 0; vraag_n <= 0; end
    end
    voodoo_rij #(.B(69), .A(6)) a_rij (.w_clk(g_clk), .w_rst(g_rst), .w(g_rv), .d({r_i == lb[2:0], lb[6:3], g_rd}), .vol(), .weg(a_weg), .r_clk(clk), .r_rst(rst), .r(a_pop), .q(a_q), .leeg(a_leeg));

    // ------------------------------------------------------------ kant van PCI, en de eigen registers:
    //   0 microseconden, laag (houdt hoog vast)   4 microseconden, hoog   8 toets: {er was er een, 0, code}   C klaar, en de laatste byte is de uitgangscode
    //   10 regels geluid tot nu toe   14 tot en met de laatste met beweging   18 stand van de klok   1C begin van het tekstscherm en cursor, voor de host
    reg          p_pop, w_v;
    reg  [31:0]  w_d;
    voodoo_rij #(.B(67), .A(5)) p_rij (.w_clk(clk), .w_rst(rst), .w(p_w), .d(p_d), .vol(), .weg(p_weg), .r_clk(g_clk), .r_rst(g_rst), .r(p_pop), .q(pq), .leeg(p_leeg));
    voodoo_rij #(.B(32), .A(2)) q_rij (.w_clk(g_clk), .w_rst(g_rst), .w(w_v), .d(w_d), .vol(), .weg(), .r_clk(clk), .r_rst(rst), .r(c_rvalid && c_rready && !u_c), .q(p_q), .leeg(q_leeg));
    reg          p_v;                                        // register achter de rij
    reg  [66:0]  p;
    wire [31:0]  pa = {p[65:36], 2'b00};
    wire         eigen = pa[31:16] == 16'h1001;
    reg  [6:0]   tik;
    reg  [63:0]  us;
    reg  [31:0]  us_h;
    reg  [7:0]   toets [0:15];
    reg  [3:0]   kw, kr;
    always @* p_pop = !p_leeg && !p_v;
    always @(posedge g_clk) begin
        w_v <= 0;
        if (tik == TIK - 1) begin tik <= 0; us <= us + 64'd1; end else tik <= tik + 7'd1;
        if (t_v && kw + 4'd1 != kr) begin toets[kw] <= t_d; kw <= kw + 4'd1; end
        if (p_pop) begin p <= pq; p_v <= 1; end
        if (p_v && !eigen && !b_req) begin b_req <= 1; bus_we <= p[66]; bus_io <= pa[31:16] == 16'h1000; bus_addr <= pa[31:16] == 16'h1000 ? {16'd0, pa[15:2]} : pa[31:2]; bus_be <= p[35:32]; bus_wd <= p[31:0]; end
        if (b_req && b_ack) begin b_req <= 0; p_v <= 0; w_v <= !p[66]; w_d <= b_rd; end
        if (p_v && eigen) begin
            p_v <= 0; w_v <= !p[66];
            if (p[66]) case (pa[4:2])
                3'd3: begin klaar <= 1; post <= p[7:0]; end
                3'd4: gel_n <= p[31:0];
                3'd5: gel_luid <= p[31:0];
                3'd7: venster <= p[31:0];
                default: ;
            endcase
            else case (pa[4:2])
                3'd0: begin w_d <= us[31:0]; us_h <= us[63:32]; end
                3'd1: w_d <= us_h;
                3'd2: begin w_d <= kw != kr ? {24'h800000, toets[kr]} : 32'd0; if (kw != kr) kr <= kr + 4'd1; end
                3'd6: w_d <= {30'd0, stand};
                default: w_d <= 32'h52560001;
            endcase
        end
        if (g_rst) begin b_req <= 0; p_v <= 0; tik <= 0; us <= 0; kw <= 0; kr <= 0; gel_n <= 0; gel_luid <= 0; venster <= 0; post <= 0; klaar <= 0; end
    end
endmodule
`default_nettype wire
