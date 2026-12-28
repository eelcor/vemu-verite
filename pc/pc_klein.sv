// pc_klein.sv - de kleinste pc: z86 met caches, 64 KB geheugen en een aansluiting naar buiten in het klokdomein van de Vérité.
//
// De 64 KB herhaalt zich over het hele cachebare geheugen en staat ook op 0xFFFF0000, waar de processor begint. Het programma mag dus op
// 0xF0000 staan en zijn gegevens op 0x8000 zetten. Al het andere (poorten, vensters van kaarten) gaat naar de bus: b_*.
// De twee klokken mogen los van elkaar lopen. Bron van z86: https://github.com/nand2mario/z86 (Apache 2.0), hier niet meegeleverd.
// Bouwen met Z86_L2, Z86_HARDWARE en Z86_PROFILE_LITE.
`default_nettype none
module pc_klein #(parameter ROM = "demo.hex") (              // 4096 regels van 128 bits, laagste adres rechts
    input  wire         clk, rst_n,                          // klok van de processor
    output wire         halted,
    output wire  [31:0] eip,
    input  wire         b_clk, b_rst,                        // klok van de bus; zie vrt_host.sv
    output reg          b_req,
    output reg          b_we, b_io,
    output reg   [31:2] b_addr,
    output reg   [3:0]  b_be,
    output reg   [31:0] b_wd,
    input  wire         b_ack,
    input  wire  [31:0] b_rd,
    input  wire         t_v,                                 // toetsenbord, klok van de bus: een code (set 1) erbij
    input  wire  [7:0]  t_d
);
    wire [31:2]  addr;
    wire [3:0]   be;
    wire [31:0]  dout;
    wire         valid, write, io, ready, inta;
    reg          resp_v;
    reg  [31:0]  din;
    wire [39:0]  araddr, awaddr;
    wire [7:0]   arlen;
    wire         arvalid, awvalid, wvalid, wlast, rready, bready;
    wire [127:0] wdata;
    wire [15:0]  wstrb;
    reg          rvalid, rlast, bvalid;
    wire [127:0] q;
    localparam RUST = 3'd0, LEES = 3'd1, LEES2 = 3'd2, SCHRIJF = 3'd3, MELD = 3'd4, ROM1 = 3'd5, BUS = 3'd6;
    reg  [2:0]  fase;
    wire        ar_ok = fase == RUST && arvalid;
    wire        aw_ok = fase == RUST && awvalid && !arvalid;
    wire        w_ok = fase == SCHRIJF;

    // De registers van de kaart (16 MB vanaf E1000000, zie REGS in demo.asm) zijn een apparaatvenster: elke leesactie gaat echt over de bus.
    // Zonder dit venster beantwoordt z86 een leesactie vlak na een schrijfactie uit zijn eigen schrijfbuffer.
    z86_top #(.PROTECT_UMA_ROM(0), .DCACHE_SET_BITS(7), .ICACHE_SET_BITS(7), .ENABLE_X87(1), .CLOCK_RATE_MHZ(7'd50), .ENABLE_DEVICE_MMIO(1), .DEVICE_MMIO_MASK(32'hFF00_0000)) cpu (
        .clk(clk), .reset_n(rst_n), .memory_reset_n(rst_n), .device_mmio_enable(1'b1), .device_mmio_base(32'hE100_0000),
        .addr(addr), .be(be), .burstcount(), .line_read(), .din(din), .line_din(128'd0), .dout(dout), .valid(valid), .ready(ready), .write(write), .io(io),
        .resp_valid(resp_v), .line_resp_valid(1'b0), .intr(1'b0), .nmi(1'b0), .inta(inta), .snoop_addr(32'd0), .snoop_valid(1'b0), .a20_enable(1'b1),
        .cpu_speed_sel(2'b00), .single_step(1'b0), .dbg_CS(), .dbg_EIP(eip), .dbg_CS_base(), .dbg_pe(), .dbg_vm(), .dbg_x87_state(), .dbg_sel(5'd0), .dbg_data(),
        .dbg_retire_valid(), .dbg_retire_pc0(), .dbg_retire_pc1(), .dbg_retire_pc2(), .dbg_event_valid(), .dbg_event_vector(), .dbg_halted(halted), .dbg_faulted(),
        .dbg_ms_uip(), .dbg_fetch_valid(), .dbg_fetch_pc(), .triple_fault_reset(),
        .memory_base(40'd0), .cache_invalidate(1'b0), .cache_ready(), .memory_idle(), .coherent_available(), .coherent_valid(1'b0), .coherent_ready(), .coherent_write(1'b0),
        .coherent_address(32'd0), .coherent_size(3'd2), .coherent_data(128'd0), .coherent_mask(16'd0), .coherent_response_valid(), .coherent_response_data(),
        .l2_hits(), .l2_misses(), .l2_fill_beats(), .l2_read_beats(), .l2_errors(), .bus_debug(),
        .m_axi_awid(), .m_axi_awaddr(awaddr), .m_axi_awlen(), .m_axi_awsize(), .m_axi_awburst(), .m_axi_awlock(), .m_axi_awcache(), .m_axi_awprot(), .m_axi_awqos(),
        .m_axi_awvalid(awvalid), .m_axi_awready(aw_ok), .m_axi_wdata(wdata), .m_axi_wstrb(wstrb), .m_axi_wlast(wlast), .m_axi_wvalid(wvalid), .m_axi_wready(w_ok),
        .m_axi_bid(1'b0), .m_axi_bresp(2'b00), .m_axi_bvalid(bvalid), .m_axi_bready(bready),
        .m_axi_arid(), .m_axi_araddr(araddr), .m_axi_arlen(arlen), .m_axi_arsize(), .m_axi_arburst(), .m_axi_arlock(), .m_axi_arcache(), .m_axi_arprot(), .m_axi_arqos(),
        .m_axi_arvalid(arvalid), .m_axi_arready(ar_ok), .m_axi_rid(1'b0), .m_axi_rdata(q), .m_axi_rresp(2'b00), .m_axi_rlast(rlast), .m_axi_rvalid(rvalid), .m_axi_rready(rready));

    // ------------------------------------------------------------ geheugen: één ding tegelijk; de stroom van het lezen komt om de twee cycli
    reg  [11:0] a;
    reg  [7:0]  n;
    reg  [1:0]  lane;
    reg         b_t, t1, t2, t3;                             // b_t wisselt per opdracht; de bus geeft hem terug als hij klaar is
    reg         k1, k2, k_t;
    reg  [31:0] rd_q;
    wire        rom = valid && !io && !write && &addr[31:16];
    wire        bus_klaar = k2 == b_t;                       // de vorige busopdracht is af
    wire        vrij = fase == RUST && !arvalid && !awvalid;
    assign ready = vrij && (rom || bus_klaar);
    pc_ram #(.ROM(ROM)) ram (.clk(clk), .we(w_ok && wvalid), .a(fase == RUST ? (arvalid ? araddr[15:4] : addr[15:4]) : a), .be(wstrb), .d(wdata), .q(q));

    reg         h_we, h_io;
    reg  [31:2] h_addr;
    reg  [3:0]  h_be;
    reg  [31:0] h_wd;
    always @(posedge clk) begin
        resp_v <= 0;
        {k2, k1} <= {k1, k_t};
        case (fase)
            RUST: begin
                n <= arlen; lane <= addr[3:2];
                if (arvalid) begin a <= araddr[15:4]; rvalid <= 1; rlast <= arlen == 0; fase <= LEES; end
                else if (awvalid) begin a <= awaddr[15:4]; fase <= SCHRIJF; end
                else if (valid && rom) fase <= ROM1;
                else if (valid && bus_klaar) begin
                    h_we <= write; h_io <= io; h_addr <= addr; h_be <= be; h_wd <= dout; b_t <= !b_t;
                    if (!write) fase <= BUS;                 // schrijven loopt door terwijl de processor verder gaat
                end
            end
            LEES: if (rready) begin rvalid <= 0; a <= a + 12'd1; n <= n - 8'd1; fase <= n == 0 ? RUST : LEES2; end
            LEES2: begin rvalid <= 1; rlast <= n == 0; fase <= LEES; end
            SCHRIJF: if (wvalid) begin a <= a + 12'd1; if (wlast) begin bvalid <= 1; fase <= MELD; end end
            MELD: if (bready) begin bvalid <= 0; fase <= RUST; end
            ROM1: begin din <= q[32 * lane +: 32]; resp_v <= 1; fase <= RUST; end
            BUS: if (bus_klaar) begin din <= rd_q; resp_v <= 1; fase <= RUST; end
            default: fase <= RUST;
        endcase
        if (!rst_n) begin fase <= RUST; rvalid <= 0; rlast <= 0; bvalid <= 0; b_t <= 0; k1 <= 0; k2 <= 0; end
    end

    // ------------------------------------------------------------ kant van de bus. h_* en rd_q staan stil als de ander ze overneemt
    // Poort 60 en 64 zijn het toetsenbord, zoals in een gewone pc: bit 0 van 64 = er staat een code klaar, 60 geeft hem. Schrijven doet niets, er is geen interrupt.
    reg  [7:0]  t_mem [0:15];
    reg  [4:0]  t_wp, t_rp;                                  // zestien codes; vol = weggooien
    reg  [7:0]  t_oud;
    wire        t_iets = t_wp != t_rp, t_hier = h_io && h_addr[15:3] == 13'h000C;
    wire [7:0]  t_kop = t_iets ? t_mem[t_rp[3:0]] : t_oud;
    always @(posedge b_clk) begin
        {t3, t2, t1} <= {t2, t1, b_t};
        if (t_v && t_wp - t_rp != 5'd16) begin t_mem[t_wp[3:0]] <= t_d; t_wp <= t_wp + 5'd1; end
        if (t2 != t3 && t_hier) begin
            k_t <= t2; rd_q <= h_addr[2] ? {27'd0, 1'b1, 1'b0, 1'b1, 1'b0, t_iets} : {24'd0, t_kop};
            if (!h_we && !h_addr[2] && h_be[0] && t_iets) begin t_rp <= t_rp + 5'd1; t_oud <= t_kop; end
        end else if (t2 != t3) begin b_req <= 1; b_we <= h_we; b_io <= h_io; b_addr <= h_addr; b_be <= h_be; b_wd <= h_wd; end
        if (b_ack) begin b_req <= 0; rd_q <= b_rd; k_t <= t3; end
        if (b_rst) begin t1 <= 0; t2 <= 0; t3 <= 0; b_req <= 0; k_t <= 0; t_wp <= 0; t_rp <= 0; t_oud <= 0; end
    end
endmodule

// 64 KB, één poort, antwoord een cyclus later
module pc_ram #(parameter ROM = "demo.hex") (input wire clk, we, input wire [11:0] a, input wire [15:0] be, input wire [127:0] d, output reg [127:0] q);
    (* ramstyle = "M20K, no_rw_check" *) reg [15:0][7:0] mem [0:4095];
    initial $readmemh(ROM, mem);
    integer i;
    always @(posedge clk) begin
        if (we) for (i = 0; i < 16; i = i + 1) if (be[i]) mem[a][i] <= d[8 * i +: 8];
        q <= mem[a];
    end
endmodule
`default_nettype wire
