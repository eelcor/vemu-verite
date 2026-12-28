// voodoo.sv - een Voodoo 1 (met de macro VOODOO2 een Voodoo 2) als PCI-kaart: voodoo_host.sv met de chip zSST (github.com/nand2mario/zSST, Apache 2.0, niet meegeleverd).
// Beeld en diepte staan in de eerste 4 MB vanaf BASIS, texturen in de volgende 4 MB, bij een Voodoo 2 die van de tweede textuureenheid in de 4 MB daarna. Bus en geheugen op clk, de chip op v_clk.
// De beelduitvoer leest 565 rechtstreeks uit het geheugen. De gammatabel van de chip gaat er daarom los naartoe: gam_we schrijft steeds opnieuw {rood, groen, blauw}
// voor kleurwaarde gam_a (6 bits; rood en blauw gebruiken de bovenste 5), alle 64 in ongeveer 10 us.
`default_nettype none
module voodoo #(parameter [4:0] SLOT = 5'd10, parameter ALLEEN = 0, parameter [31:0] BASIS = 32'd0, parameter integer BEELD = 833_333, parameter integer LANG = 15) (
    input  wire         clk, v_clk, rst,
    input  wire         b_req, b_we, b_io,
    input  wire  [31:2] b_addr,
    input  wire  [3:0]  b_be,
    input  wire  [31:0] b_wd,
    output wire         mijn, b_ack,
    output wire  [31:0] b_rd,
    input  wire         k_v,                                 // koppeling met de Vérité, zie voodoo_host.sv
    input  wire  [31:0] k_d,
    output wire         k_pop, k_aan,
    output wire         m_req, m_we,
    output wire  [31:0] m_addr,
    output wire  [7:0]  m_be,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt, m_rv,
    input  wire  [63:0] m_rdata,
    output wire  [31:0] zicht,
    output wire  [15:0] stap_b,
    output wire  [10:0] breed, hoog,
    output wire  [7:0]  beeld_n,
    output wire         aan,
    input  wire         stop,                                // zie voodoo_host.sv
    output wire         onrust,
    output wire  [7:0]  straal_n,
    output wire  [31:0] m_bezig, m_wacht, m_woord,           // meten, zie voodoo_host.sv
    output wire  [15:0] rij_n,
    output reg          gam_we,
    output reg   [5:0]  gam_a,
    output reg   [23:0] gam_d
);
    import sst1_pkg::*;
    wire         v_rst_n, v_init, v_remap, v_mem, v_req, v_ready, v_we, v_rsp, q_valid, q_ready, a_valid, a_ready, a_last, v_terug, v_wissel, v_aan, v_bezig;
    wire  [23:0] v_addr;
    wire  [31:0] v_wd;
    wire  [3:0]  v_be;
    wire  [127:0] a_rd;
    wire  [7:0]  a_tag;
    wire  [11:0] v_lijn;
    wire  [1:0]  kader;
`ifdef VOODOO2
    localparam V2 = 1;
`else
    localparam V2 = 0;
`endif
    // tussen de lange rij en de chip; bij een Voodoo 1 zijn dit gewoon draden
    wire         c_req, c_ready, c_we, c_rsp, c_bezig, rij_aan, halve_tegel;
    wire  [23:0] c_addr, rij_ptr;
    wire  [31:0] c_wd, v_rd;
    wire  [3:0]  c_be;
    sst1_host_req_t h;
    sst1_host_rsp_t hr;
    sst1_mem_req_t  q;
    sst1_mem_rsp_t  a;
    assign h = '{addr: c_addr, wdata: c_wd, be: c_be, write: c_we};
`ifdef VOODOO2
    wire         voor_bezig;
    assign v_bezig = c_bezig || voor_bezig;
    voodoo2_voor voor (.clk(v_clk), .rst_n(v_rst_n), .init_aan(v_init), .i_req(v_req), .i_ready(v_ready), .i_addr(v_addr), .i_wd(v_wd), .i_be(v_be), .i_we(v_we), .i_rsp(v_rsp), .i_rd(v_rd),
        .o_req(c_req), .o_ready(c_ready), .o_addr(c_addr), .o_wd(c_wd), .o_be(c_be), .o_we(c_we), .o_rsp(c_rsp), .o_rd(hr.rdata), .lijn(v_lijn), .rij_aan(rij_aan), .rij_ptr(rij_ptr), .halve_tegel(halve_tegel), .bezig(voor_bezig));
`else
    assign c_req = v_req, v_ready = c_ready, c_addr = v_addr, c_wd = v_wd, c_be = v_be, c_we = v_we, v_rsp = c_rsp, v_rd = hr.rdata, v_bezig = c_bezig, rij_aan = 1'b0, rij_ptr = 24'd0, halve_tegel = 1'b0;
