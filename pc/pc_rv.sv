// pc_rv.sv - de machine met een RISC-V in plaats van de DOS-pc: een VexiiRiscv-kern (MIT, niet meegeleverd) met zijn caches achter rv_brug.sv. Zie docs/RISCV.md.
// Begint na de reset op 80000000, waar de host het programma heeft neergezet. Zelfde klokken en geheugen- en PCI-poort als pc_dos.sv.
`default_nettype none
module pc_rv (
    input  wire         clk, rst_n,
    input  wire  [1:0]  stand,
    output wire  [31:0] eip,                                 // de regel met instructies die het laatst is opgehaald
    output wire  [7:0]  post,
    output wire         klaar,
    output wire  [15:0] scherm, cursor,
    output wire  [31:0] gel_n, gel_luid,
    input  wire         g_clk, g_rst,
    output wire         g_req, g_we,
    output wire  [30:0] g_addr,
    output wire  [7:0]  g_be,
    output wire  [63:0] g_wd,
    input  wire         g_gnt, g_rv,
    input  wire  [63:0] g_rd,
    input  wire         t_v,
    input  wire  [7:0]  t_d,
    output wire         b_req, bus_we, bus_io,
    output wire  [31:2] bus_addr,
    output wire  [3:0]  bus_be,
    output wire  [31:0] bus_wd,
    input  wire         b_ack,
    input  wire  [31:0] b_rd
);
    reg          rst = 1;
    always @(posedge clk) rst <= !rst_n;
    wire         f_arv, f_aro, f_rv, f_rr, f_rl, d_arv, d_aro, d_rv, d_rr, d_rl, d_awv, d_awo, d_wv, d_wo, d_wl, d_bv, d_br, c_arv, c_aro, c_rv, c_rr, c_awv, c_awo, c_wv, c_wo, c_bv, c_br;
    wire [31:0]  f_ara, d_ara, d_awa, c_ara, c_awa;
    wire [7:0]   f_arl, d_arl, d_ws, c_ws;
    wire [1:0]   d_ari, d_ri, d_awi, d_bi;
    wire [63:0]  d_wd, c_wd, rd, c_rd;
    reg  [31:0]  haal;                                       // naar de klok van het geheugen gaat hij zonder meer over: alleen om te kijken
    always @(posedge clk) if (f_arv && f_aro) haal <= f_ara;
    assign eip = haal;
    VexiiRiscv kern (.clk(clk), .reset(rst), .PrivilegedPlugin_logic_rdtime(64'd0), .PrivilegedPlugin_logic_harts_0_int_m_timer(1'b0), .PrivilegedPlugin_logic_harts_0_int_m_software(1'b0), .PrivilegedPlugin_logic_harts_0_int_m_external(1'b0),
        .FetchL1Axi4Plugin_logic_axi_ar_valid(f_arv), .FetchL1Axi4Plugin_logic_axi_ar_ready(f_aro), .FetchL1Axi4Plugin_logic_axi_ar_payload_addr(f_ara), .FetchL1Axi4Plugin_logic_axi_ar_payload_len(f_arl),
        .FetchL1Axi4Plugin_logic_axi_ar_payload_size(), .FetchL1Axi4Plugin_logic_axi_ar_payload_burst(), .FetchL1Axi4Plugin_logic_axi_ar_payload_cache(), .FetchL1Axi4Plugin_logic_axi_ar_payload_prot(),
        .FetchL1Axi4Plugin_logic_axi_r_valid(f_rv), .FetchL1Axi4Plugin_logic_axi_r_ready(f_rr), .FetchL1Axi4Plugin_logic_axi_r_payload_data(rd), .FetchL1Axi4Plugin_logic_axi_r_payload_resp(2'd0), .FetchL1Axi4Plugin_logic_axi_r_payload_last(f_rl),
        .LsuL1Axi4Plugin_logic_axi_ar_valid(d_arv), .LsuL1Axi4Plugin_logic_axi_ar_ready(d_aro), .LsuL1Axi4Plugin_logic_axi_ar_payload_addr(d_ara), .LsuL1Axi4Plugin_logic_axi_ar_payload_id(d_ari), .LsuL1Axi4Plugin_logic_axi_ar_payload_len(d_arl),
        .LsuL1Axi4Plugin_logic_axi_ar_payload_size(), .LsuL1Axi4Plugin_logic_axi_ar_payload_burst(), .LsuL1Axi4Plugin_logic_axi_ar_payload_cache(), .LsuL1Axi4Plugin_logic_axi_ar_payload_prot(),
        .LsuL1Axi4Plugin_logic_axi_r_valid(d_rv), .LsuL1Axi4Plugin_logic_axi_r_ready(d_rr), .LsuL1Axi4Plugin_logic_axi_r_payload_data(rd), .LsuL1Axi4Plugin_logic_axi_r_payload_id(d_ri), .LsuL1Axi4Plugin_logic_axi_r_payload_resp(2'd0), .LsuL1Axi4Plugin_logic_axi_r_payload_last(d_rl),
        .LsuL1Axi4Plugin_logic_axi_aw_valid(d_awv), .LsuL1Axi4Plugin_logic_axi_aw_ready(d_awo), .LsuL1Axi4Plugin_logic_axi_aw_payload_addr(d_awa), .LsuL1Axi4Plugin_logic_axi_aw_payload_id(d_awi), .LsuL1Axi4Plugin_logic_axi_aw_payload_len(),
        .LsuL1Axi4Plugin_logic_axi_aw_payload_size(), .LsuL1Axi4Plugin_logic_axi_aw_payload_burst(), .LsuL1Axi4Plugin_logic_axi_aw_payload_cache(), .LsuL1Axi4Plugin_logic_axi_aw_payload_prot(),
        .LsuL1Axi4Plugin_logic_axi_w_valid(d_wv), .LsuL1Axi4Plugin_logic_axi_w_ready(d_wo), .LsuL1Axi4Plugin_logic_axi_w_payload_data(d_wd), .LsuL1Axi4Plugin_logic_axi_w_payload_strb(d_ws), .LsuL1Axi4Plugin_logic_axi_w_payload_last(d_wl),
        .LsuL1Axi4Plugin_logic_axi_b_valid(d_bv), .LsuL1Axi4Plugin_logic_axi_b_ready(d_br), .LsuL1Axi4Plugin_logic_axi_b_payload_id(d_bi), .LsuL1Axi4Plugin_logic_axi_b_payload_resp(2'd0),
        .LsuCachelessAxi4Plugin_logic_axi_ar_valid(c_arv), .LsuCachelessAxi4Plugin_logic_axi_ar_ready(c_aro), .LsuCachelessAxi4Plugin_logic_axi_ar_payload_addr(c_ara), .LsuCachelessAxi4Plugin_logic_axi_ar_payload_size(), .LsuCachelessAxi4Plugin_logic_axi_ar_payload_cache(), .LsuCachelessAxi4Plugin_logic_axi_ar_payload_prot(),
        .LsuCachelessAxi4Plugin_logic_axi_r_valid(c_rv), .LsuCachelessAxi4Plugin_logic_axi_r_ready(c_rr), .LsuCachelessAxi4Plugin_logic_axi_r_payload_data(c_rd), .LsuCachelessAxi4Plugin_logic_axi_r_payload_resp(2'd0), .LsuCachelessAxi4Plugin_logic_axi_r_payload_last(1'b1),
        .LsuCachelessAxi4Plugin_logic_axi_aw_valid(c_awv), .LsuCachelessAxi4Plugin_logic_axi_aw_ready(c_awo), .LsuCachelessAxi4Plugin_logic_axi_aw_payload_addr(c_awa), .LsuCachelessAxi4Plugin_logic_axi_aw_payload_size(), .LsuCachelessAxi4Plugin_logic_axi_aw_payload_cache(), .LsuCachelessAxi4Plugin_logic_axi_aw_payload_prot(),
        .LsuCachelessAxi4Plugin_logic_axi_w_valid(c_wv), .LsuCachelessAxi4Plugin_logic_axi_w_ready(c_wo), .LsuCachelessAxi4Plugin_logic_axi_w_payload_data(c_wd), .LsuCachelessAxi4Plugin_logic_axi_w_payload_strb(c_ws), .LsuCachelessAxi4Plugin_logic_axi_w_payload_last(),
        .LsuCachelessAxi4Plugin_logic_axi_b_valid(c_bv), .LsuCachelessAxi4Plugin_logic_axi_b_ready(c_br), .LsuCachelessAxi4Plugin_logic_axi_b_payload_resp(2'd0));
    rv_brug brug (.clk(clk), .rst(rst), .f_arvalid(f_arv), .f_araddr(f_ara), .f_arlen(f_arl), .f_arready(f_aro), .f_rvalid(f_rv), .f_rready(f_rr), .f_rlast(f_rl),
        .d_arvalid(d_arv), .d_araddr(d_ara), .d_arlen(d_arl), .d_arid(d_ari), .d_arready(d_aro), .d_rvalid(d_rv), .d_rready(d_rr), .d_rlast(d_rl), .d_rid(d_ri),
        .d_awvalid(d_awv), .d_awaddr(d_awa), .d_awid(d_awi), .d_awready(d_awo), .d_wvalid(d_wv), .d_wdata(d_wd), .d_wstrb(d_ws), .d_wlast(d_wl), .d_wready(d_wo), .d_bvalid(d_bv), .d_bready(d_br), .d_bid(d_bi),
        .c_arvalid(c_arv), .c_araddr(c_ara), .c_arready(c_aro), .c_rvalid(c_rv), .c_rready(c_rr), .c_awvalid(c_awv), .c_awaddr(c_awa), .c_awready(c_awo), .c_wvalid(c_wv), .c_wdata(c_wd), .c_wstrb(c_ws), .c_wready(c_wo), .c_bvalid(c_bv), .c_bready(c_br),
        .rdata(rd), .c_rdata(c_rd), .g_clk(g_clk), .g_rst(g_rst), .g_req(g_req), .g_we(g_we), .g_addr(g_addr), .g_be(g_be), .g_wd(g_wd), .g_gnt(g_gnt), .g_rv(g_rv), .g_rd(g_rd),
        .b_req(b_req), .bus_we(bus_we), .bus_io(bus_io), .bus_addr(bus_addr), .bus_be(bus_be), .bus_wd(bus_wd), .b_ack(b_ack), .b_rd(b_rd),
        .t_v(t_v), .t_d(t_d), .stand(stand), .gel_n(gel_n), .gel_luid(gel_luid), .venster({scherm, cursor}), .post(post), .klaar(klaar));
endmodule
`default_nettype wire