`endif
    assign a = '{rdata: a_rd, tag: a_tag, last: a_last, error: 1'b0};
    voodoo_host #(.SLOT(SLOT), .ALLEEN(ALLEEN), .BASIS(BASIS), .BEELD(BEELD), .LANG(LANG), .V2(V2)) host (.v_rij_aan(rij_aan), .v_halve(halve_tegel), .v_rij_ptr(rij_ptr), .k_v(k_v), .k_d(k_d), .k_pop(k_pop), .k_aan(k_aan), .clk(clk), .rst(rst), .b_req(b_req), .b_we(b_we), .b_io(b_io), .b_addr(b_addr), .b_be(b_be), .b_wd(b_wd), .mijn(mijn), .b_ack(b_ack), .b_rd(b_rd),
        .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_be(m_be), .m_wdata(m_wdata), .m_gnt(m_gnt), .m_rv(m_rv), .m_rdata(m_rdata), .zicht(zicht), .stap_b(stap_b), .breed(breed), .hoog(hoog), .beeld_n(beeld_n), .aan(aan), .stop(stop), .onrust(onrust), .straal_n(straal_n),
        .v_clk(v_clk), .v_rst_n(v_rst_n), .v_init(v_init), .v_remap(v_remap), .v_mem(v_mem), .v_req(v_req), .v_ready(v_ready), .v_addr(v_addr), .v_wd(v_wd), .v_be(v_be), .v_we(v_we), .v_rsp(v_rsp), .v_rd(v_rd),
        .q_valid(q_valid), .q_ready(q_ready), .q_we(q.write), .q_addr(q.addr[31:0]), .q_wd(q.wdata), .q_be(q.wstrb), .q_beats(q.beats), .q_tag(q.tag),
        .a_valid(a_valid), .a_ready(a_ready), .a_rd(a_rd), .a_tag(a_tag), .a_last(a_last), .v_terug(v_terug), .v_lijn(v_lijn), .v_bezig(v_bezig), .m_bezig(m_bezig), .m_wacht(m_wacht), .m_woord(m_woord), .rij_n(rij_n), .v_wissel(v_wissel), .v_aan(v_aan), .v_kader(kader[0]));
    // elke kleurwaarde staat acht tikken stil; het woord staat al stil als het wisselbit aan de andere kant aankomt
    reg  [8:0]  vg;
    reg  [29:0] vg_q;
    reg         vg_t, g1, g2, g3;
    wire [23:0] v_rgb;
    always @(posedge v_clk) begin
        vg <= vg + 9'd1; if (vg[2:0] == 3'd6) begin vg_q <= {vg[8:3], v_rgb}; vg_t <= !vg_t; end
        if (!v_rst_n) begin vg <= 0; vg_t <= 0; end
    end
    always @(posedge clk) begin
        {g3, g2, g1} <= {g2, g1, vg_t}; gam_we <= g3 != g2; if (g3 != g2) {gam_a, gam_d} <= vg_q;
        if (rst) begin g1 <= 0; g2 <= 0; g3 <= 0; gam_we <= 0; end
    end
    // memory_writes_idle = 1: de geheugenbrug houdt de volgorde vast, een leesactie ziet dus altijd wat ervoor geschreven is.
    sst1_device #(.PERF_COUNTER_BITS(32)) chip (.clk(v_clk), .reset_n(v_rst_n), .init_write_enable(v_init), .init_remap_enable(v_remap), .memory_enable(v_mem), .memory_writes_idle(1'b1),
        .fbi_memory_base(40'd0), .fbi_memory_size(24'h400000), .texture_memory_base(40'h400000), .texture_memory_size(24'h400000), .v_retrace(v_terug), .v_retrace_count(v_lijn),
        .scanout_rgb565({vg[8:4], vg[8:3], vg[8:4]}), .scanout_rgb888(v_rgb), .displayed_buffer(kader), .swaps_pending(), .swap_event(v_wissel), .video_frame_count(), .video_hsync_register(), .video_vsync_register(), .video_backporch_register(), .video_dimensions_register(), .video_active(v_aan), .perf_fbi_active(),
`ifdef VOODOO2
        .halve_tegel(halve_tegel),
`endif
        .host_req_valid(c_req), .host_req_ready(c_ready), .host_req(h), .host_rsp_valid(c_rsp), .host_rsp_ready(1'b1), .host_rsp(hr),
        .mem_req_valid(q_valid), .mem_req_ready(q_ready), .mem_req(q), .mem_rsp_valid(a_valid), .mem_rsp_ready(a_ready), .mem_rsp(a),
        .debug_host_event_valid(), .debug_host_event(), .fifo_free(), .busy(c_bezig), .pixels_in(), .chroma_fail(), .zfunc_fail(), .afunc_fail(), .pixels_out(), .last_alpha(), .last_w(),
        .perf_snapshot(1'b0), .perf_clear(1'b0), .perf_read_index(7'd0), .perf_read_data(), .perf_pending());
endmodule
`default_nettype wire
